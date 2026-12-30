module uim.studio.presentation.web.controller;

import std.algorithm : canFind, filter, map, splitter;
import std.array : array, split;
import std.file : readText;
import std.path : buildPath;
import std.string : lineSplitter, replace, strip, toLower;
import uim.studio.application.dtos.project;
import uim.studio.application.services.markdownrenderer;
import uim.studio.application.usecases.manageprojects : ProjectView;
import uim.studio.application.usecases.managetemplates;
import uim.studio.container;
import uim.studio.domain.entities.language;
import uim.studio.domain.entities.report;
import uim.studio.domain.entities.snippet;
import uim.studio.domain.entities.template_;
import uim.studio.domain.enumerations.symbols;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.entities.account;
import uim.studio.domain.entities.sharedproject;
import uim.studio.domain.types.debugging;
import uim.studio.domain.types.identity;
import uim.studio.domain.types.recipe : recipeFile;
import uim.studio.domain.types.toolchain;
import uim.studio.infrastructure.configuration.settings : resourceDirectory;
import uim.studio.presentation.http.errors;
import uim.studio.presentation.http.input;
import uim.studio.presentation.rest.accounts : parseRight, parseRole;
import uim.web.http.status : HttpStatus;
import vibe.core.core : yield;
import vibe.core.log : logError;
import vibe.http.router;
import vibe.http.server;

/// Tool views of the browser interface. The browser owns the project, so it
/// sends the files with every request and gets a fragment for htmx back.
final class WebController {
    enum maxRows = 500;
    private Container container;

    this(Container container) { this.container = container; }

    void register(URLRouter router) {
        router.get("/", &showStudio);
        router.get("/index.html", &showStudio);
        router.post("/ui/profile", guarded(&showProfile));
        router.post("/ui/profile/token", guarded(&saveToken));
        router.post("/ui/profile/token/remove", guarded(&removeToken));
        if (container.accounts) {
            router.post("/ui/profile/password", guarded(&changePassword));
            router.post("/ui/sharing", guarded(&showSharing));
            router.post("/ui/sharing/add", guarded(&addMember));
            router.post("/ui/sharing/remove", guarded(&removeMember));
            router.post("/ui/administration", guarded(&showAdministration));
            router.post("/ui/administration/user", guarded(&saveUser));
            router.post("/ui/administration/user/remove", guarded(&removeUser));
            router.post("/ui/administration/group", guarded(&saveGroup));
            router.post("/ui/administration/group/remove", guarded(&removeGroup));
            router.post("/ui/administration/tenant", guarded(&saveTenant));
        }
        router.post("/ui/languages", guarded(&showLanguages));
        router.post("/ui/languages/edit", guarded(&editLanguage));
        router.post("/ui/languages/save", guarded(&saveLanguage));
        router.post("/ui/languages/remove", guarded(&removeLanguage));
        router.post("/ui/snippets", guarded(&showSnippets));
        router.post("/ui/snippets/edit", guarded(&editSnippet));
        router.post("/ui/snippets/save", guarded(&saveSnippet));
        router.post("/ui/snippets/remove", guarded(&removeSnippet));
        router.post("/ui/templates", guarded(&showTemplates));
        router.post("/ui/templates/edit", guarded(&editTemplate));
        router.post("/ui/templates/save", guarded(&saveTemplate));
        router.post("/ui/templates/remove", guarded(&removeTemplate));
        router.post("/ui/build", guarded(&showBuild));
        router.post("/ui/build/:action", guarded(&build));
        router.post("/ui/performance", guarded(&showPerformance));
        router.post("/ui/performance/benchmark", guarded(&benchmark));
        router.post("/ui/performance/profile/:kind", guarded(&profile));
        router.post("/ui/debug/start", guarded(&startDebugging));
        router.post("/ui/debug/watch", guarded(&watch));
        router.post("/ui/debug/:command", guarded(&controlDebugger));
        router.post("/ui/analysis", guarded(&analyze));
        router.post("/ui/documentation", guarded(&document));
    }

