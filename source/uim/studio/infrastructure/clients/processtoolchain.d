module uim.studio.infrastructure.clients.processtoolchain;

import std.algorithm : filter;
import std.array : array, split;
import std.file;
import std.path : buildPath, dirName;
import std.string : lineSplitter, strip;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.recipe;
import uim.studio.domain.types.toolchain;
import uim.studio.infrastructure.clients.sandbox;
import uim.studio.infrastructure.configuration.settings;
import uim.studio.ports.gateways.toolchain;

/// Runs the configured compilers as external commands.
final class ProcessToolchain : Toolchain {
    /// Names with a dot at the start cannot collide with project files.
    enum outputName = ".studio-program";
    private Sandbox sandbox;
    private string root;
    private uint buildTimeout;
    private uint runTimeout;
    private CompilerStatus[string] known;

    this(Sandbox sandbox, string directory, uint buildTimeout, uint runTimeout) {
        this.sandbox = sandbox;
        this.root = directory;
        this.buildTimeout = buildTimeout;
        this.runTimeout = runTimeout;
    }

    CompilerStatus status(Compiler compiler) {
        if (auto status = compiler.id in known) return *status;
        CompilerStatus result;
        result.compiler = compiler;
        if (const problem = sandbox.problem) {
            result.details = problem;
            return result;
        }
        foreach (tool; compiler.usesDub ? [compiler.executable, "dub"] : [compiler.executable]) {
            if (sandbox.find(tool) is null) {
                result.details = tool ~ " ist nicht installiert.";
                return result; // Not cached, because it can be installed later
            }
        }
        const version_ = sandbox.run(prepare(".versions", null),
            [sandbox.find(compiler.executable), "--version"], null, 10);
        result.isAvailable = version_.isSuccess;
        foreach (line; version_.output.lineSplitter) {
            result.details = line.strip;
            break;
        }
        if (result.isAvailable) known[compiler.id] = result;
        else if (!result.details.length) result.details = "Der Compiler antwortet nicht.";
        return result;
    }

    CommandResult build(BuildJob job) {
        return execute(job, job.compiler.buildCommand);
    }

    CommandResult test(BuildJob job) {
        return execute(job, job.compiler.testCommand);
    }

    CommandResult run(BuildJob job, ProgramInput input) {
        auto directory = directoryOf(job.project);
        return sandbox.run(directory, programOf(job) ~ input.arguments, input.standardInput, runTimeout);
    }

    string convertRecipe(string content, RecipeFormat target) {
        import std.exception : enforce;

        if (const problem = sandbox.problem) throw new UnavailableException(problem);
        enforce!UnavailableException(sandbox.find("dub"), "dub ist nicht installiert.");
        const source = target == RecipeFormat.json ? RecipeFormat.sdl : RecipeFormat.json;
        // Only the recipe is needed. The dot keeps this apart from projects.
        auto directory = prepare(".recipes", [source.fileName: content]);
        const result = sandbox.run(directory,
            ["dub", "convert", "--format=" ~ (target == RecipeFormat.json ? "json" : "sdl")], null, buildTimeout);
        const file = buildPath(directory.source, target.fileName);
        enforce!ValidationException(result.isSuccess && exists(file),
            "DUB kann " ~ source.fileName ~ " nicht umwandeln: " ~ result.output.strip);
        return readText(file).strip ~ "\n";
    }

    private CommandResult execute(BuildJob job, string[] command) {
        auto directory = prepare(job.project, job.files);
        return sandbox.run(directory, expandCommand(command, sandbox.find(job.compiler.executable), job.mode.label,
            buildPath(sandbox.sourcePath(directory), outputName), job.sources), null, buildTimeout);
    }

    JobDirectory directoryOf(string project) {
        return JobDirectory(buildPath(root, project, "source"), buildPath(root, project, "home"));
    }

    /// Path of the program that the last build created, as commands see it.
    string programOf(BuildJob job) {
        auto directory = directoryOf(job.project);
        if (!job.compiler.usesDub) return buildPath(sandbox.sourcePath(directory), outputName);
        const description = sandbox.run(directory, ["dub", "describe", "--compiler=" ~ sandbox.find(job.compiler.executable),
            "--skip-registry=all", "--data=target-path", "--data=target-name", "--data=target-type",
            "--data-list", "--data-0"], null, buildTimeout);
        auto parts = description.output.split('\0').filter!(part => part.length > 0).array;
        if (!description.isSuccess || parts.length != 3)
            throw new ValidationException("DUB nennt kein Programm: " ~ description.output);
        if (parts[2] != "executable")
            throw new ValidationException("Das Projekt ist kein ausführbares Programm (targetType " ~ parts[2] ~ ").");
        return buildPath(parts[0], parts[1]);
    }

    /// Write the files into an empty directory. Files of previous programs are removed first,
    /// because writing through their symbolic links would leave the directory.
    private JobDirectory prepare(string project, string[string] files) {
        auto directory = directoryOf(project);
        mkdirRecurse(directory.home);
        if (exists(directory.source)) rmdirRecurse(directory.source);
        mkdir(directory.source);
        foreach (path, content; files) {
            const target = buildPath(directory.source, path);
            mkdirRecurse(target.dirName);
            write(target, content);
        }
        return directory;
    }
}
