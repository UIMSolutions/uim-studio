module uim.studio.presentation.http.guard;

import std.conv : to;
import std.string : startsWith;
import uim.studio.infrastructure.configuration.settings;
import uim.web.http.status : HttpStatus;
import vibe.http.common : Cookie;
import vibe.http.server;

/// Checks every request before it reaches a handler. Other websites must not be
/// able to read projects or to start programs.
final class Guard {
    private string host;
    private string origin;
    private string token;
    private string cookieName;
    private bool hasAccounts;
    private bool publicServer;
    private bool secure;

    this(Settings settings) {
        hasAccounts = settings.accounts;
        publicServer = settings.publicServer;
        secure = settings.origin.startsWith("https://");
        host = settings.host;
        origin = settings.origin;
        token = settings.token;
        // Cookies are shared between all ports of a computer
        cookieName = "uim-studio-" ~ settings.port.to!string;
    }

    void handle(scope HTTPServerRequest request, scope HTTPServerResponse response) {
        response.headers["X-Content-Type-Options"] = "nosniff";
        response.headers["X-Frame-Options"] = "DENY";
        response.headers["Content-Security-Policy"] = "default-src 'self'; img-src 'self' data:; "
            ~ "style-src 'self' 'unsafe-inline'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; "
            ~ "form-action 'self'";
        if (hasAccounts || token.length) response.headers["Cache-Control"] = "no-store";
        if (publicServer) {
            response.headers["Strict-Transport-Security"] = "max-age=31536000";
            response.headers["Permissions-Policy"] = "camera=(), microphone=(), geolocation=()";
            response.headers["Cross-Origin-Resource-Policy"] = "same-origin";
            response.headers["Cross-Origin-Opener-Policy"] = "same-origin";
            import vibe.http.common : HTTPMethod;
            const site = request.headers.get("Sec-Fetch-Site", "");
            if ((site.length && site != "same-origin" && site != "none")
                || (request.method != HTTPMethod.GET && request.method != HTTPMethod.HEAD
                    && request.headers.get("Origin", "") != origin)) {
                response.writeBody("Forbidden", HttpStatus.Forbidden, "text/plain");
                return;
            }
        }
        if (request.headers.get("Host", "") != host) {
            response.writeBody("Invalid host", HttpStatus.Forbidden, "text/plain");
            return;
        }
        const path = request.requestPath.toString;
        if (hasAccounts) response.headers["Referrer-Policy"] = "same-origin";
        if (token.length) {
            if (path == "/" && isToken(request.query.get("token", ""))) {
                auto cookie = response.setCookie(cookieName, token, "/", Cookie.Encoding.none);
                cookie.httpOnly = true;
                cookie.secure = secure;
                cookie.sameSite = Cookie.SameSite.strict;
                response.headers["Cache-Control"] = "no-store";
                response.redirect("/");
                return;
            }
            const authorization = request.headers.get("Authorization", "");
            if (!isToken(request.cookies.get(cookieName, ""))
                && !(authorization.startsWith("Bearer ") && isToken(authorization["Bearer ".length .. $]))) {
                response.writeBody("Token required. Open the address that the server shows at its start.",
                    HttpStatus.Unauthorized, "text/plain");
                return;
            }
        }
        if (!path.startsWith("/api/") && !path.startsWith("/ui/")) return;
        response.headers["Cache-Control"] = "no-store";
        // Browsers do not send this header to other origins without asking the server first
        if (request.headers.get("X-UIM-Studio", "") != "1" || request.headers.get("Origin", origin) != origin)
            response.writeBody("Forbidden", HttpStatus.Forbidden, "text/plain");
    }

    /// Takes the same time for all texts of the right length.
    private bool isToken(string text) const {
        if (text.length != token.length) return false;
        uint difference;
        foreach (index, char c; text) difference |= c ^ token[index];
        return difference == 0;
    }
}