    /// The same page works without a server, see README. This attribute enables the server tools.
    private void showStudio(HTTPServerRequest request, HTTPServerResponse response) {
        response.headers["Cache-Control"] = "no-cache";
        string attributes = "data-server ";
        if (container.folders.isAvailable) attributes ~= "data-folders ";
        const who = container.identity;
        // Ids only have letters, digits and hyphens. The browser keeps the projects of each user apart.
        if (!who.isLocal) attributes ~= "data-user=\"" ~ who.tenant ~ "/" ~ who.user ~ "\" ";
        if (who.role >= Role.admin) attributes ~= "data-admin ";
        response.writeBody(readText(buildPath(resourceDirectory, "index.html")).replace("<html ", "<html " ~ attributes),
            "text/html; charset=utf-8");
    }

    private alias Handler = void delegate(HTTPServerRequest, HTTPServerResponse);

    private static HTTPServerRequestDelegate guarded(Handler handler) {
        return (HTTPServerRequest request, HTTPServerResponse response) @trusted {
            string message;
            try {
                handler(request, response);
                return;
            } catch (StudioException error) {
                message = error.msg;
                response.statusCode = statusOf(error);
            } catch (HTTPStatusException error) {
                throw error;
            } catch (Exception error) {
                logError("%s: %s", request.requestPath, error.msg);
                message = "Interner Fehler. Einzelheiten stehen im Protokoll des Servers.";
                response.statusCode = HttpStatus.InternalServerError;
            }
            response.render!("fragments/message.dt", message);
        };
    }

    private static Project projectOf(HTTPServerRequest request) {
        return Project.parse(request.form.get("project", ""), request.form.get("files", ""));
    }

    private static string[] lines(string text) {
        return text.lineSplitter.filter!(line => line.length > 0).array;
    }

    // Profile

    private void renderProfile(string notice, HTTPServerResponse response) {
        const who = container.identity;
        const login = container.repositories.login;
        const canStore = container.repositories.canStoreToken;
        response.render!("fragments/account.dt", who, login, canStore, notice);
    }

    private void showProfile(HTTPServerRequest request, HTTPServerResponse response) { renderProfile("", response); }

    private void saveToken(HTTPServerRequest request, HTTPServerResponse response) {
        container.repositories.setToken(request.form.get("token", ""));
        renderProfile("Token gespeichert.", response);
    }

    private void removeToken(HTTPServerRequest request, HTTPServerResponse response) {
        container.repositories.removeToken();
        renderProfile("Token entfernt.", response);
    }

    private void changePassword(HTTPServerRequest request, HTTPServerResponse response) {
        const password = request.form.get("password", "");
        if (password != request.form.get("repeated", ""))
            throw new ValidationException("Die neuen Passwörter sind verschieden.");
        container.accounts.changePassword(container.identity, request.form.get("current", ""), password);
        response.headers["HX-Redirect"] = "/login";
        response.writeVoidBody();
    }

    // Shared projects

    private void renderSharing(const ProjectView view, HTTPServerResponse response) {
        const users = container.accounts.colleagues(container.identity);
        const groups = container.accounts.groups(container.identity, null);
        response.render!("fragments/sharing.dt", view, users, groups);
    }

    private void showSharing(HTTPServerRequest request, HTTPServerResponse response) {
        const id = request.form.get("shared", "");
        renderSharing(id.length ? container.projects.state(container.identity, id) : ProjectView.init, response);
    }

    /// Add a member or change its right. The member has the form `user:id` or `group:id`.
    private void addMember(HTTPServerRequest request, HTTPServerResponse response) {
        const member = request.form.get("member", "").split(":");
        if (member.length != 2) throw new ValidationException("Bitte einen Benutzer oder eine Gruppe wählen.");
        changeMembers(request, response, ProjectMember(member[0] == "group", member[1], parseRight(request.form.get("right", ""))));
    }

    private void removeMember(HTTPServerRequest request, HTTPServerResponse response) {
        const member = request.form.get("member", "").split(":");
        if (member.length != 2) throw new ValidationException("Das Mitglied ist ungültig.");
        changeMembers(request, response, ProjectMember(member[0] == "group", member[1], ProjectRight.none));
    }

    private void changeMembers(HTTPServerRequest request, HTTPServerResponse response, ProjectMember changed) {
        const id = request.form.get("shared", "");
        auto members = container.projects.state(container.identity, id).project.members
            .filter!(item => item.id != changed.id || item.isGroup != changed.isGroup).array;
        if (changed.right != ProjectRight.none) members ~= changed;
        renderSharing(container.projects.setMembers(container.identity, id, members), response);
    }

