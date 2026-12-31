module uim.studio.application.usecases.manageprojects;

import std.algorithm : canFind, filter, map, sort;
import std.array : array, join;
import std.exception : enforce;
import uim.studio.application.dtos.project : validFiles;
import uim.studio.domain.entities.account;
import uim.studio.domain.entities.sharedproject;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.services.projectfiles;
import uim.studio.domain.types.folder;
import uim.studio.domain.types.identity;
import uim.studio.domain.types.workspace : validPath;
import uim.studio.ports.gateways.secrets;
import uim.studio.ports.repositories.accounts;

/// A shared project as one user sees it.
struct ProjectView {
    SharedProject project;
    ProjectRight right;
    Folder folder;       /// Only filled when the files are read
}

/// Projects on the server that users and groups of one tenant work on together.
final class ManageProjects {
    enum maxProjects = 1000;
    private AccountStores stores;
    private Secrets secrets;

    this(AccountStores stores, Secrets secrets) {
        this.stores = stores;
        this.secrets = secrets;
    }

    /// Projects that the user can at least read.
    ProjectView[] list(Identity by) {
        ProjectView[] result;
        const groups = groupsOf(by);
        foreach (project; stores.projects(by.tenant).list) {
            const right = rightOf(project, by, groups);
            if (right != ProjectRight.none) result ~= ProjectView(project, right);
        }
        result.sort!((a, b) => a.project.name < b.project.name);
        return result;
    }

    ProjectView create(Identity by, string name, string[string] files) {
        auto store = stores.projects(by.tenant);
        enforce!ConflictException(store.list.length < maxProjects, "Der Mandant hat bereits zu viele Projekte.");
        auto project = SharedProject("p" ~ secrets.randomToken[0 .. 20], name, by.user, null, 1, by.user);
        project.validate();
        checkFiles(files);
        stores.contents(by.tenant).save(ProjectContent(project.id, files, timesOf(files.keys)));
        store.save(project);
        return read(by, project.id);
    }

    /// Without the files, to notice changes of others.
    ProjectView state(Identity by, string id) {
        SharedProject project;
        // The same answer for missing and for foreign projects
        const isThere = stores.projects(by.tenant).find(id, project);
        const right = isThere ? rightOf(project, by, groupsOf(by)) : ProjectRight.none;
        enforce!NotFoundException(right != ProjectRight.none, "Das Projekt gibt es nicht, oder es ist nicht freigegeben.");
        return ProjectView(project, right);
    }

    ProjectView read(Identity by, string id) {
        auto result = state(by, id);
        result.folder.path = id;
        result.folder.name = result.project.name;
        const stored = contentOf(by, id);
        foreach (file, text; stored.files) result.folder.files[file] = text;
        foreach (file, time; stored.times) result.folder.times[file] = time;
        foreach (file, content; result.folder.files) result.folder.versions[file] = versionOf(content);
        return result;
    }

    /// Returns: the new versions of the changed files
    string[string] write(Identity by, string id, FileChange[] changes, bool isForced) {
        auto project = require(by, id, ProjectRight.write);
        foreach (change; changes)
            enforce!ValidationException(validPath(change.file), "Ungültiger Pfad " ~ change.file ~ ".");
        auto stored = contentOf(by, id);
        auto files = stored.files, times = stored.times;
        const conflicts = findConflicts(changes, (string file, out string content) {
            if (file !in files) return false;
            content = files[file];
            return true;
        });
        enforce!ConflictException(isForced || !conflicts.length, "Auf dem Server inzwischen geändert: " ~ conflicts.join(", ")
            ~ " (zuletzt von " ~ project.editor ~ ").");
        string[string] versions;
        foreach (change; changes) {
            if (change.isRemoved) {
                files.remove(change.file);
                times.remove(change.file);
            } else {
                files[change.file] = change.content;
                versions[change.file] = versionOf(change.content);
                foreach (file, time; timesOf([change.file])) times[file] = time;
            }
        }
        checkFiles(files);
        stores.contents(by.tenant).save(ProjectContent(id, files, times));
        project.revision++;
        project.editor = by.user;
        stores.projects(by.tenant).save(project);
        return versions;
    }

    ProjectView setMembers(Identity by, string id, ProjectMember[] members) {
        auto project = require(by, id, ProjectRight.manage);
        foreach (member; members) {
            User user;
            Group group;
            enforce!ValidationException(member.isGroup ? stores.groups(by.tenant).find(member.id, group)
                : stores.users(by.tenant).find(member.id, user), member.id ~ " gibt es nicht.");
        }
        project.members = members.filter!(item => item.isGroup || item.id != project.owner).array;
        project.validate();
        stores.projects(by.tenant).save(project);
        // Users can remove themselves
        return ProjectView(project, rightOf(project, by, groupsOf(by)));
    }

