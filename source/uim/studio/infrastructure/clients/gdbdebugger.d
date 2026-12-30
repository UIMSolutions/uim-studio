module uim.studio.infrastructure.clients.gdbdebugger;

import core.time : Duration, MonoTime, minutes, seconds;
import std.algorithm : min;
import std.conv : to;
import std.file : exists, write;
import std.json;
import std.path : buildPath;
import std.string : startsWith;
import std.uuid : randomUUID;
import vibe.core.core : Timer, runTask, setTimer;
import vibe.core.process;
import vibe.core.stream : IOMode;
import vibe.core.sync : LocalManualEvent, createManualEvent;
import uim.studio.infrastructure.clients.text;
import uim.studio.domain.entities.report : Location;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.debugging;
import uim.studio.domain.types.toolchain;
import uim.studio.infrastructure.clients.gdbprotocol;
import uim.studio.infrastructure.clients.processtoolchain;
import uim.studio.infrastructure.clients.sandbox;
import uim.studio.ports.gateways.toolchain;

/// Debugs programs with gdb, which runs in the sandbox together with the program.
final class GdbDebugger : Debugger {
    enum idleTimeout = 15.minutes;
    private enum outputName = ".studio-output";
    private enum inputName = ".studio-input";
    private Sandbox sandbox;
    private ProcessToolchain toolchain;
    private Session session;

    this(Sandbox sandbox, ProcessToolchain toolchain) {
        this.sandbox = sandbox;
        this.toolchain = toolchain;
    }

    bool isAvailable() { return sandbox.problem is null && sandbox.find("gdb") !is null; }

    bool isActive() { return session !is null && !session.isClosed; }

    void close() { if (session !is null) session.close(); }

    DebugState start(BuildJob job, ProgramInput input, Breakpoint[] breakpoints, string[] watches) {
        if (isActive) throw new UnavailableException("Es läuft bereits eine Debug-Sitzung.");
        const program = toolchain.programOf(job);
        auto directory = toolchain.directoryOf(job.project);
        // The build could have created these names as links to other files
        foreach (name; [inputName, outputName])
            replaceFile(buildPath(directory.source, name), name == inputName ? input.standardInput : "");
        session = new Session;
        session.id = randomUUID().toString;
        session.root = sandbox.sourcePath(directory) ~ "/";
        session.outputFile = buildPath(directory.source, outputName);
        session.pipes = sandbox.start(directory,
            ["gdb", "-q", "-nx", "--interpreter=mi3", "--args", program] ~ input.arguments, input.usesAccess);
        scope(failure) session.close();
        session.listen();
        session.touch();

        foreach (option; ["confirm off", "pagination off", "mi-async on", "print elements 100", "print repeats 0",
            // The program must not write into the protocol
            `exec-wrapper /bin/sh -c 'exec "$0" "$@" <` ~ inputName ~ ` >` ~ outputName ~ ` 2>&1'`])
            session.command("-gdb-set " ~ option);
        session.loadValues();
        session.watches = watches;
        enum lineBuffering = "/usr/libexec/coreutils/libstdbuf.so";
        if (exists(lineBuffering)) {
            // Show the output of the program while it is paused
            session.command("-gdb-set environment LD_PRELOAD " ~ lineBuffering);
            session.command("-gdb-set environment _STDBUF_O L");
        }
        if (!breakpoints.length)
            session.command("-break-insert -t " ~ (job.compiler.language == "d" ? "_Dmain" : "main"));
        foreach (breakpoint; breakpoints)
            session.command("-break-insert -f --source " ~ breakpoint.file ~ " --line " ~ breakpoint.line.to!string);
        session.resume("-exec-run");
        return session.state();
    }

    DebugState execute(string id, DebugCommand command) {
        if (!isActive || session.id != id) throw new NotFoundException("Die Debug-Sitzung ist beendet.");
        session.touch();
        if (command == DebugCommand.stop) {
            session.close();
            session.reason = "Beendet";
            return session.state();
        }
        if (command == DebugCommand.pause) {
            if (session.isRunning) session.interrupt();
        } else if (session.isRunning) {
            session.waitForStop(1.seconds);
        } else if (command != DebugCommand.inspect) final switch (command) {
            case DebugCommand.next: session.resume("-exec-next"); break;
            case DebugCommand.step: session.resume("-exec-step"); break;
            case DebugCommand.finish: session.resume("-exec-finish"); break;
            case DebugCommand.continue_: session.resume("-exec-continue"); break;
            case DebugCommand.pause, DebugCommand.stop, DebugCommand.inspect: assert(false);
        }
        return session.state();
    }

