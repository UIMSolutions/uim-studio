module uim.studio.presentation.http.server;

import vibe.core.core : runApplication, setTaskStackSize;
import vibe.core.log : LogLevel, logInfo, setLogLevel;
import vibe.http.fileserver : serveStaticFiles;
import vibe.http.router;
import vibe.http.server;
import vibe.stream.tls : TLSContextKind, createTLSContext;
import uim.studio.container;
import uim.studio.infrastructure.configuration.settings;
import uim.studio.presentation.http.gateway;
import uim.studio.presentation.http.guard;

/// Run the server until it is terminated. Returns the exit code of the process.
/// Params:
///   started = called as soon as requests are answered
int serve(Platform platform, void delegate() started = null) {
    // The D parser is recursive and needs more than the default of 512 KiB for long expressions
    setTaskStackSize(16 * 1024 * 1024);
    final switch (platform.settings.logLevel) {
        case "debug": setLogLevel(LogLevel.debug_); break;
        case "info": setLogLevel(LogLevel.info); break;
        case "warn": setLogLevel(LogLevel.warn); break;
        case "error": setLogLevel(LogLevel.error); break;
    }
    if (platform.settings.sandbox == SandboxKind.off) {
        import vibe.core.log : logWarn;
        logWarn("The sandbox is off: compilers and programs run with all rights of this user");
    }

    if (platform.accounts) {
        import std.stdio : stderr;
        // Not in the log, because it could be stored
        if (const password = platform.accounts.initialize(platform.settings.adminPassword, platform.settings.publicServer))
            stderr.writefln("Mandant %s, Benutzer %s, Passwort %s. Bitte nach dem ersten Anmelden ändern.",
                platform.accounts.firstTenant, platform.accounts.firstUser, password);
    }
    auto gateway = new Gateway(platform);
    auto listener = listenHTTP(createServerSettings(platform.settings), createRouter(platform.settings, gateway));
    scope(exit) {
        listener.stopListening();
        gateway.close();
    }
    if (started !is null) started();
    else logInfo("UIM Studio: %s", platform.settings.entrance);
    string[] others; // Read by main
    return runApplication(&others);
}

private HTTPServerSettings createServerSettings(Settings settings) {
    auto result = new HTTPServerSettings;
    result.bindAddresses = [settings.address];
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

private URLRouter createRouter(Settings settings, Gateway gateway) {
    auto guard = new Guard(settings);
    auto router = new URLRouter;
    router.any("*", &guard.handle);
    gateway.register(router);
    router.get("*", serveStaticFiles(resourceDirectory));
    return router;
}
