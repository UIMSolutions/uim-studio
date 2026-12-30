module uim.studio.application.usecases.buildproject;

import std.algorithm : filter;
import std.array : array;
import std.exception : enforce;
import uim.studio.application.dtos.project;
import uim.studio.application.usecases.managelanguages;
import uim.studio.domain.entities.performance : Measurement;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.services.diagnostics;
import uim.studio.domain.types.debugging;
import uim.studio.domain.types.recipe;
import uim.studio.domain.types.toolchain;
import uim.studio.ports.gateways.toolchain;

/// Limits how many users can keep the computer busy at the same time.
final class Slots {
    private uint free;
    this(uint count) { free = count; }
    private bool take() { return free > 0 && free-- > 0; }
    private void give() { free++; }
}

/// Compiles, runs, tests and debugs projects with one of the configured compilers.
final class BuildProject {
    private Compiler[] compilers;
    private Toolchain toolchain;
    private Debugger debugger;
    private ManageLanguages languages;
    private Slots slots;
    private bool isBusy;

    /// Params:
    ///   slots = shared by all users, or null if there is only one
    this(Compiler[] compilers, Toolchain toolchain, Debugger debugger, ManageLanguages languages, Slots slots = null) {
        this.slots = slots;
        this.compilers = compilers;
        this.toolchain = toolchain;
        this.debugger = debugger;
        this.languages = languages;
    }

    CompilerStatus[] list() {
        CompilerStatus[] result;
        foreach (compiler; compilers) result ~= toolchain.status(compiler);
        return result;
    }

    /// Compilers for the languages that the project uses.
    CompilerStatus[] forProject(Project project) {
        import std.algorithm : canFind, map;

        const enabled = languages.forProject(project).filter!(item => item.isEnabled)
            .map!(item => item.language.id).array;
        return list.filter!(item => enabled.canFind(item.compiler.language)).array;
    }

    bool canDebug() { return debugger.isAvailable; }

    BuildResult execute(Project project, string compiler, BuildAction action, BuildMode mode, ProgramInput input) {
        auto job = prepare(project, compiler, mode, input);
        lockForBuild();
        scope(exit) unlock();

        BuildResult result;
        result.action = action;
        if (action == BuildAction.test) {
            enforce!ValidationException(job.compiler.testCommand.length,
                job.compiler.name ~ " hat keinen Testlauf.");
            result.build = toolchain.test(job);
        } else {
            result.build = toolchain.build(job);
            if (action == BuildAction.run && result.build.isSuccess) {
                result.program = toolchain.run(job, input);
                result.hasRun = true;
            }
        }
        result.diagnostics = parseDiagnostics(result.build.output);
        return result;
    }

    /// Compile the project and start it in the debugger.
    /// Params:
    ///   watches = paths of values to watch
    ///   build = receives the compiler output. The result only counts if the build succeeded.
    DebugState startDebugging(Project project, string compiler, ProgramInput input, Breakpoint[] breakpoints,
        string[] watches, out BuildResult build) {
        checkWatches(watches);
        auto job = prepare(project, compiler, BuildMode.debug_, input);
        enforce!UnavailableException(debugger.isAvailable, "Der Debugger gdb ist nicht installiert.");
        enforce!ValidationException(breakpoints.length <= 100, "Höchstens 100 Haltepunkte sind möglich.");
        foreach (breakpoint; breakpoints)
            enforce!ValidationException(breakpoint.file in project.files && breakpoint.line > 0,
                "Ein Haltepunkt gehört zu keiner Projektdatei.");
        enforce!UnavailableException(!debugger.isActive, "Es läuft bereits eine Debug-Sitzung.");
        lock();
        scope(exit) unlock();
        build.build = toolchain.build(job);
        build.diagnostics = parseDiagnostics(build.build.output);
        return build.build.isSuccess ? debugger.start(job, input, breakpoints, watches) : DebugState.init;
    }

    DebugState control(string session, DebugCommand command) {
        lock();
        scope(exit) unlock();
        return debugger.execute(session, command);
    }

    /// Watch other values during a session.
    DebugState watch(string session, string[] watches) {
        checkWatches(watches);
        lock();
        scope(exit) unlock();
        return debugger.watch(session, watches);
    }

    private static void checkWatches(const string[] watches) {
        enforce!ValidationException(watches.length <= maxWatches, "Höchstens 50 Werte können überwacht werden.");
        foreach (path; watches)
            enforce!ValidationException(isValuePath(path),
                "„" ~ path ~ "“ kann nicht überwacht werden. Möglich sind Namen, Felder und Elemente wie bestellung.posten[0].name.");
    }

    /// Recipe of the project in the other format. The caller replaces the file.
    string convertRecipe(Project project, RecipeFormat target) {
        const file = recipeFile(project.files);
        enforce!ConflictException(file != target.fileName, "Das Projekt verwendet bereits " ~ file ~ ".");
        lock();
        scope(exit) unlock();
        return toolchain.convertRecipe(project.files[file], target);
    }

    /// End programs that are being debugged.
    void close() { debugger.close(); }

    /// Commands share directories and the debugger, so there is only one at a time.
    package void lockForBuild() {
        enforce!UnavailableException(!debugger.isActive, "Bitte zuerst den Debugger beenden.");
        lock();
    }

    package void unlock() {
        isBusy = false;
        if (slots) slots.give();
    }

