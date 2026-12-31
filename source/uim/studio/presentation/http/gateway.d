module uim.studio.presentation.http.gateway;

import std.conv : to;
import uim.studio.container;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.identity;
import uim.studio.presentation.rest.controller;
import uim.studio.presentation.web.controller;
import uim.web.http.status : HttpStatus;
import vibe.http.common : Cookie, HTTPMethod;
import vibe.http.router;
import vibe.http.server;

/// Finds out who sends a request and passes it to the use cases of this user.
/// Every user has own objects, so nobody can reach those of another tenant by accident.
final class Gateway {
    private struct Entry { Container container; URLRouter router; }
    private Platform platform;
    private Entry[string] entries;
    private string cookieName;

    this(Platform platform) {
        this.platform = platform;
        // Cookies are shared between all ports of a computer
        cookieName = "uim-studio-session-" ~ platform.settings.port.to!string;
        if (platform.settings.publicServer) cookieName = "__Host-" ~ cookieName;
        if (platform.accounts) platform.accounts.onRevoked = (tenant, user) {
            platform.sessions.closeAll(tenant, user);
            const key = tenant ~ "/" ~ user;
            if (auto entry = key in entries) {
                entry.container.builder.close();
                entries.remove(key);
            }
        };
    }

    void register(URLRouter router) {
        if (platform.accounts) {
            router.get("/login", &showLogin);
            router.post("/login", &login);
            router.post("/api/v1/session/logout", &logout);
        }
        router.get("/", &handle);
        router.get("/index.html", &handle);
        router.any("/api/*", &handle);
        router.any("/ui/*", &handle);
    }

    void close() { foreach (entry; entries) entry.container.builder.close(); }

    private void handle(HTTPServerRequest request, HTTPServerResponse response) {
        Identity identity;
        if (platform.accounts && !findIdentity(request, identity)) {
            const path = request.requestPath.toString;
            if (path == "/" || path == "/index.html") response.redirect("/login");
            else response.writeBody(`{"error":"Bitte anmelden."}`, HttpStatus.Unauthorized, "application/json");
            return;
        }
        const key = identity.tenant ~ "/" ~ identity.user;
        auto entry = key in entries;
        if (entry is null) {
            Entry created;
            created.container = platform.containerOf(identity);
            created.router = new URLRouter;
            new RestController(created.container).register(created.router);
            new WebController(created.container).register(created.router);
            entries[key] = created;
            entry = key in entries;
        }
        // Name and role can have changed since the last request
        entry.container.identity = identity;
        entry.router.handleRequest(request, response);
    }

    private bool findIdentity(HTTPServerRequest request, out Identity identity) {
        string tenant, user;
        return platform.sessions.find(request.cookies.get(cookieName, ""), tenant, user)
            && platform.accounts.lookup(tenant, user, identity);
    }

    private void showLogin(HTTPServerRequest request, HTTPServerResponse response) {
        renderLogin(response, platform.accounts.firstTenant, "", "");
    }

    private static void renderLogin(HTTPServerResponse response, string tenant, string user, string message) {
        response.headers["Cache-Control"] = "no-store";
        response.render!("login.dt", tenant, user, message);
    }

    private void login(HTTPServerRequest request, HTTPServerResponse response) {
        import std.string : strip, toLower;

        // Other websites must not log the user in with their account
        if (request.headers.get("Origin", platform.settings.origin) != platform.settings.origin) {
            response.writeBody("Forbidden", HttpStatus.Forbidden, "text/plain");
            return;
        }
        const tenant = request.form.get("tenant", "").strip.toLower;
        const user = request.form.get("user", "").strip.toLower;
        try {
            import std.algorithm : min;
            // Without the port, which is different for each connection
            const key = request.clientAddress.toAddressString ~ " " ~ tenant[0 .. min($, 32)] ~ "/" ~ user[0 .. min($, 32)];
            platform.sessions.checkAttempt(key);
            const identity = platform.accounts.authenticate(tenant, user, request.form.get("password", ""));
            platform.sessions.clearAttempts(key);
            auto cookie = response.setCookie(cookieName, platform.sessions.open(identity.tenant, identity.user), "/",
                Cookie.Encoding.none);
            setProtection(cookie);
            response.redirect("/", HttpStatus.SeeOther);
        } catch (StudioException error) {
            response.statusCode = HttpStatus.Unauthorized;
            renderLogin(response, tenant, user, error.msg);
        }
    }

    private void logout(HTTPServerRequest request, HTTPServerResponse response) {
        Identity identity;
        if (!findIdentity(request, identity)) {
            response.writeBody(`{"error":"Bitte anmelden."}`, HttpStatus.Unauthorized, "application/json");
            return;
        }
        platform.sessions.close(request.cookies.get(cookieName, ""));
        auto cookie = response.setCookie(cookieName, "", "/", Cookie.Encoding.none);
        setProtection(cookie);
        cookie.maxAge = 0;
        response.writeVoidBody();
    }

    private void setProtection(Cookie cookie) {
        import std.algorithm : startsWith;
        cookie.httpOnly = true;
        cookie.sameSite = Cookie.SameSite.strict;
        cookie.secure = platform.settings.origin.startsWith("https://");
    }
}