    // Administration

    private void renderAdministration(HTTPServerRequest request, HTTPServerResponse response, string notice) {
        const who = container.identity;
        const tenants = container.accounts.tenants(who);
        const wanted = request.form.get("tenant", "");
        const tenant = wanted.length ? wanted : who.tenant;
        const users = container.accounts.users(who, tenant);
        const groups = container.accounts.groups(who, tenant);
        response.render!("fragments/administration.dt", who, tenants, tenant, users, groups, notice);
    }

    private void showAdministration(HTTPServerRequest request, HTTPServerResponse response) {
        renderAdministration(request, response, "");
    }

    private void saveUser(HTTPServerRequest request, HTTPServerResponse response) {
        auto user = User(request.form.get("id", "").strip, request.form.get("name", "").strip, null,
            parseRole(request.form.get("role", "")), request.form.get("isDisabled", "") == "true");
        const tenant = request.form.get("tenant", "");
        const password = request.form.get("password", "");
        if (request.form.get("isNew", "") == "true") container.accounts.createUser(container.identity, tenant, user, password);
        else container.accounts.updateUser(container.identity, tenant, user, password);
        renderAdministration(request, response, user.name ~ " gespeichert.");
    }

    private void removeUser(HTTPServerRequest request, HTTPServerResponse response) {
        container.accounts.removeUser(container.identity, request.form.get("tenant", ""), request.form.get("id", ""));
        renderAdministration(request, response, "Benutzer gelöscht.");
    }

    private void saveGroup(HTTPServerRequest request, HTTPServerResponse response) {
        auto group = Group(request.form.get("id", "").strip, request.form.get("name", "").strip, request.form.getAll("members").dup);
        container.accounts.saveGroup(container.identity, request.form.get("tenant", ""), group,
            request.form.get("isNew", "") == "true");
        renderAdministration(request, response, group.name ~ " gespeichert.");
    }

    private void removeGroup(HTTPServerRequest request, HTTPServerResponse response) {
        container.accounts.removeGroup(container.identity, request.form.get("tenant", ""), request.form.get("id", ""));
        renderAdministration(request, response, "Gruppe gelöscht.");
    }

    private void saveTenant(HTTPServerRequest request, HTTPServerResponse response) {
        const tenant = Tenant(request.form.get("id", "").strip, request.form.get("name", "").strip,
            request.form.get("isDisabled", "") == "true");
        if (request.form.get("isNew", "") == "true")
            container.accounts.createTenant(container.identity, tenant, request.form.get("admin", "").strip,
                request.form.get("password", ""));
        else container.accounts.updateTenant(container.identity, tenant);
        renderAdministration(request, response, tenant.name ~ " gespeichert.");
    }

    // Languages

    private void showLanguages(HTTPServerRequest request, HTTPServerResponse response) {
        renderLanguages(projectOf(request), Language.init, "", response);
    }

    private void renderLanguages(Project project, Language edited, string notice, HTTPServerResponse response) {
        auto languages = container.languages.forProject(project);
        string[] missing;
        foreach (id; project.languages)
            if (!languages.canFind!(item => item.language.id == id)) missing ~= id;
        response.render!("fragments/languages.dt", languages, missing, edited, notice, editorModes);
    }

    private void editLanguage(HTTPServerRequest request, HTTPServerResponse response) {
        renderLanguages(projectOf(request), container.languages.get(request.form.get("id", "")), "", response);
    }

    private void saveLanguage(HTTPServerRequest request, HTTPServerResponse response) {
        auto project = projectOf(request);
        const isNew = request.form.get("isNew", "") == "true";
        auto language = Language(request.form.get("id", "").strip, request.form.get("name", "").strip,
            request.form.get("extensions", "").toLower.replace(",", " ").split
                .map!(item => item[0] == '.' ? item[1 .. $] : item).array,
            request.form.get("editorMode", ""), request.form.get("fileTemplate", "").replace("\r\n", "\n"));
        if (isNew) container.languages.create(language);
        else container.languages.update(language);
        response.headers["HX-Trigger"] = "languagesChanged";
        renderLanguages(project, Language.init, language.name ~ " gespeichert.", response);
    }

