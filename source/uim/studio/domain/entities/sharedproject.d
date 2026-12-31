module uim.studio.domain.entities.sharedproject;

import std.algorithm : canFind, max;
import std.exception : enforce;
import uim.studio.domain.entities.account : check;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.workspace : validName;

@safe:

/// Every right includes the previous ones.
enum ProjectRight { none, read, write, manage }

/// A user or a group that works on a project.
struct ProjectMember {
    bool isGroup;
    string id;
    ProjectRight right;
}

/// A project on the server. Its files are stored separately, because they are large.
struct SharedProject {
    string id;
    string name;
    string owner;              /// Always has all rights
    ProjectMember[] members;
    ulong revision;            /// Grows with every change of the files
    string editor;             /// Who made the last change

    void validate() const {
        check(id, name);
        enforce!ValidationException(validName(name), "Ungültiger Projektname.");
        enforce!ValidationException(members.length <= 200, "Höchstens 200 Mitglieder sind möglich.");
        foreach (index, member; members) {
            enforce!ValidationException(validName(member.id) && member.right != ProjectRight.none, "Ein Mitglied ist ungültig.");
            foreach (other; members[0 .. index])
                enforce!ValidationException(other.id != member.id || other.isGroup != member.isGroup,
                    "Das Mitglied " ~ member.id ~ " ist doppelt.");
        }
    }

    /// The highest right that a user has directly or through one of the groups.
    ProjectRight rightOf(string user, const string[] groups) const pure nothrow {
        if (user == owner) return ProjectRight.manage;
        auto result = ProjectRight.none;
        foreach (member; members)
            if (member.isGroup ? groups.canFind(member.id) : member.id == user) result = max(result, member.right);
        return result;
    }
}

struct ProjectContent {
    string id;
    string[string] files;
    long[string] times;   /// Last change of each file in milliseconds since 1970, if known

    void validate() const {
        import uim.studio.domain.types.workspace : validFileSet;
        enforce!ValidationException(validName(id) && validFileSet(files), "Ungültige Projektdateien.");
    }
}

unittest {
    const project = SharedProject("p", "p", "ada", [ProjectMember(false, "bob", ProjectRight.read),
        ProjectMember(true, "team", ProjectRight.write), ProjectMember(true, "bob", ProjectRight.manage)]);
    project.validate();
    assert(project.rightOf("ada", null) == ProjectRight.manage && project.rightOf("eve", ["other"]) == ProjectRight.none);
    assert(project.rightOf("bob", null) == ProjectRight.read && project.rightOf("bob", ["team"]) == ProjectRight.write);
}
