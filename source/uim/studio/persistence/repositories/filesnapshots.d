module uim.studio.persistence.repositories.filesnapshots;

import std.file;
import std.path : buildPath, baseName;
import std.string : endsWith;
import std.uuid : randomUUID;
import uim.studio.domain.types.workspace;
import uim.studio.ports.repositories.snapshots;

final class FileSnapshots : SnapshotStore {
    private string root;
    this(string directory) {
        root = directory;
        mkdirRecurse(root);
    }

    bool insert(WorkspaceId id, string data) {
        import std.exception : enforce;
        enforce(validName(id.value));
        auto target = buildPath(root, id.value ~ ".json");
        if (exists(target)) return false;
        auto tmp = buildPath(root, randomUUID().toString ~ ".tmp");
        scope(exit) if (exists(tmp)) remove(tmp);
        write(tmp, data);
        // Hard links publish a complete file and never replace an existing name.
        import core.sys.posix.unistd : link;
        import std.string : toStringz;
        if (link(tmp.toStringz, target.toStringz) == 0) return true;
        if (exists(target)) return false;
        throw new Exception("Snapshot storage unavailable");
    }

    string lookup(WorkspaceId id) {
        if (!validName(id.value)) return null;
        auto path = buildPath(root, id.value ~ ".json");
        if (!exists(path) || isSymlink(path) || !isFile(path) || getSize(path) > maxBytes)
            return null;
        return readText(path);
    }

    string[] names() {
        string[] result;
        foreach (entry; dirEntries(root, SpanMode.shallow)) {
            auto file = baseName(entry.name);
            if (!entry.isSymlink && entry.isFile && file.endsWith(".json") && validName(file[0 .. $-5]))
                result ~= file[0 .. $-5];
        }
        return result;
    }
}

unittest {
    auto root = buildPath(tempDir(), randomUUID().toString);
    auto store = new FileSnapshots(root);
    scope(exit) rmdirRecurse(root);
    auto id = WorkspaceId("test");
    assert(store.insert(id, "first"));
    assert(!store.insert(id, "second"));
    assert(store.lookup(id) == "first");
    assert(store.names() == ["test"]);
}