    private void removeLanguage(HTTPServerRequest request, HTTPServerResponse response) {
        auto project = projectOf(request);
        container.languages.remove(request.form.get("id", ""));
        response.headers["HX-Trigger"] = "languagesChanged";
        renderLanguages(project, Language.init, "Sprache gelöscht.", response);
    }

    // Snippets

    private void renderSnippets(Snippet edited, string notice, HTTPServerResponse response) {
        auto snippets = container.snippets.list;
        auto languages = container.languages.list;
        response.render!("fragments/snippets.dt", snippets, languages, edited, notice);
    }

    private void showSnippets(HTTPServerRequest request, HTTPServerResponse response) {
        renderSnippets(Snippet.init, "", response);
    }

    private void editSnippet(HTTPServerRequest request, HTTPServerResponse response) {
        renderSnippets(container.snippets.get(request.form.get("id", "")), "", response);
    }

    private void saveSnippet(HTTPServerRequest request, HTTPServerResponse response) {
        auto snippet = Snippet(request.form.get("id", "").strip, request.form.get("name", "").strip,
            request.form.get("language", ""), request.form.get("prefix", "").strip,
            request.form.get("text", "").replace("\r\n", "\n"));
        if (request.form.get("isNew", "") == "true") container.snippets.create(snippet);
        else container.snippets.update(snippet);
        response.headers["HX-Trigger"] = "snippetsChanged";
        renderSnippets(Snippet.init, snippet.name ~ " gespeichert.", response);
    }

    private void removeSnippet(HTTPServerRequest request, HTTPServerResponse response) {
        container.snippets.remove(request.form.get("id", ""));
        response.headers["HX-Trigger"] = "snippetsChanged";
        renderSnippets(Snippet.init, "Snippet gelöscht.", response);
    }

    // Templates

    private void renderTemplates(Template edited, string notice, HTTPServerResponse response) {
        auto templates = container.templates.list;
        response.render!("fragments/templates.dt", templates, edited, notice);
    }

    private void showTemplates(HTTPServerRequest request, HTTPServerResponse response) {
        renderTemplates(Template.init, "", response);
    }

    private void editTemplate(HTTPServerRequest request, HTTPServerResponse response) {
        renderTemplates(container.templates.get(request.form.get("id", "")), "", response);
    }

    /// New templates get the files of the current project, existing ones only on request.
    private void saveTemplate(HTTPServerRequest request, HTTPServerResponse response) {
        const isNew = request.form.get("isNew", "") == "true";
        auto item = Template(request.form.get("id", "").strip, request.form.get("name", "").strip,
            request.form.get("description", "").strip.replace("\r\n", "\n"));
        item.files = isNew || request.form.get("replaceFiles", "") == "true"
            ? ManageTemplates.filesOf(projectOf(request)) : container.templates.get(item.id).files;
        if (isNew) container.templates.create(item);
        else container.templates.update(item);
        renderTemplates(Template.init, item.name ~ " gespeichert.", response);
    }

    private void removeTemplate(HTTPServerRequest request, HTTPServerResponse response) {
        container.templates.remove(request.form.get("id", ""));
        renderTemplates(Template.init, "Vorlage gelöscht.", response);
    }

    // Toolchain

    private void showBuild(HTTPServerRequest request, HTTPServerResponse response) {
        auto project = projectOf(request);
        auto compilers = container.builder.forProject(project);
        const recipe = recipeFile(project.files);
        const canDebug = container.builder.canDebug;
        const protection = container.sandbox.protection;
        string selected = request.form.get("compiler", "");
        if (!compilers.canFind!(item => item.isAvailable && item.compiler.id == selected)) {
            selected = null;
            foreach (item; compilers)
                if (item.isAvailable && !selected.length) selected = item.compiler.id;
        }
        response.render!("fragments/build.dt", compilers, selected, canDebug, recipe, protection);
    }

    private static ProgramInput inputOf(HTTPServerRequest request) {
        return ProgramInput(lines(request.form.get("arguments", "")), request.form.get("input", ""),
            request.form.get("access", "") == "true");
    }

    private void build(HTTPServerRequest request, HTTPServerResponse response) {
        const result = container.builder.execute(projectOf(request), request.form.get("compiler", ""),
            parseAction(request.params["action"]), parseMode(request.form.get("mode", "")), inputOf(request));
        response.render!("fragments/result.dt", result);
    }