    private void lock() {
        enforce!UnavailableException(!isBusy, "Ein anderer Vorgang läuft noch.");
        enforce!UnavailableException(slots is null || slots.take, "Der Server ist ausgelastet. Bitte gleich noch einmal versuchen.");
        isBusy = true;
    }

    package BuildJob prepare(Project project, string id, BuildMode mode, ProgramInput input) {
        enforce!ValidationException(input.standardInput.length <= 65_536, "Die Eingabe ist größer als 64 KiB.");
        enforce!ValidationException(input.arguments.length <= 64, "Höchstens 64 Argumente sind möglich.");
        foreach (argument; input.arguments) {
            import std.string : indexOf;
            enforce!ValidationException(argument.length <= 4096 && argument.indexOf('\0') < 0,
                "Ein Argument ist ungültig.");
        }
        foreach (compiler; compilers) {
            if (compiler.id != id) continue;
            const status = toolchain.status(compiler);
            enforce!UnavailableException(status.isAvailable, compiler.name ~ ": " ~ status.details);
            auto sources = project.filesWith(languages.get(compiler.language).extensions);
            enforce!ValidationException(sources.length, "Das Projekt hat keine Dateien für " ~ compiler.name ~ ".");
            return BuildJob(project.name, project.files, sources, compiler, mode);
        }
        throw new NotFoundException("Den Compiler " ~ id ~ " gibt es nicht.");
    }
}

version (unittest) package final class FakeTools : Toolchain, Debugger {
    int exitCode;
    bool active;
    string[] calls;

    CompilerStatus status(Compiler compiler) {
        return CompilerStatus(compiler, compiler.id != "gdc", "nicht installiert");
    }
    CommandResult build(BuildJob job) {
        calls ~= "build " ~ job.compiler.id;
        return CommandResult(exitCode, exitCode ? "source/app.d(1,2): Error: x" : "");
    }
    CommandResult test(BuildJob job) { calls ~= "test"; return CommandResult(0); }
    CommandResult run(BuildJob job, ProgramInput input) { calls ~= "run"; return CommandResult(3); }
    Measurement measure(BuildJob job, ProgramInput, uint runs) {
        calls ~= "measure " ~ job.mode.label;
        return Measurement(new long[runs]);
    }
    string profile;
    string readProfile(BuildJob job) { return profile; }
    string convertRecipe(string content, RecipeFormat target) { return target.fileName ~ content; }
    bool isAvailable() { return true; }
    DebugState start(BuildJob, ProgramInput, Breakpoint[], string[]) { active = true; return DebugState("s"); }
    DebugState watch(string, string[] watches) { calls ~= watches; return DebugState("s"); }
    DebugState execute(string, DebugCommand) { active = false; return DebugState("s", DebugStatus.finished); }
    bool isActive() { return active; }
    void close() { active = false; }
}

unittest {
    import std.exception : assertThrown;
    import uim.studio.persistence.repositories.memory : MemoryLanguages;

    auto tools = new FakeTools;
    auto builder = new BuildProject(defaultCompilers, tools, tools, new ManageLanguages(new MemoryLanguages));
    auto project = Project("demo", ["source/app.d": "", "dub.json": "{}"]);
    ProgramInput input;
    BuildResult execute(string compiler, BuildAction action) {
        return builder.execute(project, compiler, action, BuildMode.debug_, input);
    }

    auto result = execute("ldc2", BuildAction.run);
    assert(tools.calls == ["build ldc2", "run"] && result.hasRun && result.program.exitCode == 3);
    execute("dmd", BuildAction.test);
    assert(tools.calls[$ - 1] == "test");
    tools.exitCode = 1;
    result = execute("dmd", BuildAction.run);
    assert(!result.hasRun && result.diagnostics.length == 1);
    assertThrown!UnavailableException(execute("gdc", BuildAction.compile));
    assertThrown!NotFoundException(execute("rm", BuildAction.compile));

    BuildResult build;
    assert(builder.startDebugging(project, "dmd", input, null, null, build).session is null);
    tools.exitCode = 0;
    assertThrown!ValidationException(
        builder.startDebugging(project, "dmd", input, [Breakpoint("/etc/passwd", 1)], null, build));
    assert(builder.startDebugging(project, "dmd", input, [Breakpoint("source/app.d", 1)], ["a.b"], build).session == "s");
    builder.watch("s", ["a[1]"]);
    assert(tools.calls[$ - 1] == "a[1]");
    assertThrown!ValidationException(builder.watch("s", ["a()"]));
    assertThrown!UnavailableException(execute("dmd", BuildAction.compile));
    builder.control("s", DebugCommand.stop);
    execute("dmd", BuildAction.compile);

    auto slots = new Slots(0);
    auto other = new BuildProject(defaultCompilers, tools, tools, new ManageLanguages(new MemoryLanguages), slots);
    assertThrown!UnavailableException(other.convertRecipe(project, RecipeFormat.sdl));
    slots.give();
    foreach (_; 0 .. 2) other.convertRecipe(project, RecipeFormat.sdl);

    assert(builder.convertRecipe(project, RecipeFormat.sdl) == "dub.sdl{}");
    assertThrown!ConflictException(builder.convertRecipe(project, RecipeFormat.json));

    assert(builder.forProject(project).length == 3);
    project.files[projectFile] = `{"languages":["json"]}`;
    assert(builder.forProject(project).length == 0);
}
