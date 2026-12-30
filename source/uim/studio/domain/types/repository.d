module uim.studio.domain.types.repository;

import std.algorithm : all, any, canFind, endsWith, startsWith;
import std.array : split;
import std.ascii : isAlphaNum, isControl;
import std.exception : enforce;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.folder;

/// A repository and one of its branches.
struct RepositoryReference {
    string owner;
    string name;
    string branch;        /// Empty for the default branch

    string fullName() const @safe pure nothrow { return owner ~ "/" ~ name; }

    /// Read `owner/name` or an address such as `https://github.com/owner/name/tree/branch`.
    static RepositoryReference parse(string text, string branch = null) {
        foreach (prefix; ["https://github.com/", "http://github.com/", "github.com/", "git@github.com:"])
            if (text.startsWith(prefix)) { text = text[prefix.length .. $]; break; }
        while (text.endsWith("/")) text = text[0 .. $ - 1];
        const parts = text.split("/");
        enforce!ValidationException(parts.length == 2 || (parts.length > 3 && parts[2] == "tree"),
            "Das Repository braucht die Form besitzer/name.");
        RepositoryReference result;
        result.owner = parts[0];
        result.name = parts[1].endsWith(".git") ? parts[1][0 .. $ - 4] : parts[1];
        import std.array : join;
        result.branch = branch.length ? branch : parts.length > 3 ? parts[3 .. $].join("/") : null;
        enforce!ValidationException(validPart(result.owner) && validPart(result.name), "Der Name des Repositorys ist ungültig.");
        enforce!ValidationException(!result.branch.length || validBranch(result.branch), "Der Name des Branches ist ungültig.");
        return result;
    }

    private static bool validPart(string text) {
        return text.length && text.length <= 100 && text != "." && text != ".."
            && text.all!(c => isAlphaNum(c) || c == '-' || c == '_' || c == '.');
    }
}

bool validBranch(string text) {
    return text.length && text.length <= 200 && text[0] != '-' && !text.canFind("..") && !text.canFind("@{")
        && text.split("/").all!(part => part.length && part[0] != '.' && !part.endsWith(".lock") && part[$ - 1] != '.')
        && !text.any!(c => isControl(c) || " ~^:?*[\\%\"<>".canFind(c));
}

struct Repository {
    string name;          /// `owner/name`
    string branch;        /// The default branch in lists, otherwise the current one
    string description;
    bool isPrivate;
    bool canWrite;
}

/// The files of a branch.
struct RepositoryContent {
    Repository repository;
    string commit;
    Folder folder;
}

/// Changes that become one commit.
struct CommitRequest {
    RepositoryReference repository;   /// The branch that the changes are based on
    string target;                    /// New branch for the commit, or empty for the same one
    string message;
    FileChange[] changes;
    bool isForced;
}

struct CommitResult {
    string commit;
    string branch;
    string[string] versions;
}

unittest {
    import std.exception : assertThrown;

    foreach (text; ["a/b-1.c", "https://github.com/a/b-1.c", "https://github.com/a/b-1.c.git", "git@github.com:a/b-1.c.git"])
        assert(RepositoryReference.parse(text) == RepositoryReference("a", "b-1.c"));
    assert(RepositoryReference.parse("https://github.com/a/b/tree/x/y").branch == "x/y");
    foreach (bad; ["", "a", "a/b/c", "a/..", "../b", "a/b?x", "https://evil.example/a/b", "a/b#c"])
        assertThrown!ValidationException(RepositoryReference.parse(bad));
    foreach (bad; ["a..b", "/a", "a/", "a b", "-a", "a.lock", "a:b", "a%2f"])
        assertThrown!ValidationException(RepositoryReference.parse("a/b", bad));
}
