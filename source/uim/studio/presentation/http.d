module uim.studio.presentation.http;

import uim.web.http.status : HttpStatus;
import std.json : JSONValue;
import std.string : startsWith;
import vibe.core.core : runApplication;
import vibe.http.server;
import vibe.http.common : HTTPMethod;
import vibe.http.fileserver : serveStaticFiles;
import vibe.stream.operations : readAllUTF8;
import uim.studio.application.workspaces;
import uim.studio.domain.workspace;

private enum host = "127.0.0.1:8787";
private enum prefix = "/api/v1/snapshots/";

void serve(Workspaces service) {
    auto settings = new HTTPServerSettings;
    settings.bindAddresses = ["127.0.0.1"];
    settings.port = 8787;
    settings.maxRequestSize = maxBytes;
    auto assets = serveStaticFiles("dist/");

    void handle(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        res.headers["X-Content-Type-Options"] = "nosniff";
        res.headers["X-Frame-Options"] = "DENY";
        if (req.headers.get("Host", "") != host) {
            res.writeBody("Invalid host", HttpStatus.Forbidden, "text/plain");
            return;
        }
        auto path = req.requestPath.toString;
        if (!path.startsWith(prefix)) {
            if (req.method == HTTPMethod.GET) assets(req, res);
            else res.writeBody("Method not allowed", HttpStatus.MethodNotAllowed, "text/plain");
            return;
        }
        res.headers["Cache-Control"] = "no-store";
        if (req.headers.get("X-UIM-Studio", "") != "1" ||
            req.headers.get("Origin", "http://" ~ host) != "http://" ~ host) {
            res.writeBody("Forbidden", HttpStatus.Forbidden, "text/plain");
            return;
        }
        auto name = path[prefix.length .. $];
        try {
            if (req.method == HTTPMethod.GET) {
                if (!name.length) {
                    res.writeBody(JSONValue(service.list()).toString(), "application/json");
                    return;
                }
                auto data = service.load(name);
                if (data is null) res.writeBody("Not found", HttpStatus.NotFound, "text/plain");
                else res.writeBody(data, "application/json");
            } else if (req.method == HTTPMethod.POST) {
                if (req.headers.get("Content-Type", "") != "application/json") {
                    res.writeBody("JSON required", HttpStatus.UnsupportedMediaType, "text/plain");
                    return;
                }
                auto result = service.save(name, req.bodyReader.readAllUTF8(false, maxBytes));
                final switch (result) {
                    case SaveResult.created: res.writeBody("Created", HttpStatus.Created, "text/plain"); break;
                    case SaveResult.invalid: res.writeBody("Invalid snapshot", HttpStatus.BadRequest, "text/plain"); break;
                    case SaveResult.conflict: res.writeBody("Already exists", HttpStatus.Conflict, "text/plain"); break;
                }
            } else res.writeBody("Method not allowed", HttpStatus.MethodNotAllowed, "text/plain");
        } catch (Exception e) {
            res.writeBody("Snapshot service error", HttpStatus.InternalServerError, "text/plain");
        }
    }
    auto listener = listenHTTP(settings, &handle);
    scope(exit) listener.stopListening();
    runApplication();
}
