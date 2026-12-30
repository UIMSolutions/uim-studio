module uim.studio.domain.services.projectfiles;

import std.algorithm : canFind, endsWith, sort, startsWith;
import std.array : replace, split;
import uim.studio.domain.types.folder;
import uim.studio.domain.types.recipe;
import uim.studio.domain.types.workspace : maxBytes;

/// Leaves room for changes, because larger projects are refused by the tools.
enum maxProjectFiles = 240;
/// ditto
enum maxProjectSize = maxBytes - 128 * 1024;

/// Files that belong to tools and not to the project.
bool isHidden(string path) @safe pure {
    foreach (part; path.split("/")) if (part.startsWith(".") || part == "node_modules") return true;
    return false;
}

/// The most important files first, because there may be too many.
void sortByImportance(string[] files) {
    static int rank(string file) {
        if (file == RecipeFormat.json.fileName || file == RecipeFormat.sdl.fileName) return 0;
        return file.endsWith(".d") || file.endsWith(".di") || file == "dub.selections.json" ? 1 : 2;
    }
    files.sort!((a, b) => rank(a) != rank(b) ? rank(a) < rank(b) : a < b);
}

/// Collects text files until the project is full.
struct FileCollector {
    Folder folder;
    private size_t size;

    bool isFull() const { return folder.files.length >= maxProjectFiles; }

    void add(string file, const(ubyte)[] data, string version_) {
        const content = cast(string) data.idup;
        const length = isText(content) ? jsonSize(file) + jsonSize(content) : 0;
        if (!length || isFull || size + length > maxProjectSize) {
            skip(file);
            return;
        }
        size += length;
        folder.files[file] = content;
        folder.versions[file] = version_;
    }

    void skip(string file) { folder.skipped ~= file; }

    private static bool isText(string content) {
        import std.utf : UTFException, validate;
        try validate(content);
        catch (UTFException) return false;
        return !content.canFind('\0');
    }

    private static size_t jsonSize(string text) {
        import std.json : JSONOptions, JSONValue;
        return JSONValue(text).toString(JSONOptions.doNotEscapeSlashes).length + 1;
    }
}

/// Identifies the content of a file.
string versionOf(string content) {
    import std.digest : toHexString;
    import std.digest.sha : sha256Of;
    return sha256Of(content).toHexString.idup;
}

/// The editor only knows line feeds. Files keep the line endings that they have.
string withLineEndingsOf(string content, string current) @safe pure {
    return current.canFind("\r\n") && !content.canFind('\r') ? content.replace("\n", "\r\n") : content;
}

/// Files that somebody else has changed since the version that the changes are based on.
/// Changes that are already done are no conflicts.
/// Params:
///   lookup = returns whether the file exists and its content
string[] findConflicts(FileChange[] changes, scope bool delegate(string file, out string content) lookup,
    string function(string) version_ = &versionOf) {
    string[] result;
    foreach (ref change; changes) {
        string current;
        const isThere = lookup(change.file, current);
        if (isThere) change.content = change.content.withLineEndingsOf(current);
        const isDone = isThere ? !change.isRemoved && current == change.content : change.isRemoved;
        if (!isDone && (isThere ? version_(current) : "") != change.version_) result ~= change.file;
    }
    return result;
}

unittest {
    assert(isHidden(".git/x") && isHidden("a/.b") && !isHidden("a/b.c"));
    auto files = ["z.d", "README.md", "dub.sdl"];
    sortByImportance(files);
    assert(files == ["dub.sdl", "z.d", "README.md"]);
    FileCollector collector;
    collector.add("a", cast(const(ubyte)[]) "x", "1");
    collector.add("b", [0xff], "1");
    collector.add("c", new ubyte[maxProjectSize], "1");
    assert(collector.folder.files == ["a": "x"] && collector.folder.skipped == ["b", "c"]);
    assert("a\nb".withLineEndingsOf("x\r\n") == "a\r\nb" && "a\n".withLineEndingsOf("") == "a\n");
}
