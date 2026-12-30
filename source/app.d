module app;

import std.process : environment;
import std.stdio : stderr, writeln;
import uim.studio.container;
import uim.studio.domain.exceptions.errors;
import uim.studio.infrastructure.configuration.settings;
import uim.studio.presentation.desktop.launcher;
import uim.studio.presentation.http.server;

int main(string[] arguments) {
    import core.sys.posix.sys.stat : umask;
    umask(0x3f); // owner-only files and directories
    const argument = arguments.length == 2 ? arguments[1] : "";
    if (arguments.length > 2 || (argument.length && argument != "--desktop" && argument != windowArgument)) {
        writeln("uim-studio            Start the server\nuim-studio --desktop  Start the server and show it in a window\n\n",
            "Settings are described in the README.");
        return argument == "--help" ? 0 : 64;
    }
    try {
        if (argument == windowArgument) return runWindow();
        const isDesktop = argument.length > 0;
        auto settings = loadSettings(environment.get("STUDIO_CONFIG"), environment.toAA, isDesktop);
        return isDesktop ? runDesktop(settings) : serve(new Container(settings));
    } catch (StudioException error) {
        stderr.writeln(error.msg);
        return 64;
    }
}
