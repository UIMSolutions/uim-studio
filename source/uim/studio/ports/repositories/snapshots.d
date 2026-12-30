module uim.studio.ports.repositories.snapshots;

import uim.studio.domain.types.workspace : WorkspaceId;

/// Driven port: named, immutable copies of projects.
interface SnapshotStore {
    bool insert(WorkspaceId id, string data);
    string lookup(WorkspaceId id);
    string[] names();
}
