module app;

import std.process : environment;
import std.stdio : stderr;
import uim.studio.container;
import uim.studio.domain.exceptions.errors;
import uim.studio.infrastructure.configuration.settings;
import uim.studio.presentation.http.server;

int main() {
    import core.sys.posix.sys.stat : umask;
    umask(0x3f); // owner-only files and directories
    try {
        return serve(new Container(loadSettings(environment.get("STUDIO_CONFIG"), environment.toAA)));
    } catch (StudioException error) {
        stderr.writeln(error.msg);
        return 64;
    }
}
