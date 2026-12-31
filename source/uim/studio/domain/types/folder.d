module uim.studio.domain.types.folder;

@safe:

/// A project in a directory of this computer.
struct Folder {
    string path;
    string name;               /// Valid project name made from the name of the directory
    string[string] files;
    string[string] versions;   /// Identifies the content of each file
    long[string] times;        /// Last change in milliseconds since 1970, if known
    string[] directories;      /// Relative paths of all directories, also of empty ones, if known
    string[] skipped;          /// Files that the studio cannot edit, for example images
}

/// What to do with one file of a directory.
struct FileChange {
    string file;
    bool isRemoved;
    string content;
    string version_;           /// Version that the change is based on, or empty for a new file
}

/// Project name for a directory.
string projectName(string directory) pure {
    import std.ascii : isAlphaNum, isLower, toLower;
    import std.path : baseName;
    import std.string : strip;

    string result;
    foreach (char c; directory.baseName) {
        if (isAlphaNum(c)) result ~= toLower(c);
        else if (result.length && result[$ - 1] != '-') result ~= '-';
    }
    result = result.strip("-");
    if (!result.length || !isLower(result[0])) result = "projekt-" ~ result;
    if (result.length > 32) result = result[0 .. 32];
    return result.strip("-");
}

unittest {
    import uim.studio.domain.types.workspace : validName;

    assert(projectName("/srv/My_App 2") == "my-app-2" && projectName("/srv/.x") == "x");
    foreach (path; ["/", "/srv/2048", "/srv/ä", "/srv/a-very-long-name-for-a-directory--of-a-project"])
        assert(validName(projectName(path)), projectName(path));
}
