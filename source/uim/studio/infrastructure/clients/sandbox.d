module uim.studio.infrastructure.clients.sandbox;

import core.time : seconds;
import std.algorithm : canFind;
import std.array : join, split;
import std.file : exists, isDir;
import std.path : absolutePath, buildNormalizedPath, buildPath, expandTilde, isAbsolute;
import std.process : environment;
import std.string : startsWith;
import vibe.core.core : runTask;
import vibe.core.path : NativePath;
import vibe.core.process;
import vibe.core.stream : IOMode;
import uim.studio.infrastructure.clients.text;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.toolchain : CommandResult;
import uim.studio.infrastructure.configuration.settings;

/// Directories of one project. Commands can only change these.
struct JobDirectory {
    string source;   /// Files of the project and the build result
    string home;     /// Caches that are kept between builds
}

/// Starts external commands without access to the network, the files of the user and other processes.
final class Sandbox {
    enum maxOutput = 256 * 1024;
    private enum sandboxedSource = "/work";
    private enum sandboxedHome = "/home/studio";
    private SandboxKind kind;
    private string[] mounts;
    private string[] searchPath;

    this(SandboxKind kind, string[] mounts) {
        this.kind = kind;
        this.mounts = mounts;
        foreach (directory; environment.get("PATH", "/usr/bin").split(":") ~ "/usr/bin")
            if (directory.isAbsolute && (kind == SandboxKind.off || isMounted(directory))
                && !searchPath.canFind(directory)) searchPath ~= directory;
    }

    private bool isMounted(string path) const {
        foreach (mount; "/usr" ~ mounts) if (path == mount || path.startsWith(mount ~ "/")) return true;
        return false;
    }

    /// Path of a program that commands can use, or null.
    string find(string executable) const {
        if (executable.isAbsolute)
            return (kind == SandboxKind.off || isMounted(executable)) && exists(executable) ? executable : null;
        foreach (directory; searchPath) {
            const path = buildPath(directory, executable);
            if (exists(path) && !isDir(path)) return path;
        }
        return null;
    }

    /// Why commands cannot be started, or null.
    string problem() const {
        if (kind == SandboxKind.off) return null;
        foreach (tool; ["/usr/bin/bwrap", "/usr/bin/prlimit"])
            if (!exists(tool)) return tool ~ " fehlt. Für die Isolierung wird Bubblewrap benötigt.";
        return null;
    }

    /// Path of the project as commands see it.
    string sourcePath(JobDirectory job) const {
        return kind == SandboxKind.off ? job.source.absolutePath.buildNormalizedPath : sandboxedSource;
    }

    /// Start a command. The caller has to close the pipes and wait for the end.
    ProcessPipes start(JobDirectory job, const string[] command) {
        if (const text = problem) throw new UnavailableException(text);
        const source = job.source.absolutePath.buildNormalizedPath;
        return pipeProcess(wrap(source, job.home.absolutePath.buildNormalizedPath, command),
            Redirect.stdin | Redirect.stdout | Redirect.stderrToStdout, null, Config.none, NativePath(source));
    }

    private string[] wrap(string source, string home, const string[] command) const {
        static immutable limits = ["/usr/bin/prlimit", "--core=0", "--fsize=536870912", "--as=8589934592", "--"];
        if (kind == SandboxKind.off) return command.dup;
        string[] result = limits ~ ["/usr/bin/bwrap", "--unshare-all", "--die-with-parent", "--new-session",
            "--clearenv", "--setenv", "PATH", searchPath.join(":"), "--setenv", "HOME", sandboxedHome,
            "--setenv", "LANG", "C.UTF-8", "--ro-bind", "/usr", "/usr"];
        foreach (link; ["bin", "sbin", "lib", "lib32", "lib64"])
            if (exists("/" ~ link)) result ~= ["--symlink", "usr/" ~ link, "/" ~ link];
        // Only what compilers and the dynamic linker read
        foreach (file; ["/etc/ld.so.cache", "/etc/ld.so.conf", "/etc/ld.so.conf.d", "/etc/alternatives",
            "/etc/dmd.conf", "/etc/ldc2.conf"]) result ~= ["--ro-bind-try", file, file];
        foreach (mount; mounts) result ~= ["--ro-bind", mount, mount];
        const packages = expandTilde("~/.dub/packages");
        return result ~ ["--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp",
            "--bind", home, sandboxedHome,
            "--ro-bind-try", packages, sandboxedHome ~ "/.dub/packages",
            "--bind", source, sandboxedSource, "--chdir", sandboxedSource, "--"] ~ command;
    }

    /// Run a command until it ends, takes too long or prints too much.
    CommandResult run(JobDirectory job, const string[] command, string input, uint timeout) {
        auto pipes = start(job, command);
        CommandResult result;
        ubyte[] output;
        auto reader = runTask(() nothrow {
            try {
                ubyte[4096] buffer;
                while (!pipes.stdout.empty) {
                    const count = pipes.stdout.read(buffer[], IOMode.once);
                    if (output.length + count > maxOutput) {
                        result.isTruncated = true;
                        pipes.process.forceKill();
                        break;
                    }
                    output ~= buffer[0 .. count];
                }
            } catch (Exception) {
                // The process has closed its output
            }
        });
        try {
            if (input.length) pipes.stdin.write(input);
        } catch (Exception) {
            // The process does not read its input
        }
        pipes.stdin.close();
        const code = pipes.process.wait(timeout.seconds);
        if (code.isNull) {
            result.isTimeout = true;
            pipes.process.forceKill();
            result.exitCode = pipes.process.wait();
        } else {
            result.exitCode = code.get;
        }
        reader.joinUninterruptible();
        pipes.stdout.close();
        result.output = toText(output);
        return result;
    }
}
