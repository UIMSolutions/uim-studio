module uim.studio.ports.snapshots;

import uim.studio.domain.workspace : WorkspaceId;

interface SnapshotStore {
    bool insert(WorkspaceId id, string data);
    string lookup(WorkspaceId id);
    string[] names();
}
