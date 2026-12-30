module uim.studio.application.usecases.managerepositories;

import std.exception : enforce;
import std.string : strip;
import uim.studio.domain.entities.account;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.repository;
import uim.studio.domain.types.workspace : validPath;
import uim.studio.ports.gateways.repositoryhost;
import uim.studio.ports.gateways.secrets;
import uim.studio.ports.repositories.items;

/// Repositories on GitHub, with the access data in the profile of one user.
final class ManageRepositories {
    private enum service = "github";
    private RepositoryHost host;
    private ItemStore!Credential credentials;
    private Secrets secrets;
    private string context;
    private bool isProtected;

    /// Params:
    ///   context = identifies the user, whose stored token is useless for others
    ///   isProtected = whether nobody else can use this server under the name of the user
    this(RepositoryHost host, ItemStore!Credential credentials, Secrets secrets, string context, bool isProtected) {
        this.host = host;
        this.credentials = credentials;
        this.secrets = secrets;
        this.context = context;
        this.isProtected = isProtected;
    }

    bool canStoreToken() const { return isProtected; }

    /// Name on GitHub, or null without a token.
    string login() {
        Credential credential;
        return credentials.find(service, credential) ? credential.login : null;
    }

    /// Check a token and store it. It can only be replaced or removed, but not read again.
    void setToken(string token) {
        enforce!ForbiddenException(isProtected, "Tokens werden nur gespeichert, wenn der Server geschützt ist: "
            ~ "Mit STUDIO_TOKEN=auto, mit Benutzerkonten oder im Desktop-Modus starten.");
        token = token.strip;
        import std.algorithm : all;
        import std.ascii : isAlphaNum;
        enforce!ValidationException(token.length >= 10 && token.length <= 500 && token.all!(c => isAlphaNum(c) || c == '_' || c == '-'),
            "Das ist kein Token von GitHub.");
        const name = host.loginOf(token);
        credentials.save(Credential(service, name, secrets.seal(token, context)));
    }

    void removeToken() { credentials.remove(service); }

    Repository[] list() {
        const token = this.token;
        enforce!ValidationException(token.length, "Für die eigenen Repositorys fehlt ein Token im Profil.");
        return host.list(token);
    }

    string[] branches(string repository) { return host.branches(token, RepositoryReference.parse(repository)); }

    RepositoryContent read(string repository, string branch, string known) {
        return host.read(token, RepositoryReference.parse(repository, branch), known);
    }

    CommitResult commit(CommitRequest request) {
        const token = this.token;
        enforce!ValidationException(token.length, "Zum Schreiben fehlt ein Token im Profil.");
        request.message = request.message.strip;
        enforce!ValidationException(request.message.length && request.message.length <= 5000, "Der Commit braucht eine Beschreibung.");
        enforce!ValidationException(request.repository.branch.length, "Der Branch fehlt.");
        enforce!ValidationException(!request.target.length || validBranch(request.target), "Der Name des Branches ist ungültig.");
        enforce!ValidationException(request.changes.length && request.changes.length <= 256, "Möglich sind 1 bis 256 Dateien.");
        foreach (index, change; request.changes) {
            enforce!ValidationException(validPath(change.file), "Ungültiger Pfad " ~ change.file ~ ".");
            foreach (other; request.changes[0 .. index])
                enforce!ValidationException(other.file != change.file, "Doppelter Pfad " ~ change.file ~ ".");
        }
        return host.commit(token, request);
    }

    private string token() {
        Credential credential;
        return credentials.find(service, credential) ? secrets.open(credential.secret, context) : null;
    }
}

unittest {
    import std.exception : assertThrown;
    import uim.studio.application.usecases.manageaccounts : FakeSecrets;
    import uim.studio.domain.types.folder;
    import uim.studio.persistence.repositories.memory : MemoryItems;

    static final class FakeHost : RepositoryHost {
        string used;
        string loginOf(string token) { return "octocat"; }
        Repository[] list(string token) { used = token; return null; }
        string[] branches(string, RepositoryReference) { return ["main"]; }
        RepositoryContent read(string token, RepositoryReference, string) { used = token; return RepositoryContent.init; }
        CommitResult commit(string token, CommitRequest request) { return CommitResult("1", request.repository.branch); }
    }

    auto host = new FakeHost;
    auto items = new MemoryItems!Credential;
    auto repositories = new ManageRepositories(host, items, new FakeSecrets, "acme/ada", true);
    repositories.read("a/b", null, null);
    assert(host.used is null && repositories.login is null);
    assertThrown!ValidationException(repositories.list);
    assertThrown!ValidationException(repositories.setToken("not a token"));
    repositories.setToken(" ghp_0123456789 ");
    assert(repositories.login == "octocat" && items.list[0].secret == "acme/ada|ghp_0123456789");
    repositories.list;
    assert(host.used == "ghp_0123456789");
    auto request = CommitRequest(RepositoryReference("a", "b", "main"), null, "Text", [FileChange("a.d")]);
    assert(repositories.commit(request).commit == "1");
    request.changes[0].file = "../a";
    assertThrown!ValidationException(repositories.commit(request));
    request = CommitRequest(RepositoryReference("a", "b", "main"), null, " ", [FileChange("a.d")]);
    assertThrown!ValidationException(repositories.commit(request));
    repositories.removeToken();
    assert(repositories.login is null);
    assertThrown!ForbiddenException(
        new ManageRepositories(host, items, new FakeSecrets, "", false).setToken("ghp_0123456789"));
}
