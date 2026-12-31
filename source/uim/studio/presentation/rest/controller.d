module uim.studio.presentation.rest.controller;

import std.algorithm : map;
import std.array : array;
import std.json;
import uim.studio.application.dtos.project;
import uim.studio.application.services.markdownrenderer;
import uim.studio.application.usecases.managesnapshots;
import uim.studio.container;
import uim.studio.domain.entities.language;
import uim.studio.domain.entities.snippet;
import uim.studio.domain.entities.template_;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.folder;
import uim.studio.domain.types.repository;
import uim.studio.domain.types.recipe : fileName;
import uim.studio.domain.types.toolchain;
import uim.studio.domain.types.workspace : maxBytes;
import uim.studio.presentation.http.errors;
import uim.studio.presentation.http.input;
import uim.studio.presentation.rest.accounts;
import uim.studio.presentation.rest.mapper : toSummary;
import uim.web.http.status : HttpStatus;
import vibe.core.core : yield;
import vibe.core.log : logError;
import vibe.http.router;
import vibe.http.server;
import vibe.stream.operations : readAllUTF8;

/// JSON interface under /api/v1. Requests and answers are described in the README.
final class RestController {
    private enum prefix = "/api/v1";
    private Container container;

    this(Container container) { this.container = container; }

    void register(URLRouter router) {
        router.get(prefix ~ "/snapshots/", guarded(&listSnapshots));
        router.get(prefix ~ "/snapshots/:name", guarded(&loadSnapshot));
        router.post(prefix ~ "/snapshots/:name", guarded(&saveSnapshot));
        router.post(prefix ~ "/folders/read", guarded(&readFolder));
        router.post(prefix ~ "/folders/write", guarded(&writeFolder));
        router.post(prefix ~ "/folders/directories", guarded(&createDirectory));
        router.get(prefix ~ "/profile", guarded(&showProfile));
        router.put(prefix ~ "/profile/github", guarded(&setToken));
        router.delete_(prefix ~ "/profile/github", guarded(&removeToken));
        router.get(prefix ~ "/github/repositories", guarded(&listRepositories));
        router.post(prefix ~ "/github/branches", guarded(&listBranches));
        router.post(prefix ~ "/github/read", guarded(&readRepository));
        router.post(prefix ~ "/github/commit", guarded(&commit));
        if (container.accounts) {
            router.put(prefix ~ "/profile/password", guarded(&changePassword));
            router.get(prefix ~ "/tenants", guarded(&listTenants));
            router.post(prefix ~ "/tenants", guarded(&createTenant));
            router.put(prefix ~ "/tenants/:id", guarded(&updateTenant));
            router.get(prefix ~ "/users", guarded(&listUsers));
            router.post(prefix ~ "/users", guarded(&createUser));
            router.put(prefix ~ "/users/:id", guarded(&updateUser));
            router.delete_(prefix ~ "/users/:id", guarded(&removeUser));
            router.get(prefix ~ "/groups", guarded(&listGroups));
            router.post(prefix ~ "/groups", guarded(&createGroup));
            router.put(prefix ~ "/groups/:id", guarded(&updateGroup));
            router.delete_(prefix ~ "/groups/:id", guarded(&removeGroup));
            router.get(prefix ~ "/projects", guarded(&listProjects));
            router.post(prefix ~ "/projects", guarded(&createProject));
            router.get(prefix ~ "/projects/:id", guarded(&readProject));
            router.get(prefix ~ "/projects/:id/state", guarded(&showProjectState));
            router.post(prefix ~ "/projects/:id/write", guarded(&writeProject));
            router.put(prefix ~ "/projects/:id/members", guarded(&setMembers));
            router.delete_(prefix ~ "/projects/:id", guarded(&removeProject));
        }
        router.get(prefix ~ "/languages", guarded(&listLanguages));
        router.post(prefix ~ "/languages", guarded(&createLanguage));
        router.put(prefix ~ "/languages/:id", guarded(&updateLanguage));
        router.delete_(prefix ~ "/languages/:id", guarded(&removeLanguage));
        router.get(prefix ~ "/snippets", guarded(&listSnippets));
        router.post(prefix ~ "/snippets", guarded(&createSnippet));
        router.put(prefix ~ "/snippets/:id", guarded(&updateSnippet));
        router.delete_(prefix ~ "/snippets/:id", guarded(&removeSnippet));
        router.get(prefix ~ "/templates", guarded(&listTemplates));
        router.post(prefix ~ "/templates", guarded(&createTemplate));
        router.get(prefix ~ "/templates/:id", guarded(&showTemplate));
        router.put(prefix ~ "/templates/:id", guarded(&updateTemplate));
        router.delete_(prefix ~ "/templates/:id", guarded(&removeTemplate));
        router.post(prefix ~ "/templates/:id/projects", guarded(&instantiateTemplate));
        router.post(prefix ~ "/recipes", guarded(&convertRecipe));
        router.get(prefix ~ "/compilers", guarded(&listCompilers));
        router.get(prefix ~ "/sandbox", guarded(&showSandbox));
        router.post(prefix ~ "/builds", guarded(&build));
        router.post(prefix ~ "/benchmarks", guarded(&benchmark));
        router.post(prefix ~ "/profiles", guarded(&profile));
        router.post(prefix ~ "/debug", guarded(&startDebugging));
        router.post(prefix ~ "/debug/:session/:command", guarded(&controlDebugger));
        router.put(prefix ~ "/debug/:session/watches", guarded(&watch));
        router.post(prefix ~ "/analysis", guarded(&analyze));
        router.post(prefix ~ "/documentation", guarded(&document));
        router.any(prefix ~ "/*", guarded((request, response) {
            throw new NotFoundException("Unknown resource");
        }));
    }

