module uim.studio.application.usecases.managesnapshots;

import uim.studio.application.dtos.project : validFiles;
import uim.studio.domain.types.workspace;
import uim.studio.ports.repositories.snapshots;

enum SaveResult { invalid, created, conflict }

/// Saves named copies of projects and opens them again.
final class Workspaces {
    private SnapshotStore store;
    this(SnapshotStore store) { this.store = store; }

    SaveResult save(string name, string data) {
        if (!validName(name) || !validFiles(data)) return SaveResult.invalid;
        return store.insert(WorkspaceId(name), data) ? SaveResult.created : SaveResult.conflict;
    }

    string load(string name) {
        if (!validName(name)) return null;
        auto data = store.lookup(WorkspaceId(name));
        return validFiles(data) ? data : null;
    }

    string[] list() { return store.names(); }
}

unittest {
    import uim.studio.persistence.repositories.memory : MemorySnapshots;

    auto workspaces = new Workspaces(new MemorySnapshots);
    enum files = `{"dub.json":"{}","source/app.d":""}`;
    assert(workspaces.save("Demo", files) == SaveResult.invalid);
    assert(workspaces.save("demo", "{}") == SaveResult.invalid);
    assert(workspaces.save("demo", files) == SaveResult.created);
    assert(workspaces.save("demo", files) == SaveResult.conflict);
    assert(workspaces.load("demo") == files && workspaces.load("other") is null);
}
