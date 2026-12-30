module uim.studio.presentation.http.server;

import vibe.core.core : runApplication, setTaskStackSize;
import vibe.core.log : LogLevel, logInfo, setLogLevel;
import vibe.http.fileserver : serveStaticFiles;
import vibe.http.router;
import vibe.http.server;
import vibe.stream.tls : TLSContextKind, createTLSContext;
import uim.studio.container;
import uim.studio.infrastructure.configuration.settings;
import uim.studio.presentation.http.guard;
import uim.studio.presentation.rest.controller;
import uim.studio.presentation.web.controller;

/// Run the server until it is terminated. Returns the exit code of the process.
/// Params:
///   started = called as soon as requests are answered
int serve(Container container, void delegate() started = null) {
    // The D parser is recursive and needs more than the default of 512 KiB for long expressions
    setTaskStackSize(16 * 1024 * 1024);
    final switch (container.settings.logLevel) {
        case "debug": setLogLevel(LogLevel.debug_); break;
        case "info": setLogLevel(LogLevel.info); break;
        case "warn": setLogLevel(LogLevel.warn); break;
        case "error": setLogLevel(LogLevel.error); break;
    }
    if (container.settings.sandbox == SandboxKind.off) {
        import vibe.core.log : logWarn;
        logWarn("The sandbox is off: compilers and programs run with all rights of this user");
    }

    auto listener = listenHTTP(createServerSettings(container.settings), createRouter(container));
    scope(exit) {
        listener.stopListening();
        container.builder.close();
    }
    if (started !is null) started();
    else logInfo("UIM Studio: %s", container.settings.entrance);
    string[] others; // Read by main
    return runApplication(&others);
}

private HTTPServerSettings createServerSettings(Settings settings) {
    auto result = new HTTPServerSettings;
    result.bindAddresses = ["127.0.0.1"];
    result.port = settings.port;
    // Projects of 1 MiB get larger as form fields
    result.maxRequestSize = 4 * 1024 * 1024;
    result.serverString = "uim-studio";
    if (settings.usesTls) {
        result.tlsContext = createTLSContext(TLSContextKind.server);
        result.tlsContext.useCertificateChainFile(settings.tlsCertificate);
        result.tlsContext.usePrivateKeyFile(settings.tlsKey);
    }
    return result;
}

private URLRouter createRouter(Container container) {
    auto guard = new Guard(container.settings);
    auto router = new URLRouter;
    router.any("*", &guard.handle);
    new RestController(container).register(router);
    new WebController(container).register(router);
    router.get("*", serveStaticFiles(resourceDirectory));
    return router;
}
