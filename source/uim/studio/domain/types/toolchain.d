module uim.studio.domain.types.toolchain;

import uim.studio.domain.entities.report : Location;

@safe:

/// A compiler and the fixed commands that use it. Commands come from the
/// configuration of the operator and never from a request.
///
/// Placeholders in commands: `{executable}`, `{mode}` (debug or release),
/// `{output}` (path of the program) and `{sources}` (one argument per file).
struct Compiler {
    string id;
    string name;
    string language;        /// Id of the language it translates
    string executable;
    string[] buildCommand;
    string[] testCommand;   /// Empty if the compiler has no test runner

    bool usesDub() const pure nothrow @nogc {
        return buildCommand.length && buildCommand[0] == "dub";
    }
}

struct CompilerStatus {
    Compiler compiler;
    bool isAvailable;
    string details;         /// Version, or why it cannot be used
}

/// A compiler that uses dub, which knows dmd, ldc2 and gdc.
Compiler dubCompiler(string id, string name, string executable) pure {
    static immutable options = ["--compiler={executable}", "--skip-registry=all"];
    return Compiler(id, name, "d", executable,
        ["dub", "build", "--build={mode}"] ~ options, ["dub", "test"] ~ options);
}

Compiler[] defaultCompilers() pure {
    return [
        dubCompiler("dmd", "DMD", "dmd"),
        dubCompiler("ldc2", "LDC", "ldc2"),
        dubCompiler("gdc", "GDC", "gdc")
    ];
}

/// Replace the placeholders of a command.
string[] expandCommand(const string[] command, string executable, string mode, string output,
    const string[] sources) pure {
    import std.array : replace;

    string[] result;
    foreach (argument; command) {
        if (argument == "{sources}") {
            result ~= sources;
        } else {
            result ~= argument.replace("{executable}", executable).replace("{mode}", mode)
                .replace("{output}", output);
        }
    }
    return result;
}

enum BuildAction { compile, run, test }

/// The last two make programs write a profile. Only dub knows them.
enum BuildMode { debug_, release, profile, profileMemory }

string label(BuildMode mode) pure nothrow @nogc {
    final switch (mode) {
        case BuildMode.debug_: return "debug";
        case BuildMode.release: return "release";
        case BuildMode.profile: return "profile";
        case BuildMode.profileMemory: return "profile-gc";
    }
}

/// What the program gets when it is started.
struct ProgramInput {
    string[] arguments;
    string standardInput;
    bool usesAccess;       /// Whether it may use the configured local resources
}

/// End of one external command.
struct CommandResult {
    int exitCode;
    string output;
    bool isTimeout;
    bool isTruncated;

    bool isSuccess() const pure nothrow @nogc {
        return exitCode == 0 && !isTimeout && !isTruncated;
    }
}

enum Severity { error, warning, note }

/// Message of a compiler about a line of code.
struct Diagnostic {
    Location location;
    size_t column;         /// 0 if unknown
    Severity severity;
    string message;
}

struct BuildResult {
    BuildAction action;
    CommandResult build;
    bool hasRun;           /// Whether the program was started
    CommandResult program;
    Diagnostic[] diagnostics;
}

unittest {
    const gdc = defaultCompilers[2];
    assert(expandCommand(gdc.buildCommand, gdc.executable, "debug", "", null)
        == ["dub", "build", "--build=debug", "--compiler=gdc", "--skip-registry=all"]);
    assert(expandCommand(["{executable}", "-o", "{output}", "{sources}"], "cc", "debug", "/p", ["a b.c", "c.c"])
        == ["cc", "-o", "/p", "a b.c", "c.c"]);
}
