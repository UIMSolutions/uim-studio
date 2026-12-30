module uim.studio.presentation.http.guard;

import std.string : startsWith;
import uim.studio.infrastructure.configuration.settings;
import uim.web.http.status : HttpStatus;
import vibe.http.server;

/// Checks every request before it reaches a handler. Other websites must not be
/// able to read projects or to start programs.
final class Guard {
    private string host;
    private string origin;

    this(Settings settings) {
        host = settings.host;
        origin = settings.origin;
    }

    void handle(scope HTTPServerRequest request, scope HTTPServerResponse response) {
        response.headers["X-Content-Type-Options"] = "nosniff";
        response.headers["X-Frame-Options"] = "DENY";
        response.headers["Content-Security-Policy"] = "default-src 'self'; img-src 'self' data:; "
            ~ "style-src 'self' 'unsafe-inline'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; "
            ~ "form-action 'self'";
        if (request.headers.get("Host", "") != host) {
            response.writeBody("Invalid host", HttpStatus.Forbidden, "text/plain");
            return;
        }
        const path = request.requestPath.toString;
        if (!path.startsWith("/api/") && !path.startsWith("/ui/")) return;
        response.headers["Cache-Control"] = "no-store";
        // Browsers do not send this header to other origins without asking the server first
        if (request.headers.get("X-UIM-Studio", "") != "1" || request.headers.get("Origin", origin) != origin)
            response.writeBody("Forbidden", HttpStatus.Forbidden, "text/plain");
    }
}
