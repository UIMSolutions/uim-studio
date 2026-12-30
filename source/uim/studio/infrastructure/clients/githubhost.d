module uim.studio.infrastructure.clients.githubhost;

import core.time : seconds;
import std.algorithm : canFind, map, startsWith;
import std.array : array, join, replace, split;
import std.conv : octal, to;
import std.exception : enforce;
import std.json;
import std.string : indexOf, representation;
import std.uri : encodeComponent;
import std.zip : ArchiveMember, ZipArchive;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.services.projectfiles;
import uim.studio.domain.types.folder;
import uim.studio.domain.types.repository;
import uim.studio.domain.types.workspace : validPath;
import uim.studio.ports.gateways.repositoryhost;
import vibe.http.client;
import vibe.http.common : HTTPMethod;
import vibe.stream.operations : readAll;
import vibe.stream.tls : TLSContext, TLSPeerValidationMode;

/// Uses the REST interface of GitHub. No Git is needed, and nothing is stored on the server.
final class GithubHost : RepositoryHost {
    private enum maxAnswer = 16 * 1024 * 1024;
    private enum maxArchive = 64 * 1024 * 1024;
    /// Files that are not in the archive, for example because of `export-ignore`
    private enum maxSingleFiles = 50;
    private string api;
    private HTTPClientSettings settings;

    /// Params:
    ///   api = address without a slash at the end
    ///   certificates = file with trusted certificates, or empty for those of the system
    this(string api, string certificates = null) {
        this.api = api;
        settings = new HTTPClientSettings;
        settings.connectTimeout = 10.seconds;
        settings.readTimeout = 30.seconds;
        const file = certificates.length ? certificates : systemCertificates();
        // By default, vibe.d accepts every certificate. If the file is missing, no connection is possible.
        settings.tlsContextSetup = (TLSContext context) @safe nothrow {
            try {
                context.peerValidationMode = TLSPeerValidationMode.trustedCert;
                if (file.length) context.useTrustedCertificateFile(file);
            } catch (Exception error) {
                import vibe.core.log : logError;
                logError("The certificates cannot be read: %s", error.msg);
            }
        };
    }

    private static string systemCertificates() {
        import std.file : exists;
        foreach (file; ["/etc/ssl/certs/ca-certificates.crt", "/etc/pki/tls/certs/ca-bundle.crt", "/etc/ssl/ca-bundle.pem",
            "/etc/ssl/cert.pem"]) if (exists(file)) return file;
        return null;
    }

    string loginOf(string token) { return call(HTTPMethod.GET, "/user", token)["login"].str; }

    Repository[] list(string token) {
        return call(HTTPMethod.GET, "/user/repos?per_page=100&sort=pushed", token).array.map!(item => repositoryOf(item)).array;
    }

    string[] branches(string token, RepositoryReference repository) {
        return call(HTTPMethod.GET, pathOf(repository) ~ "/branches?per_page=100", token).array
            .map!(item => item["name"].str).array;
    }

    RepositoryContent read(string token, RepositoryReference reference, string known) {
        RepositoryContent result;
        if (known.length && reference.branch.length) {
            // The usual case costs only one request
            result.commit = headOf(token, reference).commit;
            if (result.commit == known) {
                result.repository = Repository(reference.fullName, reference.branch);
                return result;
            }
        }
        result.repository = repositoryOf(call(HTTPMethod.GET, pathOf(reference), token));
        if (reference.branch.length) result.repository.branch = reference.branch;
        else reference.branch = result.repository.branch;
        const head = headOf(token, reference);
        result.commit = head.commit;
        auto tree = readTree(token, reference, head.tree);
        auto archive = readArchive(token, reference, head.commit);

        FileCollector collector;
        string[] files;
        foreach (path, entry; tree) {
            if (isHidden(path)) continue;
            if (entry.isRegular && validPath(path) && entry.size <= maxProjectSize) files ~= path;
            else collector.skip(path);
        }
        sortByImportance(files);
        uint count;
        foreach (path; files) {
            if (collector.isFull) {
                collector.skip(path);
                continue;
            }
            const(ubyte)[] data = archive.read(path);
            // Attributes can change or leave out files in the archive
            if (blobId(data) != tree[path].id) {
                if (++count > maxSingleFiles) {
                    collector.skip(path);
                    continue;
                }
                data = readBlob(token, reference, tree[path].id);
            }
            collector.add(path, data, tree[path].id);
        }
        result.folder = collector.folder;
        import std.algorithm : sort;
        result.folder.skipped.sort();
        result.folder.path = result.repository.name;
        result.folder.name = projectName("/" ~ reference.name);
        return result;
    }

