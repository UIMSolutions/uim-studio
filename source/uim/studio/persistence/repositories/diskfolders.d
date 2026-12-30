module uim.studio.persistence.repositories.diskfolders;

import std.algorithm : canFind, endsWith, sort, startsWith;
import std.array : array, join, replace;
import std.exception : enforce;
import std.file;
import std.path : baseName, buildPath, dirName, pathSplitter;
import std.uuid : randomUUID;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.folder;
import uim.studio.domain.types.recipe;
import uim.studio.domain.types.workspace : maxBytes, validPath;
import uim.studio.ports.repositories.folders;

/// Reads and writes the directories themselves, so other editors and Git see every saved change.
/// Symbolic links inside of a directory are never followed.
final class DiskFolders : FolderStore {
    /// Leaves room for changes, because larger projects are refused by the tools
    enum maxFiles = 240;
    enum maxSize = maxBytes - 128 * 1024;
    private enum maxEntries = 20_000;

    Folder read(string directory) {
        checkProject(directory);
        Folder result;
        result.path = directory;
        result.name = projectName(directory);
        size_t size;
        foreach (file; list(directory, result.skipped)) {
            const path = buildPath(directory, file);
            string content;
            const isText = result.files.length < maxFiles && getSize(path) <= maxSize && readsText(path, content);
            const length = isText ? jsonSize(file) + jsonSize(content) : 0;
            if (!isText || size + length > maxSize) {
                result.skipped ~= file;
                continue;
            }
            size += length;
            result.files[file] = content;
            result.versions[file] = versionOf(content);
        }
        enforce!ValidationException(recipeFile(result.files) !is null, "Die Paketbeschreibung ist nicht lesbar.");
        result.skipped.sort();
        return result;
    }

    string[string] write(string directory, FileChange[] changes, bool isForced) {
        checkProject(directory);
        string[] conflicts;
        foreach (ref change; changes) {
            const path = pathOf(directory, change.file);
            string current;
            if (exists(path)) current = cast(string) std.file.read(path);
            // CodeMirror only knows line feeds
            if (current.canFind("\r\n") && !change.content.canFind('\r'))
                change.content = change.content.replace("\n", "\r\n");
            const isDone = exists(path) ? !change.isRemoved && current == change.content : change.isRemoved;
            if (!isDone && (exists(path) ? versionOf(current) : "") != change.version_) conflicts ~= change.file;
        }
        enforce!ConflictException(isForced || !conflicts.length,
            "Im Ordner inzwischen geändert: " ~ conflicts.join(", ") ~ ".");

        string[string] versions;
        foreach (change; changes) {
            const path = pathOf(directory, change.file);
            if (change.isRemoved) {
                if (exists(path)) remove(path);
                continue;
            }
            replaceFile(path, change.content);
            versions[change.file] = versionOf(change.content);
        }
        return versions;
    }

    private static void checkProject(string directory) {
        enforce!NotFoundException(exists(directory) && isDir(directory), "Den Ordner " ~ directory ~ " gibt es nicht.");
        foreach (format; [RecipeFormat.json, RecipeFormat.sdl])
            if (isRegular(buildPath(directory, format.fileName))) return;
        throw new ValidationException("Der Ordner " ~ directory ~ " enthält weder dub.json noch dub.sdl.");
    }

    private static bool isRegular(string path) {
        return exists(path) && !isSymlink(path) && isFile(path);
    }

    /// Relative paths of the files, the most important ones first. Hidden files stay hidden.
    private static string[] list(string root, ref string[] skipped) {
        string[] result;
        size_t count;
        void visit(string prefix) {
            foreach (entry; dirEntries(buildPath(root, prefix), SpanMode.shallow, false)) {
                enforce!ValidationException(++count <= maxEntries, "Der Ordner hat mehr als 20000 Dateien.");
                const name = baseName(entry.name);
                if (name[0] == '.' || name == "node_modules") continue;
                const file = prefix.length ? prefix ~ "/" ~ name : name;
                if (entry.isSymlink || !validPath(file)) skipped ~= file;
                else if (entry.isDir) {
                    try visit(file);
                    catch (FileException) skipped ~= file; // Not readable
                } else if (entry.isFile) result ~= file;
            }
        }

        visit("");
        static int rank(string file) {
            if (file == RecipeFormat.json.fileName || file == RecipeFormat.sdl.fileName) return 0;
            return file.endsWith(".d") || file.endsWith(".di") || file == "dub.selections.json" ? 1 : 2;
        }
        result.sort!((a, b) => rank(a) != rank(b) ? rank(a) < rank(b) : a < b);
        return result;
    }