    void remove(Identity by, string id) {
        require(by, id, ProjectRight.manage);
        stores.projects(by.tenant).remove(id);
        stores.contents(by.tenant).remove(id);
    }

    private SharedProject require(Identity by, string id, ProjectRight right) {
        auto view = state(by, id);
        enforce!ForbiddenException(view.right >= right, right == ProjectRight.write
            ? "Dieses Projekt ist für dich nur lesbar." : "Dafür ist das Recht „verwalten“ im Projekt nötig.");
        return view.project;
    }

    private ProjectContent contentOf(Identity by, string id) {
        ProjectContent content;
        enforce!NotFoundException(stores.contents(by.tenant).find(id, content), "Die Dateien des Projekts fehlen.");
        return content;
    }

    private static long[string] timesOf(const string[] files) {
        import std.datetime.systime : Clock;
        const now = Clock.currTime.toUnixTime * 1000;
        long[string] result;
        foreach (file; files) result[file] = now;
        return result;
    }

    private static void checkFiles(string[string] files) {
        import std.json : JSONOptions, JSONValue;
        enforce!ValidationException(validFiles(JSONValue(files).toString(JSONOptions.doNotEscapeSlashes)),
            "Ungültige Projektdateien. Erlaubt sind 256 Dateien und 1 MiB mit dub.json oder dub.sdl.");
    }

    private string[] groupsOf(Identity by) {
        return stores.groups(by.tenant).list.filter!(group => group.members.canFind(by.user)).map!(group => group.id).array;
    }

    /// Admins can manage all projects of their tenant, for example after a user has left.
    private static ProjectRight rightOf(const SharedProject project, Identity by, const string[] groups) {
        return by.role >= Role.admin ? ProjectRight.manage : project.rightOf(by.user, groups);
    }
}

unittest {
    import std.exception : assertThrown;
    import uim.studio.application.usecases.manageaccounts : FakeSecrets, MemoryAccounts;

    auto stores = new MemoryAccounts;
    foreach (id; ["ada", "bob", "eve"]) stores.users("acme").save(User(id, id, "x"));
    stores.groups("acme").save(Group("team", "Team", ["bob"]));
    auto projects = new ManageProjects(stores, new FakeSecrets);
    const ada = Identity("acme", "ada"), bob = Identity("acme", "bob"), eve = Identity("acme", "eve");
    auto view = projects.create(ada, "demo", ["dub.sdl": "name \"x\"", "a.d": "one\r\n"]);
    const id = view.project.id;
    assert(view.right == ProjectRight.manage && projects.list(bob).length == 0);
    assertThrown!NotFoundException(projects.read(bob, id));
    projects.setMembers(ada, id, [ProjectMember(true, "team", ProjectRight.read)]);
    assert(projects.list(bob).length == 1);
    assertThrown!ForbiddenException(projects.setMembers(bob, id, null));
    // The other tenant and users outside of the group see nothing
    assertThrown!NotFoundException(projects.read(eve, id));
    assertThrown!NotFoundException(projects.read(Identity("other", "ada", "", Role.operator), id));

    auto change = FileChange("a.d", false, "two\n", projects.read(bob, id).folder.versions["a.d"]);
    assertThrown!ForbiddenException(projects.write(bob, id, [change], false));
    projects.setMembers(ada, id, [ProjectMember(true, "team", ProjectRight.write)]);
    projects.write(bob, id, [change], false);
    view = projects.read(ada, id);
    assert(view.folder.files["a.d"] == "two\r\n" && view.project.revision == 2 && view.project.editor == "bob");
    assert(view.folder.times.length == 2 && view.folder.times["a.d"] > 0);
    change.content = "three\n";
    assertThrown!ConflictException(projects.write(ada, id, [change], false));
    projects.write(ada, id, [change], true);
    assertThrown!ValidationException(projects.write(ada, id, [FileChange("dub.sdl", true)], true));
    assertThrown!ValidationException(projects.write(ada, id, [FileChange("../x", false, "x")], true));
    assertThrown!ValidationException(projects.setMembers(ada, id, [ProjectMember(false, "nobody", ProjectRight.read)]));
    assertThrown!ForbiddenException(projects.remove(bob, id));
    projects.remove(ada, id);
    assert(!projects.list(ada).length);
}