    CommitResult commit(string token, CommitRequest request) {
        const repository = pathOf(request.repository);
        const head = headOf(token, request.repository);
        auto tree = readTree(token, request.repository, head.tree);
        foreach (change; request.changes) {
            const entry = change.file in tree;
            enforce!ValidationException(entry is null || entry.isRegular, change.file ~ " ist ein Link und wird nicht geändert.");
            foreach (index, char c; change.file)
                enforce!ValidationException(c != '/' || change.file[0 .. index] !in tree, change.file ~ " liegt unter einer Datei.");
        }
        const conflicts = findConflicts(request.changes, (string file, out string content) {
            if (file !in tree) return false;
            content = cast(string) readBlob(token, request.repository, tree[file].id).idup;
            return true;
        }, (string content) => blobId(content.representation));
        enforce!ConflictException(request.isForced || !conflicts.length,
            "Auf GitHub inzwischen geändert: " ~ conflicts.join(", ") ~ ".");

        CommitResult result;
        JSONValue[] entries;
        foreach (change; request.changes) {
            const entry = change.file in tree;
            JSONValue item = ["path": change.file, "mode": entry ? entry.mode : "100644", "type": "blob"];
            if (change.isRemoved) {
                if (entry is null) continue;
                item["sha"] = null;
            } else {
                item["content"] = change.content;
                result.versions[change.file] = blobId(change.content.representation);
                if (entry && entry.id == result.versions[change.file]) continue;
            }
            entries ~= item;
        }
        result.branch = request.target.length ? request.target : request.repository.branch;
        result.commit = head.commit;
        if (entries.length) {
            JSONValue body_ = ["base_tree": head.tree];
            body_["tree"] = entries;
            const created = call(HTTPMethod.POST, repository ~ "/git/trees", token, body_)["sha"].str;
            JSONValue commit = ["message": request.message, "tree": created];
            commit["parents"] = [head.commit];
            result.commit = call(HTTPMethod.POST, repository ~ "/git/commits", token, commit)["sha"].str;
        }
        if (result.branch != request.repository.branch) {
            call(HTTPMethod.POST, repository ~ "/git/refs", token,
                JSONValue(["ref": "refs/heads/" ~ result.branch, "sha": result.commit]));
        } else if (entries.length) {
            // Without force, GitHub refuses this if somebody was faster
            JSONValue update = ["sha": result.commit];
            update["force"] = false;
            call(HTTPMethod.PATCH, repository ~ "/git/refs/heads/" ~ encodePath(result.branch), token, update);
        }
        return result;
    }

    private struct Head { string commit; string tree; }

    private struct TreeEntry {
        string id;
        string mode;
        ulong size;
        bool isRegular() const { return mode == "100644" || mode == "100755"; }
    }

    private Head headOf(string token, RepositoryReference reference) {
        try {
            auto commit = call(HTTPMethod.GET, pathOf(reference) ~ "/branches/" ~ encodeComponent(reference.branch), token)["commit"];
            return Head(commit["sha"].str, commit["commit"]["tree"]["sha"].str);
        } catch (NotFoundException) {
            throw new NotFoundException("Den Branch " ~ reference.branch ~ " von " ~ reference.fullName
                ~ " gibt es nicht, oder das Token hat keinen Zugriff.");
        }
    }

    private TreeEntry[string] readTree(string token, RepositoryReference reference, string id) {
        auto json = call(HTTPMethod.GET, pathOf(reference) ~ "/git/trees/" ~ id ~ "?recursive=1", token);
        enforce!ValidationException(!json["truncated"].boolean, "Das Repository hat zu viele Dateien.");
        TreeEntry[string] result;
        foreach (item; json["tree"].array)
            if (item["type"].str != "tree")
                result[item["path"].str] = TreeEntry(item["sha"].str, item["mode"].str, "size" in item ? item["size"].get!ulong : 0);
        return result;
    }

    private static struct Archive {
        private ZipArchive content;
        private ArchiveMember[string] members;     /// By their path in the repository

        /// Returns null if there is no such file.
        const(ubyte)[] read(string path) {
            auto member = path in members;
            if (member is null || (*member).expandedSize > maxProjectSize) return null;
            try return content.expand(*member);
            catch (Exception) return null; // Read as a single file instead
        }
    }

    private Archive readArchive(string token, RepositoryReference reference, string commit) {
        auto data = request(HTTPMethod.GET, api ~ pathOf(reference) ~ "/zipball/" ~ commit, token, JSONValue(null), maxArchive);
        Archive result;
        try result.content = new ZipArchive(data);
        catch (Exception) throw new UnavailableException("Das Archiv von GitHub ist beschädigt.");
        foreach (name, member; result.content.directory) {
            // Everything is in a directory with the name of the commit
            const slash = name.indexOf('/');
            if (slash >= 0) result.members[name[slash + 1 .. $]] = member;
        }
        return result;
    }

    private const(ubyte)[] readBlob(string token, RepositoryReference reference, string id) {
        import std.base64 : Base64;
        auto json = call(HTTPMethod.GET, pathOf(reference) ~ "/git/blobs/" ~ id, token);
        return Base64.decode(json["content"].str.replace("\n", ""));
    }