    private alias Handler = void delegate(HTTPServerRequest, HTTPServerResponse);

    /// Turn failures into answers without internal details.
    private static HTTPServerRequestDelegate guarded(Handler handler) {
        return (HTTPServerRequest request, HTTPServerResponse response) @trusted {
            try {
                handler(request, response);
            } catch (StudioException error) {
                send(response, JSONValue(["error": error.msg]), statusOf(error));
            } catch (JSONException error) {
                send(response, JSONValue(["error": "Invalid JSON"]), HttpStatus.BadRequest);
            } catch (HTTPStatusException error) {
                throw error;
            } catch (Exception error) {
                logError("%s %s: %s", request.method, request.requestPath, error.msg);
                send(response, JSONValue(["error": "Internal error"]), HttpStatus.InternalServerError);
            }
        };
    }

    private static void send(HTTPServerResponse response, JSONValue value, int status = HttpStatus.Ok) {
        response.writeBody(value.toString(JSONOptions.doNotEscapeSlashes), status, "application/json");
    }

    private static string readText(HTTPServerRequest request, size_t limit) {
        if (request.headers.get("Content-Type", "") != "application/json")
            throw new HTTPStatusException(HttpStatus.UnsupportedMediaType, "JSON required");
        return request.bodyReader.readAllUTF8(false, limit);
    }

    /// Object with `name`, `files` and further fields.
    private static JSONValue readObject(HTTPServerRequest request) {
        auto result = parseJSON(readText(request, 3 * maxBytes), 8);
        if (result.type != JSONType.object) throw new ValidationException("Ein JSON-Objekt wird erwartet.");
        return result;
    }

    private static string text(JSONValue json, string key) {
        return key in json ? json[key].str : "";
    }

    private static string[] texts(JSONValue json, string key) {
        return key in json ? json[key].array.map!(item => item.str).array : null;
    }

    private static ProgramInput inputOf(JSONValue json) {
        return ProgramInput(texts(json, "arguments"), text(json, "input"),
            "access" in json ? json["access"].boolean : false);
    }

    private static Project projectOf(JSONValue json) {
        return Project.parse(text(json, "name"), "files" in json ? json["files"].toString : "");
    }

    // Snapshots

