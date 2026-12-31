module uim.studio.application.usecases.managefolders;

import std.exception : enforce;
import std.path : buildNormalizedPath, isAbsolute;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.services.projectfiles : isHidden;
import uim.studio.domain.types.folder;
import uim.studio.domain.types.workspace : validPath;
import uim.studio.ports.repositories.folders;

/// Edits projects in directories that the user has chosen.
final class ManageFolders {
    private FolderStore store;
    private bool isEnabled;

    this(FolderStore store, bool isEnabled) {
        this.store = store;
        this.isEnabled = isEnabled;
    }

    bool isAvailable() const { return isEnabled; }

    Folder read(string directory) { return store.read(checked(directory)); }

    string[string] write(string directory, FileChange[] changes, bool isForced) {
        const path = checked(directory);
        enforce!ValidationException(changes.length <= 256, "Höchstens 256 Dateien sind möglich.");
        foreach (index, change; changes) {
            enforce!ValidationException(validPath(change.file), "Ungültiger Pfad " ~ change.file ~ ".");
            foreach (other; changes[0 .. index])
                enforce!ValidationException(other.file != change.file, "Doppelter Pfad " ~ change.file ~ ".");
        }
        return store.write(path, changes, isForced);
    }

    /// Unlike changes of files, this happens at once.
    void createDirectory(string directory, string path) {
        const root = checked(directory);
        enforce!ValidationException(validPath(path) && !isHidden(path), "Ungültiger Pfad " ~ path ~ ".");
        store.createDirectory(root, path);
    }

    private string checked(string directory) const {
        enforce!UnavailableException(isEnabled, "Projekte in Ordnern gibt es nur im Desktop-Modus.");
        enforce!ValidationException(directory.isAbsolute, "Der Ordner braucht einen vollständigen Pfad.");
        return directory.buildNormalizedPath;
    }
}

unittest {
    import std.exception : assertThrown;

    final class FakeFolders : FolderStore {
        Folder read(string directory) { return Folder(directory); }
        string[string] write(string, FileChange[] changes, bool) { return [changes[0].file: "1"]; }
        void createDirectory(string directory, string path) { created ~= directory ~ ":" ~ path; }
        string[] created;
    }

    auto store = new FakeFolders;
    auto folders = new ManageFolders(store, true);
    assert(folders.read("/srv/a/../b/").path == "/srv/b");
    assert(folders.write("/srv/b", [FileChange("a.d")], false) == ["a.d": "1"]);
    assertThrown!ValidationException(folders.read("srv"));
    assertThrown!ValidationException(folders.write("/srv/b", [FileChange("../a.d")], false));
    assertThrown!ValidationException(folders.write("/srv/b", [FileChange("a.d"), FileChange("a.d")], false));
    folders.createDirectory("/srv/b/", "source/domain");
    foreach (path; ["", "../x", "/x", "a//b", ".git/x", "node_modules"])
        assertThrown!ValidationException(folders.createDirectory("/srv/b", path));
    assert(store.created == ["/srv/b:source/domain"]);
    assertThrown!UnavailableException(new ManageFolders(new FakeFolders, false).read("/srv/b"));
}
