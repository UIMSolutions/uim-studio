module uim.studio.presentation.desktop.launcher;

import core.sys.posix.signal : SIGTERM;
import std.file : mkdirRecurse, thisExePath;
import std.json;
import std.path : absolutePath, buildPath;
import std.stdio : File, readln;
import uim.studio.container;
import uim.studio.domain.exceptions.errors;
import uim.studio.infrastructure.configuration.settings;
import uim.studio.presentation.desktop.webview;
import uim.studio.presentation.http.server;
import vibe.core.core : exitEventLoop, runTask;
import vibe.core.process : Config, Process, Redirect, pipeProcess;

/// Run the server together with a window. Closing the window ends both.
int runDesktop(Settings settings) {
    mkdirRecurse(settings.storagePath);
    auto lock = File(buildPath(settings.storagePath, ".lock"), "w");
    if (!lock.tryLock()) return showMessage(settings, "UIM Studio läuft bereits.");
    Process window;
    // After a signal the window is still open. The event loop has ended, so nobody else waits for the process.
    scope(exit) if (window && !window.exited) {
        import core.sys.posix.sys.wait : waitpid;
        window.kill();
        waitpid(window.pid, null, 0);
    }
    try {
        return serve(new Platform(settings), {
            window = openWindow(settings);
            runTask(() nothrow {
                try window.wait();
                catch (Exception error) {
                    import vibe.core.log : logError;
                    logError("The window cannot be shown: %s", error.msg);
                }
                exitEventLoop();
            });
        });
    } catch (StudioException error) {
        throw error;
    } catch (Exception error) {
        return showMessage(settings, "Der lokale Server konnte nicht starten: " ~ error.msg
            ~ "\nMit STUDIO_PORT lässt sich ein anderer Port wählen.");
    }
}

/// The window has its own process, because GTK and the server both need a main loop.
private Process openWindow(Settings settings) {
    auto pipes = pipeProcess([thisExePath, windowArgument], Redirect.stdin);
    // Other users can see arguments, but not this
    pipes.stdin.write(JSONValue([
        "address": settings.entrance,
        "origin": settings.origin,
        "message": "",
        "directory": buildPath(settings.storagePath.absolutePath, "webview")
    ]).toString ~ "\n");
    pipes.stdin.close();
    return pipes.process;
}

private int showMessage(Settings settings, string message) {
    import std.stdio : stderr;

    stderr.writeln(message);
    showWebView(WebViewContent(null, null, message, buildPath(settings.storagePath.absolutePath, "webview-message")));
    return 1;
}

enum windowArgument = "--window";

/// Entry point of the process with the window.
int runWindow() {
    import core.sys.posix.signal : SIG_SETMASK, pthread_sigmask, sigemptyset, sigset_t;

    // The server blocks signals for its event loop, and this process has inherited that
    sigset_t none;
    sigemptyset(&none);
    pthread_sigmask(SIG_SETMASK, &none, null);
    // Do not outlive the server
    enum PR_SET_PDEATHSIG = 1;
    prctl(PR_SET_PDEATHSIG, SIGTERM, 0, 0, 0);
    auto json = parseJSON(readln());
    showWebView(WebViewContent(json["address"].str, json["origin"].str, json["message"].str, json["directory"].str,
        buildPath(resourceDirectory, "splash.png")));
    return 0;
}

private extern (C) int prctl(int option, ulong, ulong, ulong, ulong) nothrow @nogc;