    private void showPerformance(HTTPServerRequest request, HTTPServerResponse response) {
        auto compilers = container.builder.forProject(projectOf(request)).filter!(item => item.isAvailable).array;
        const runs = container.measurer.defaultRuns;
        const maxRuns = container.measurer.maxRuns;
        const protection = container.sandbox.protection;
        response.render!("fragments/performance.dt", compilers, runs, maxRuns, protection);
    }

    private void benchmark(HTTPServerRequest request, HTTPServerResponse response) {
        import std.conv : ConvException, to;

        uint runs;
        try runs = request.form.get("runs", "").to!uint;
        catch (ConvException) throw new ValidationException("Die Anzahl der Läufe ist ungültig.");
        const results = container.measurer.benchmark(projectOf(request), request.form.getAll("compilers"),
            parseMode(request.form.get("mode", "")), inputOf(request), runs);
        double fastest = double.infinity;
        foreach (ref item; results)
            if (item.isSuccess && item.timing.median < fastest) fastest = item.timing.median;
        const previous = mediansOf(request.form.get("previous", ""));
        response.render!("fragments/benchmark.dt", results, fastest, previous);
    }

    /// Results of the last benchmark by compiler. The browser keeps them.
    private static double[string] mediansOf(string text) {
        import std.json : JSONException, parseJSON;

        double[string] result;
        if (!text.length) return result;
        try foreach (compiler, median; parseJSON(text, 2).object) result[compiler] = median.get!double;
        catch (JSONException) throw new ValidationException("Der Vergleichswert ist ungültig.");
        return result;
    }

    private void profile(HTTPServerRequest request, HTTPServerResponse response) {
        const profile = container.measurer.profile(projectOf(request), request.form.get("compiler", ""),
            parseProfileKind(request.params["kind"]), inputOf(request), () @trusted { yield(); });
        response.render!("fragments/profile.dt", profile);
    }

    private void startDebugging(HTTPServerRequest request, HTTPServerResponse response) {
        BuildResult result;
        const state = container.builder.startDebugging(projectOf(request), request.form.get("compiler", ""),
            inputOf(request), parseBreakpoints(lines(request.form.get("breakpoints", ""))),
            lines(request.form.get("watches", "")), result);
        if (state.session.length) response.render!("fragments/debug.dt", state);
        else response.render!("fragments/result.dt", result);
    }

    private void controlDebugger(HTTPServerRequest request, HTTPServerResponse response) {
        const state = container.builder.control(request.form.get("session", ""),
            parseCommand(request.params["command"]));
        response.render!("fragments/debug.dt", state);
    }

    private void watch(HTTPServerRequest request, HTTPServerResponse response) {
        const state = container.builder.watch(request.form.get("session", ""), lines(request.form.get("watches", "")));
        response.render!("fragments/debug.dt", state);
    }

    // Analysis

    private Report reportOf(HTTPServerRequest request) {
        return container.analyzer.analyze(projectOf(request), () @trusted { yield(); });
    }

    private void analyze(HTTPServerRequest request, HTTPServerResponse response) {
        const report = reportOf(request);
        const text = request.form.get("text", "").strip;
        const usage = request.form.get("usage", "");
        const showsLocals = request.form.get("locals", "") == "true";
        const words = text.toLower.split;
        const(Identifier)[] found;
        size_t total;
        size_t unused;
        foreach (ref item; report.identifiers) {
            unused += item.usage == UsageStatus.unused;
            if (item.kind == SymbolKind.module_ || (item.isLocal && !showsLocals) || !matches(item, words)) continue;
            if (usage == "unused" && item.usage != UsageStatus.unused) continue;
            if (usage == "used" && !item.references && !item.testReferences) continue;
            total++;
            if (found.length < maxRows) found ~= item;
        }
        response.render!("fragments/analysis.dt", report, found, total, unused, text, usage, showsLocals);
    }

    private static bool matches(ref const Identifier item, const string[] words) {
        const name = (item.moduleName ~ "." ~ item.qualifiedName).toLower;
        foreach (word; words) if (!name.canFind(word)) return false;
        return true;
    }

    private void document(HTTPServerRequest request, HTTPServerResponse response) {
        const report = reportOf(request);
        const markdown = renderMarkdown(request.form.get("project", ""), report);
        const coverage = report.coverage;
        response.render!("fragments/documentation.dt", report, markdown, coverage);
    }
}