    DebugState watch(string id, string[] watches) {
        if (!isActive || session.id != id) throw new NotFoundException("Die Debug-Sitzung ist beendet.");
        session.touch();
        session.watches = watches;
        return session.state();
    }

    private static void replaceFile(string path, string content) {
        import std.file : isSymlink, remove;
        bool isLink;
        try isLink = isSymlink(path);
        catch (Exception) {}
        if (isLink || exists(path)) remove(path);
        write(path, content);
    }
}

private final class Session {
    enum maxLine = 1024 * 1024;
    string id;
    string root;
    string outputFile;
    string reason;
    string[] watches;
    ProcessPipes pipes;
    bool isClosed;
    bool isRunning;
    private uint lastToken;
    private bool hasValues;               /// Whether gdb knows the commands of values.py
    private Variable[string] previous;    /// Watched values at the last pause
    private GdbRecord[uint] results;
    private LocalManualEvent changed;
    private Timer idle;

    this() { changed = createManualEvent(); }

    /// Close the session if nobody uses it for a while.
    void touch() {
        if (idle) idle.stop();
        idle = setTimer(GdbDebugger.idleTimeout, () nothrow { close(); });
    }

    void close() nothrow {
        if (isClosed) return;
        isClosed = true;
        isRunning = false;
        try {
            if (idle) idle.stop();
            pipes.process.forceKill();
            pipes.stdin.close();
        } catch (Exception) {
            // The process has already ended
        }
        changed.emit();
    }

    /// Read the answers of gdb in the background.
    void listen() {
        runTask(() nothrow {
            try {
                ubyte[4096] buffer;
                ubyte[] line;
                while (!pipes.stdout.empty) {
                    const count = pipes.stdout.read(buffer[], IOMode.once);
                    foreach (character; buffer[0 .. count]) {
                        if (character == '\n') {
                            handle(toText(line));
                            line = null;
                        } else if (line.length < maxLine) {
                            line ~= character;
                        }
                    }
                }
                pipes.process.wait();
                pipes.stdout.close();
            } catch (Exception) {
                // Handled as the end of gdb
            }
            close();
        });
    }

    private void handle(string line) {
        auto record = parseRecord(line);
        if (record.type == '^') {
            results[record.token] = record;
        } else if (record.type == '*' && record.name == "running") {
            isRunning = true;
        } else if (record.type == '*' && record.name == "stopped") {
            isRunning = false;
            string value(string key) { return key in record.values ? record.values[key].str : ""; }
            switch (value("reason")) {
                case "breakpoint-hit": reason = "Haltepunkt erreicht"; break;
                case "end-stepping-range": reason = "Schritt ausgeführt"; break;
                case "function-finished": reason = "Funktion beendet"; break;
                case "signal-received":
                    reason = value("signal-name") == "0" || value("signal-name") == "SIGINT"
                        ? "Angehalten" : "Signal " ~ value("signal-name");
                    break;
                case "exited-normally": finish("Programm beendet (Exit-Code 0)"); break;
                case "exited": finish("Programm beendet (Exit-Code " ~ value("exit-code").to!uint(8).to!string ~ ")"); break;
                case "exited-signalled": finish("Programm abgebrochen (" ~ value("signal-name") ~ ")"); break;
                default: reason = "Angehalten";
            }
        } else {
            return;
        }
        changed.emit();
    }

    private void finish(string text) {
        reason = text;
        close();
    }

    /// Wait for a condition. Returns false after the timeout or the end of the session.
    private bool await(Duration timeout, scope bool delegate() condition) {
        const deadline = MonoTime.currTime + timeout;
        while (!condition()) {
            const count = changed.emitCount;
            const remaining = deadline - MonoTime.currTime;
            if (isClosed || remaining <= Duration.zero) return false;
            changed.wait(remaining, count);
        }
        return true;
    }

    JSONValue command(string text) {
        const token = ++lastToken;
        pipes.stdin.write(token.to!string ~ text ~ "\n");
        if (!await(20.seconds, () => (token in results) !is null)) {
            if (isClosed) return JSONValue.emptyObject;
            close();
            throw new UnavailableException("gdb antwortet nicht.");
        }
        auto record = results[token];
        results.remove(token);
        if (record.name == "error")
            throw new ValidationException("gdb: " ~ ("msg" in record.values ? record.values["msg"].str : "Fehler"));
        return record.values;
    }

