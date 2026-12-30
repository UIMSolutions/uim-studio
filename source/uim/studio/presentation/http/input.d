module uim.studio.presentation.http.input;

import std.algorithm : canFind;
import std.array : split;
import std.conv : to;
import std.string : indexOf, strip;
import uim.studio.domain.entities.performance : ProfileKind;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.debugging;
import uim.studio.domain.types.recipe : RecipeFormat;
import uim.studio.domain.types.toolchain;
import uim.studio.ports.gateways.toolchain;

BuildAction parseAction(string text) {
    switch (text) {
        case "compile": return BuildAction.compile;
        case "run": return BuildAction.run;
        case "test": return BuildAction.test;
        default: throw new NotFoundException("Unbekannte Aktion.");
    }
}

RecipeFormat parseRecipeFormat(string text) {
    switch (text) {
        case "json": return RecipeFormat.json;
        case "sdl": return RecipeFormat.sdl;
        default: throw new ValidationException("Unbekanntes Format.");
    }
}

ProfileKind parseProfileKind(string text) {
    switch (text) {
        case "time": return ProfileKind.time;
        case "memory": return ProfileKind.memory;
        default: throw new ValidationException("Unbekannte Art von Profil.");
    }
}

BuildMode parseMode(string text) {
    switch (text) {
        case "", "debug": return BuildMode.debug_;
        case "release": return BuildMode.release;
        default: throw new ValidationException("Unbekannter Build-Typ.");
    }
}

DebugCommand parseCommand(string text) {
    switch (text) {
        case "next": return DebugCommand.next;
        case "step": return DebugCommand.step;
        case "finish": return DebugCommand.finish;
        case "continue": return DebugCommand.continue_;
        case "pause": return DebugCommand.pause;
        case "stop": return DebugCommand.stop;
        case "inspect": return DebugCommand.inspect;
        default: throw new NotFoundException("Unbekannter Debug-Befehl.");
    }
}

/// Read breakpoints in the form `file:line`.
Breakpoint[] parseBreakpoints(string[] items) {
    Breakpoint[] result;
    foreach (item; items) {
        const colon = item.indexOf(':');
        try result ~= Breakpoint(item[0 .. colon < 0 ? 0 : colon], item[colon + 1 .. $].to!uint);
        catch (Exception) throw new ValidationException("Ungültiger Haltepunkt.");
    }
    return result;
}

unittest {
    import std.exception : assertThrown;

    assert(parseBreakpoints(["source/app.d:12"]) == [Breakpoint("source/app.d", 12)]);
    foreach (bad; ["", "a", "a:", "a:-1", "a:b"]) assertThrown!ValidationException(parseBreakpoints([bad]));
}