    private static Repository repositoryOf(JSONValue json) {
        Repository result;
        result.name = json["full_name"].str;
        result.branch = json["default_branch"].str;
        if (json["description"].type == JSONType.string) result.description = json["description"].str;
        result.isPrivate = json["private"].boolean;
        result.canWrite = "permissions" in json && json["permissions"]["push"].boolean;
        return result;
    }

    private static string pathOf(RepositoryReference reference) {
        return "/repos/" ~ reference.owner ~ "/" ~ reference.name;
    }

    private static string encodePath(string path) { return path.split("/").map!(part => encodeComponent(part)).join("/"); }

    private JSONValue call(HTTPMethod method, string path, string token, JSONValue body_ = JSONValue(null)) {
        const data = request(method, api ~ path, token, body_, maxAnswer);
        try return parseJSON(cast(string) data);
        catch (JSONException) throw new UnavailableException("GitHub hat unerwartet geantwortet.");
    }

    private ubyte[] request(HTTPMethod method, string address, string token, JSONValue body_, size_t limit) {
        ubyte[] result;
        // Archives are on another server
        foreach (_; 0 .. 4) {
            int status;
            string next;
            string remaining;
            try {
                requestHTTP(address, (scope HTTPClientRequest request) {
                    request.method = method;
                    request.headers["User-Agent"] = "uim-studio";
                    request.headers["Accept"] = "application/vnd.github+json";
                    request.headers["X-GitHub-Api-Version"] = "2022-11-28";
                    // Other servers must not get the token
                    if (token.length && address.startsWith(api ~ "/")) request.headers["Authorization"] = "Bearer " ~ token;
                    if (!body_.isNull) request.writeBody(body_.toString.representation, "application/json");
                }, (scope HTTPClientResponse response) {
                    status = response.statusCode;
                    next = response.headers.get("Location", "");
                    remaining = response.headers.get("X-RateLimit-Remaining", "");
                    result = response.bodyReader.readAll(limit);
                }, settings);
            } catch (Exception error) {
                import vibe.core.log : logWarn;
                logWarn("GitHub: %s", error.msg);
                throw new UnavailableException("GitHub ist nicht erreichbar oder die Antwort ist zu groß.");
            }
            if (method == HTTPMethod.GET && [301, 302, 307, 308].canFind(status) && next.length) {
                enforce!UnavailableException(next.startsWith("https://") || next.startsWith(api ~ "/"),
                    "GitHub verweist auf eine ungültige Adresse.");
                address = next;
                continue;
            }
            check(status, result, remaining == "0", token.length > 0);
            return result;
        }
        throw new UnavailableException("GitHub leitet zu oft um.");
    }

    private static void check(int status, const ubyte[] data, bool isLimited, bool hasToken) {
        if (status >= 200 && status < 300) return;
        string message;
        try message = parseJSON(cast(string) data)["message"].str;
        catch (Exception) message = "Status " ~ status.to!string;
        if (status == 401) throw new ValidationException("GitHub akzeptiert das Token nicht. Es ist falsch oder abgelaufen.");
        if (status == 429 || (status == 403 && isLimited)) throw new UnavailableException(
            "GitHub nimmt vorübergehend keine Anfragen mehr an." ~ (hasToken ? "" : " Mit einem Token im Profil sind mehr möglich."));
        if (status == 403 && message.canFind("not accessible by personal access token")) throw new ForbiddenException(
            "Dem GitHub-Token fehlt ein Recht. Auf GitHub beim Token unter „Repository access“ dieses Repository auswählen "
            ~ "und unter „Permissions“ das Recht „Contents“ auf „Read and write“ stellen. Für Dateien unter .github/workflows "
            ~ "ist zusätzlich „Workflows“ nötig. Gehört das Repository einer Organisation, muss sie als „Resource owner“ "
            ~ "gewählt sein und das Token eventuell genehmigen.");
        if (status == 403) throw new ForbiddenException("GitHub erlaubt das nicht: " ~ message);
        if (status == 404) throw new NotFoundException("Das Repository gibt es nicht, oder "
            ~ (hasToken ? "das Token hat keinen Zugriff darauf." : "es ist privat. Dann fehlt ein Token im Profil."));
        if (status == 409 || status == 422) throw new ConflictException("GitHub lehnt die Änderung ab: " ~ message);
        throw new UnavailableException("GitHub meldet: " ~ message);
    }
}

/// The name that Git gives to the content of a file.
string blobId(const ubyte[] data) {
    import std.digest : LetterCase, toHexString;
    import std.digest.sha : sha1Of;
    return sha1Of(("blob " ~ data.length.to!string ~ "\0").representation ~ data).toHexString!(LetterCase.lower).idup;
}

unittest {
    assert(blobId("hello\n".representation) == "ce013625030ba8dba906f756967f9e9ca394464a");
}