    /// Add commands that show the content of D values. They need gdb 12 with Python.
    void loadValues() {
        import std.digest : toHexString;

        static immutable script = import("gdb/values.py");
        try {
            command(`-interpreter-exec console "python exec(bytes.fromhex('`
                ~ (cast(immutable(ubyte)[]) script).toHexString ~ `').decode())"`);
            hasValues = true;
        } catch (ValidationException error) {
            import vibe.core.log : logWarn;
            logWarn("Values of structs and classes are shown in the format of gdb: %s", error.msg);
        }
    }

    /// Continue the program and wait a moment for the next stop.
    void resume(string text) {
        isRunning = true;
        try command(text);
        catch (ValidationException error) {
            isRunning = false;
            throw error;
        }
        waitForStop(3.seconds);
    }

    void interrupt() {
        command("-exec-interrupt");
        waitForStop(3.seconds);
    }

    void waitForStop(Duration timeout) {
        await(timeout, () => !isRunning);
    }

    DebugState state() {
        DebugState result;
        result.session = id;
        if (!isClosed && !isRunning) {
            try readStack(result);
            catch (ValidationException error) reason = error.msg;
        }
        // Closed sessions and running programs have no readable stack
        result.status = isClosed ? DebugStatus.finished : isRunning ? DebugStatus.running : DebugStatus.paused;
        result.reason = isRunning ? "Programm läuft" : reason.length ? reason : "Debugger beendet";
        // Values of a running program are unknown, but the user can still change the list
        if (result.status == DebugStatus.running)
            foreach (path; watches) result.watches ~= Variable(path, "Programm läuft", null, true);
        result.output = readOutput();
        return result;
    }

    private void readStack(ref DebugState state) {
        static string text(JSONValue json, string key) { return key in json ? json[key].str : ""; }

        auto stack = command("-stack-list-frames 0 49");
        if ("stack" in stack) foreach (frame; stack["stack"].array) {
            StackFrame item;
            item.name = text(frame, "func");
            const file = text(frame, "fullname");
            if (file.startsWith(root)) item.location = Location(file[root.length .. $], text(frame, "line").to!size_t);
            state.frames ~= item;
        }
        state.watches = readWatches();
        if (hasValues) {
            state.variables = variablesOf(command("-studio-variables"));
            return;
        }
        auto variables = command("-stack-list-variables --all-values");
        if ("variables" in variables) foreach (variable; variables["variables"].array) {
            if (state.variables.length == 200) break;
            const value = text(variable, "value");
            state.variables ~= Variable(text(variable, "name"),
                value.length > 500 ? toText(cast(const(ubyte)[]) value[0 .. 500]) ~ " …" : value);
        }
    }

    private static Variable[] variablesOf(JSONValue answer, string key = "variables") {
        Variable[] result;
        if (key in answer) foreach (item; answer[key].array)
            result ~= Variable(item["name"].str, item["value"].str, variablesOf(item, "fields"), ("error" in item) !is null);
        return result;
    }

    private Variable[] readWatches() {
        import std.array : replace;

        Variable[] result;
        string arguments;
        foreach (path; watches) {
            const argument = ` "` ~ path.replace(`"`, `\"`) ~ `"`;
            arguments ~= argument;
            if (hasValues) continue;
            try result ~= Variable(path, command("-data-evaluate-expression" ~ argument)["value"].str);
            catch (ValidationException) result ~= Variable(path, "hier nicht verfügbar", null, true);
        }
        if (hasValues && watches.length) result = variablesOf(command("-studio-watch" ~ arguments));
        Variable[string] current;
        foreach (ref item; result) {
            current[item.name] = item;
            const before = item.name in previous;
            if (before) item.isChanged = *before != item;
        }
        previous = current;
        return result;
    }

    /// The last part of what the program has printed. The program controls the
    /// directory, so links are not followed.
    private string readOutput() {
        import core.sys.posix.fcntl : O_NOFOLLOW, O_NONBLOCK, O_RDONLY, open;
        import core.sys.posix.sys.types : off_t;
        import core.sys.posix.unistd : close, lseek, read;
        import core.stdc.stdio : SEEK_END, SEEK_SET;
        import std.string : toStringz;

        const file = open(outputFile.toStringz, O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
        if (file < 0) return "";
        scope(exit) close(file);
        const size = lseek(file, 0, SEEK_END);
        if (size <= 0) return "";
        auto buffer = new ubyte[min(size, 65_536)];
        lseek(file, cast(off_t) (size - buffer.length), SEEK_SET);
        const count = read(file, buffer.ptr, buffer.length);
        return count > 0 ? toText(buffer[0 .. count]) : "";
    }
}
