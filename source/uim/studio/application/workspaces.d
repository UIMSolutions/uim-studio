module uim.studio.application.workspaces;

import std.json;
import std.string : startsWith;
import uim.studio.domain.workspace;
import uim.studio.ports.snapshots;

bool validFiles(string data) {
    if (data.length > maxBytes) return false;
    try {
        auto files = parseJSON(data, 3).object;
        if (files.length > 256 || !("dub.json" in files) || !("source/app.d" in files))
            return false;
        foreach (path, file; files) {
            if (!validPath(path) || file.type != JSONType.string) return false;
            foreach (other; files.byKey)
                if (other.startsWith(path ~ "/")) return false;
        }
        return true;
    } catch (JSONException e) { return false; }
}

enum SaveResult { invalid, created, conflict }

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
    assert(validFiles(`{"dub.json":"{}","source/app.d":"void main(){}"}`));
    foreach (bad; ["", "[]", "{}", "null", `{"dub.json":1,"source/app.d":""}`,
        `{"dub.json":"","source/app.d":"","../x":""}`,
        `{"dub.json":"","source/app.d":"","source":""}`])
        assert(!validFiles(bad));
}
