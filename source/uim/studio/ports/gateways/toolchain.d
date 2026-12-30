module uim.studio.ports.gateways.toolchain;

import uim.studio.domain.entities.performance : Measurement;
import uim.studio.domain.types.debugging;
import uim.studio.domain.types.recipe : RecipeFormat;
import uim.studio.domain.types.toolchain;

/// A project that is ready for a compiler.
struct BuildJob {
    string project;
    string[string] files;
    string[] sources;      /// Files in the language of the compiler
    Compiler compiler;
    BuildMode mode;
}

/// Driven port: runs compilers and compiled programs, isolated from the rest of the computer.
interface Toolchain {
    CompilerStatus status(Compiler compiler);
    CommandResult build(BuildJob job);
    CommandResult test(BuildJob job);
    /// Start the program that `build` has created.
    CommandResult run(BuildJob job, ProgramInput input);
    /// Start the program that `build` has created several times and measure how long it takes.
    /// Stops at the first run that fails.
    Measurement measure(BuildJob job, ProgramInput input, uint runs);
    /// What the last run wrote because of the build mode `profile` or `profileMemory`, or null.
    string readProfile(BuildJob job);
    /// Translate a recipe into the other format. Comments and formatting get lost.
    /// Throws: ValidationException if the recipe has errors
    string convertRecipe(string content, RecipeFormat target);
}

/// Driven port: controls one program at a time.
interface Debugger {
    /// Whether a debugger is installed.
    bool isAvailable();
    /// Start the program that `Toolchain.build` has created. It pauses at the
    /// breakpoints, or at the start of main if there are none.
    /// Params:
    ///   watches = paths of values that every state contains
    DebugState start(BuildJob job, ProgramInput input, Breakpoint[] breakpoints, string[] watches);
    /// Replace the watched values.
    DebugState watch(string session, string[] watches);
    DebugState execute(string session, DebugCommand command);
    /// Whether a program is currently being debugged.
    bool isActive();
    /// End the current program, for example because the server stops.
    void close();
}

struct Breakpoint {
    string file;
    size_t line;
}