    private void listSnapshots(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, JSONValue(container.workspaces.list()));
    }

    private void loadSnapshot(HTTPServerRequest request, HTTPServerResponse response) {
        const data = container.workspaces.load(request.params["name"]);
        if (data is null) throw new NotFoundException("Not found");
        response.writeBody(data, "application/json");
    }

    private void saveSnapshot(HTTPServerRequest request, HTTPServerResponse response) {
        final switch (container.workspaces.save(request.params["name"], readText(request, maxBytes))) {
            case SaveResult.created: response.writeBody("Created", HttpStatus.Created, "text/plain"); break;
            case SaveResult.conflict: response.writeBody("Conflict", HttpStatus.Conflict, "text/plain"); break;
            case SaveResult.invalid: response.writeBody("Invalid", HttpStatus.BadRequest, "text/plain"); break;
        }
    }

    // Folders

    private void readFolder(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, toJson(container.folders.read(text(readObject(request), "path"))));
    }

    private void writeFolder(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        send(response, JSONValue(["versions": container.folders.write(text(json, "path"), changesOf(json), isForced(json))]));
    }

    private void createDirectory(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        container.folders.createDirectory(text(json, "path"), text(json, "directory"));
        send(response, JSONValue(["directory": text(json, "directory")]), HttpStatus.Created);
    }

    /// A change without content removes the file.
    private static FileChange[] changesOf(JSONValue json) {
        return json["changes"].array.map!(item => FileChange(text(item, "file"), "content" !in item,
            text(item, "content"), text(item, "version"))).array;
    }

    private static bool isForced(JSONValue json) { return "force" in json ? json["force"].boolean : false; }

    // Profile

    private void showProfile(HTTPServerRequest request, HTTPServerResponse response) {
        import std.conv : to;
        const who = container.identity;
        const login = container.repositories.login;
        JSONValue result = ["tenant": who.tenant, "user": who.user, "name": who.name, "role": who.role.to!string];
        result["github"] = login.length ? JSONValue(login) : JSONValue(null);
        send(response, result);
    }

    private void setToken(HTTPServerRequest request, HTTPServerResponse response) {
        container.repositories.setToken(text(readObject(request), "token"));
        showProfile(request, response);
    }

    private void removeToken(HTTPServerRequest request, HTTPServerResponse response) {
        container.repositories.removeToken();
        response.writeVoidBody();
    }

    private void changePassword(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        container.accounts.changePassword(container.identity, text(json, "current"), text(json, "password"));
        response.writeVoidBody();
    }

    // Repositories

    private void listRepositories(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, JSONValue(container.repositories.list.map!(item => toJson(item)).array));
    }

    private void listBranches(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, JSONValue(container.repositories.branches(text(readObject(request), "repository"))));
    }

    private void readRepository(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        send(response, toJson(container.repositories.read(text(json, "repository"), text(json, "branch"), text(json, "known"))));
    }

    private void commit(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        const result = container.repositories.commit(CommitRequest(
            RepositoryReference.parse(text(json, "repository"), text(json, "branch")), text(json, "target"),
            text(json, "message"), changesOf(json), isForced(json)));
        JSONValue answer = ["commit": result.commit, "branch": result.branch];
        answer["versions"] = JSONValue(result.versions);
        send(response, answer);
    }

    // Accounts

    private void listTenants(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, JSONValue(container.accounts.tenants(container.identity).map!(item => toJson(item)).array));
    }

    private void createTenant(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        const tenant = tenantOf(json, text(json, "id"));
        container.accounts.createTenant(container.identity, tenant, text(json, "admin"), text(json, "password"));
        send(response, toJson(tenant), HttpStatus.Created);
    }

    private void updateTenant(HTTPServerRequest request, HTTPServerResponse response) {
        const tenant = tenantOf(readObject(request), request.params["id"]);
        container.accounts.updateTenant(container.identity, tenant);
        send(response, toJson(tenant));
    }

    /// The operator can add `?tenant=` to reach another tenant.
    private static string tenantIn(HTTPServerRequest request) { return request.query.get("tenant", ""); }

    private void listUsers(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, JSONValue(container.accounts.users(container.identity, tenantIn(request))
            .map!(item => toJson(item)).array));
    }

    private void createUser(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        auto user = userOf(json, text(json, "id"));
        container.accounts.createUser(container.identity, tenantIn(request), user, text(json, "password"));
        send(response, toJson(user), HttpStatus.Created);
    }

    private void updateUser(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        auto user = userOf(json, request.params["id"]);
        container.accounts.updateUser(container.identity, tenantIn(request), user, text(json, "password"));
        send(response, toJson(user));
    }

    private void removeUser(HTTPServerRequest request, HTTPServerResponse response) {
        container.accounts.removeUser(container.identity, tenantIn(request), request.params["id"]);
        response.writeVoidBody();
    }

    private void listGroups(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, JSONValue(container.accounts.groups(container.identity, tenantIn(request))
            .map!(item => toJson(item)).array));
    }

    private void saveGroup(HTTPServerRequest request, HTTPServerResponse response, bool isNew) {
        auto json = readObject(request);
        auto group = groupOf(json, isNew ? text(json, "id") : request.params["id"]);
        container.accounts.saveGroup(container.identity, tenantIn(request), group, isNew);
        send(response, toJson(group), isNew ? HttpStatus.Created : HttpStatus.Ok);
    }

    private void createGroup(HTTPServerRequest request, HTTPServerResponse response) { saveGroup(request, response, true); }

    private void updateGroup(HTTPServerRequest request, HTTPServerResponse response) { saveGroup(request, response, false); }

    private void removeGroup(HTTPServerRequest request, HTTPServerResponse response) {
        container.accounts.removeGroup(container.identity, tenantIn(request), request.params["id"]);
        response.writeVoidBody();
    }

    // Shared projects

    private void listProjects(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, JSONValue(container.projects.list(container.identity).map!(item => toJson(item)).array));
    }

    private void createProject(HTTPServerRequest request, HTTPServerResponse response) {
        auto project = projectOf(readObject(request));
        send(response, toJson(container.projects.create(container.identity, project.name, project.files)), HttpStatus.Created);
    }

    private void readProject(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, toJson(container.projects.read(container.identity, request.params["id"])));
    }

    private void showProjectState(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, toJson(container.projects.state(container.identity, request.params["id"])));
    }

    private void writeProject(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        send(response, JSONValue(["versions": container.projects.write(container.identity, request.params["id"],
            changesOf(json), isForced(json))]));
    }

    private void setMembers(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, toJson(container.projects.setMembers(container.identity, request.params["id"],
            membersOf(readObject(request)))));
    }

    private void removeProject(HTTPServerRequest request, HTTPServerResponse response) {
        container.projects.remove(container.identity, request.params["id"]);
        response.writeVoidBody();
    }

    // Languages

    private void listLanguages(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, JSONValue(container.languages.list.map!(item => toJson(item)).array));
    }

    private static Language languageOf(JSONValue json, string id) {
        return Language(id, text(json, "name"), texts(json, "extensions"), text(json, "editorMode"),
            text(json, "fileTemplate"));
    }

    private void createLanguage(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        container.languages.create(languageOf(json, text(json, "id")));
        send(response, toJson(container.languages.get(text(json, "id"))), HttpStatus.Created);
    }

    private void updateLanguage(HTTPServerRequest request, HTTPServerResponse response) {
        const id = request.params["id"];
        container.languages.update(languageOf(readObject(request), id));
        send(response, toJson(container.languages.get(id)));
    }

    private void removeLanguage(HTTPServerRequest request, HTTPServerResponse response) {
        container.languages.remove(request.params["id"]);
        response.writeVoidBody();
    }

    // Snippets

    private void listSnippets(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, JSONValue(container.snippets.list.map!(item => toJson(item)).array));
    }

    private static Snippet snippetOf(JSONValue json, string id) {
        return Snippet(id, text(json, "name"), text(json, "language"), text(json, "prefix"), text(json, "text"));
    }

    private void createSnippet(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        container.snippets.create(snippetOf(json, text(json, "id")));
        send(response, toJson(container.snippets.get(text(json, "id"))), HttpStatus.Created);
    }

    private void updateSnippet(HTTPServerRequest request, HTTPServerResponse response) {
        const id = request.params["id"];
        container.snippets.update(snippetOf(readObject(request), id));
        send(response, toJson(container.snippets.get(id)));
    }

    private void removeSnippet(HTTPServerRequest request, HTTPServerResponse response) {
        container.snippets.remove(request.params["id"]);
        response.writeVoidBody();
    }

    // Templates

    private void listTemplates(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, JSONValue(container.templates.list.map!(item => toSummary(item)).array));
    }

    private void showTemplate(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, toJson(container.templates.get(request.params["id"])));
    }

    private static Template templateOf(JSONValue json, string id) {
        string[string] files;
        if ("files" in json) foreach (path, content; json["files"].object) files[path] = content.str;
        return Template(id, text(json, "name"), text(json, "description"), files);
    }

    private void createTemplate(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        container.templates.create(templateOf(json, text(json, "id")));
        send(response, toJson(container.templates.get(text(json, "id"))), HttpStatus.Created);
    }

    private void updateTemplate(HTTPServerRequest request, HTTPServerResponse response) {
        const id = request.params["id"];
        container.templates.update(templateOf(readObject(request), id));
        send(response, toJson(container.templates.get(id)));
    }

    private void removeTemplate(HTTPServerRequest request, HTTPServerResponse response) {
        container.templates.remove(request.params["id"]);
        response.writeVoidBody();
    }

    private void instantiateTemplate(HTTPServerRequest request, HTTPServerResponse response) {
        const name = text(readObject(request), "name");
        JSONValue result;
        result["name"] = name;
        result["files"] = JSONValue(container.templates.instantiate(request.params["id"], name));
        send(response, result);
    }

    // Toolchain

    private void convertRecipe(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        const format = parseRecipeFormat(text(json, "format"));
        const content = container.builder.convertRecipe(projectOf(json), format);
        send(response, JSONValue(["file": format.fileName, "content": content]));
    }

    private void listCompilers(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, JSONValue(container.builder.list.map!(item => toJson(item)).array));
    }

    private void showSandbox(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, toJson(container.sandbox.protection));
    }

    private void build(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        send(response, toJson(container.builder.execute(projectOf(json), text(json, "compiler"),
            parseAction(text(json, "action")), parseMode(text(json, "mode")),
            inputOf(json))));
    }

    private void benchmark(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        const wanted = "runs" in json ? json["runs"].get!long : container.measurer.defaultRuns;
        // Numbers that do not fit are as invalid as too small ones
        const runs = wanted < 0 || wanted > uint.max ? 0 : cast(uint) wanted;
        send(response, JSONValue(container.measurer.benchmark(projectOf(json), texts(json, "compilers"),
            ("mode" in json) ? parseMode(text(json, "mode")) : BuildMode.release,
            inputOf(json), runs).map!(item => toJson(item)).array));
    }

    private void profile(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        send(response, toJson(container.measurer.profile(projectOf(json), text(json, "compiler"),
            parseProfileKind(text(json, "kind")), inputOf(json),
            { yieldSafely(); })));
    }

    private void startDebugging(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        BuildResult build;
        auto state = container.builder.startDebugging(projectOf(json), text(json, "compiler"),
            inputOf(json),
            parseBreakpoints(texts(json, "breakpoints")), texts(json, "watches"), build);
        if (state.session.length) send(response, toJson(state), HttpStatus.Created);
        else send(response, toJson(build), HttpStatus.UnprocessableContent);
    }

    private void controlDebugger(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, toJson(container.builder.control(request.params["session"],
            parseCommand(request.params["command"]))));
    }

    private void watch(HTTPServerRequest request, HTTPServerResponse response) {
        auto json = readObject(request);
        send(response, toJson(container.builder.watch(request.params["session"], texts(json, "watches"))));
    }

    // Analysis

    private void analyze(HTTPServerRequest request, HTTPServerResponse response) {
        send(response, toJson(container.analyzer.analyze(projectOf(readObject(request)), { yieldSafely(); })));
    }

    private void document(HTTPServerRequest request, HTTPServerResponse response) {
        auto project = projectOf(readObject(request));
        response.writeBody(renderMarkdown(project.name, container.analyzer.analyze(project, { yieldSafely(); })),
            "text/markdown; charset=utf-8");
    }

    private static void yieldSafely() @trusted { yield(); }
}
