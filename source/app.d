module app;

import uim.studio.application.workspaces;
import uim.studio.infrastructure.disk;
import uim.studio.presentation.http;

void main() {
    import core.sys.posix.sys.stat : umask;
    umask(0x3f); // owner-only files and directories
    serve(new Workspaces(new DiskSnapshots("data/snapshots")));
}