    private static bool readsText(string path, out string content) {
        import std.utf : UTFException, validate;

        try {
            content = cast(string) std.file.read(path);
            validate(content);
            return !content.canFind('\0');
        } catch (UTFException) {
            return false;
        } catch (FileException) {
            return false;
        }
    }

    private static size_t jsonSize(string text) {
        import std.json : JSONOptions, JSONValue;
        return JSONValue(text).toString(JSONOptions.doNotEscapeSlashes).length + 1;
    }

    private static string versionOf(string content) {
        import std.digest : toHexString;
        import std.digest.sha : sha256Of;
        return sha256Of(content).toHexString.idup;
    }

    /// Path of a file, none of whose parts is a link.
    private static string pathOf(string directory, string file) {
        string path = directory;
        foreach (part; file.pathSplitter) {
            enforce!ValidationException(!exists(path) || isDir(path), file ~ " liegt unter einer Datei.");
            path = buildPath(path, part);
            bool isLink;
            try isLink = isSymlink(path);
            catch (FileException) {} // Does not exist
            enforce!ValidationException(!isLink, file ~ " ist ein Link und wird nicht geändert.");
        }
        enforce!ValidationException(!exists(path) || isFile(path), file ~ " ist keine Datei.");
        return path;
    }

    /// Other programs see either the old or the new content. The server creates private files,
    /// but these belong to the user, so they get the permissions that are common in this place.
    private static void replaceFile(string path, string content) {
        const directory = path.dirName;
        if (!exists(directory)) createDirectory(directory);
        const mode = exists(path) ? getAttributes(path) : getAttributes(directory) & octalMode!"666";
        const temporary = buildPath(directory, "." ~ randomUUID().toString ~ ".tmp");
        scope(failure) if (exists(temporary)) remove(temporary);
        std.file.write(temporary, content);
        setAttributes(temporary, mode & octalMode!"7777");
        rename(temporary, path);
    }

    private static void createDirectory(string path) {
        const parent = path.dirName;
        if (!exists(parent)) createDirectory(parent);
        mkdir(path);
        setAttributes(path, getAttributes(parent) & octalMode!"7777");
    }

    private template octalMode(string digits) {
        import std.conv : octal;
        enum octalMode = octal!digits;
    }
}

unittest {
    import std.conv : octal;
    import std.exception : assertThrown;

    const root = buildPath(tempDir(), randomUUID().toString);
    scope(exit) rmdirRecurse(root);
    mkdirRecurse(buildPath(root, "source"));
    mkdirRecurse(buildPath(root, ".git"));
    const app = buildPath(root, "source/app.d");
    auto store = new DiskFolders;
    assertThrown!ValidationException(store.read(root));
    assertThrown!NotFoundException(store.read(root ~ "/missing"));
    write(buildPath(root, "dub.sdl"), "name \"x\"\n");
    write(app, "module app;\r\nvoid main() {}\r\n");
    setAttributes(app, octal!640);
    write(buildPath(root, "logo.png"), "\x89PNG\0");
    write(buildPath(root, ".git/config"), "");
    symlink("/etc/passwd", buildPath(root, "source/link.d"));
    symlink("/etc", buildPath(root, "etc"));

    auto folder = store.read(root);
    assert(folder.files.length == 2 && folder.files["source/app.d"].canFind("\r\n"));
    assert(folder.skipped == ["etc", "logo.png", "source/link.d"]);

    // Line endings and permissions stay
    auto change = FileChange("source/app.d", false, "module app;\nvoid main() { }\n", folder.versions["source/app.d"]);
    auto versions = store.write(root, [change, FileChange("views/a/b.dt", false, "p")], false);
    assert(readText(app) == "module app;\r\nvoid main() { }\r\n" && (getAttributes(app) & octal!777) == octal!640);
    assert(versions == ["source/app.d": store.read(root).versions["source/app.d"],
        "views/a/b.dt": store.read(root).versions["views/a/b.dt"]]);

    // Changes of others are only replaced on request, and then nothing else is written either
    write(app, "// other\n");
    change.content = "// mine\n";
    auto both = [FileChange("new.d", false, "x"), change];
    assertThrown!ConflictException(store.write(root, both, false));
    assert(readText(app) == "// other\n" && !exists(buildPath(root, "new.d")));
    store.write(root, both, true);
    assert(readText(app) == "// mine\n");
    store.write(root, both, false); // Already done
    assertThrown!ConflictException(store.write(root, [FileChange("new.d", true)], false));
    store.write(root, [FileChange("new.d", true, null, store.read(root).versions["new.d"])], false);
    assert(!exists(buildPath(root, "new.d")));

    foreach (file; ["source/link.d", "etc/x", "source", "dub.sdl/x"])
        assertThrown!ValidationException(store.write(root, [FileChange(file, false, "x")], true));
}
