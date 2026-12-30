module uim.studio.presentation.desktop.webview;

import core.sys.posix.dlfcn : RTLD_GLOBAL, RTLD_NOW, dlopen, dlsym;
import std.string : fromStringz, startsWith, toStringz;
import uim.studio.domain.exceptions.errors;

/// Functions of GTK 4 and WebKitGTK 6. They are loaded when a window is opened,
/// so that the server works on computers without a desktop.
private struct Library {
extern (C) @system:
    int function() gtk_init_check;
    void* function() gtk_overlay_new;
    void function(void*, void*) gtk_overlay_set_child;
    void function(void*, void*) gtk_overlay_add_overlay;
    void function(void*, void*) gtk_overlay_remove_overlay;
    void* function(int, int) gtk_box_new;
    void function(void*, void*) gtk_box_append;
    void* function(const char*) gtk_picture_new_for_filename;
    void function(void*, const char*) gtk_widget_add_css_class;
    void function(void*, int) gtk_widget_set_halign;
    void function(void*, int) gtk_widget_set_valign;
    void function(void*, int) gtk_widget_set_hexpand;
    void* function() gtk_css_provider_new;
    void function(void*, const char*, ptrdiff_t) gtk_css_provider_load_from_data;
    void function(void*, void*, uint) gtk_style_context_add_provider_for_display;
    void* function() gdk_display_get_default;
    void function(void*, const char*, uint) gtk_show_uri;
    uint function(uint, void*, void*) g_timeout_add;
    void* function() gtk_window_new;
    void function(void*, const char*) gtk_window_set_title;
    void function(void*, int, int) gtk_window_set_default_size;
    void function(void*, void*) gtk_window_set_child;
    void function(void*) gtk_window_present;
    void function(const char*) gtk_window_set_default_icon_name;
    void* function() gtk_settings_get_default;
    void* function() gtk_file_dialog_new;
    void function(void*, const char*) gtk_file_dialog_set_initial_name;
    void function(void*, void*, void*, void*, void*) gtk_file_dialog_save;
    void* function(void*, void*, void**) gtk_file_dialog_save_finish;
    void function(void*, const char*) gtk_file_dialog_set_title;
    void function(void*, void*, void*, void*, void*) gtk_file_dialog_select_folder;
    void* function(void*, void*, void**) gtk_file_dialog_select_folder_finish;
    char* function(void*) g_file_get_path;
    void function(const char*) g_set_prgname;
    void* function(void*, int) g_main_loop_new;
    void function(void*) g_main_loop_run;
    void function(void*) g_main_loop_quit;
    void function(void*) g_free;
    void* function(void*) g_object_ref;
    void function(void*) g_object_unref;
    void function(void*, const char*, ...) g_object_set;
    void* function(size_t, const char*, ...) g_object_new;
    ulong function(void*, const char*, void*, void*, void*, int) g_signal_connect_data;
    size_t function() webkit_web_view_get_type;
    void function(void*, const char*) webkit_web_view_load_uri;
    void function(void*, const char*) webkit_web_view_load_plain_text;
    void* function(void*) webkit_web_view_get_user_content_manager;
    int function(void*, const char*, const char*) webkit_user_content_manager_register_script_message_handler;
    void function(void*, const char*, ptrdiff_t, const char*, const char*, void*, void*, void*)
        webkit_web_view_evaluate_javascript;
    void* function(const char*, const char*) webkit_network_session_new;
    void function(void*, int, void*) webkit_network_session_set_proxy_settings;
    void* function(void*) webkit_navigation_policy_decision_get_navigation_action;
    void* function(void*) webkit_navigation_action_get_request;
    int function(void*) webkit_navigation_action_is_user_gesture;
    const(char)* function(void*) webkit_uri_request_get_uri;
    void function(void*) webkit_policy_decision_ignore;
    void function(void*) webkit_permission_request_deny;
    void function(void*, const char*) webkit_download_set_destination;
    void function(void*, int) webkit_download_set_allow_overwrite;
    void function(void*) webkit_download_cancel;
}

private __gshared Library lib;
private __gshared void* window;
private __gshared string allowedOrigin;
private __gshared void* overlay, splash;
private __gshared bool isLoaded, wasSplashLongEnough;

enum applicationId = "io.github.UIMSolutions.UIMStudio";

/// What the window shows. Without an address, it shows the message.
struct WebViewContent {
    string address;
    string origin;
    string message;
    string directory;   /// For the storage of the browser
    string picture;     /// Shown until the page is loaded. Optional
}

private void load() {
    auto handle = dlopen("libwebkitgtk-6.0.so.4", RTLD_NOW | RTLD_GLOBAL);
    if (handle is null)
        throw new UnavailableException("Für den Desktop-Modus fehlt WebKitGTK 6.0 (libwebkitgtk-6.0.so.4).");
    static foreach (name; __traits(allMembers, Library)) {{
        // Also finds the functions of GTK and GLib, which WebKit depends on
        auto symbol = dlsym(handle, name);
        if (symbol is null) throw new UnavailableException("In WebKitGTK oder GTK fehlt die Funktion " ~ name ~ ".");
        __traits(getMember, lib, name) = cast(typeof(__traits(getMember, lib, name))) symbol;
    }}
}

/// Show a window until the user closes it.
void showWebView(WebViewContent content) {
    load();
    lib.g_set_prgname(applicationId);
    if (!lib.gtk_init_check()) throw new UnavailableException("Es ist keine grafische Oberfläche erreichbar.");
    allowedOrigin = content.origin;
    lib.g_object_set(lib.gtk_settings_get_default(), "gtk-application-prefer-dark-theme", 1, null);
    lib.gtk_window_set_default_icon_name(applicationId);
    window = lib.gtk_window_new();
    lib.gtk_window_set_title(window, "UIM Studio");
    lib.gtk_window_set_default_size(window, 1360, 860);

    auto session = lib.webkit_network_session_new((content.directory ~ "/data").toStringz,
        (content.directory ~ "/cache").toStringz);
    enum noProxy = 1;
    lib.webkit_network_session_set_proxy_settings(session, noProxy, null);
    connect(session, "download-started", &onDownload);
    auto view = lib.g_object_new(lib.webkit_web_view_get_type(), "network-session", session, null);
    connect(view, "decide-policy", &onNavigation);
    connect(view, "permission-request", &onPermission);
    auto scripts = lib.webkit_web_view_get_user_content_manager(view);
    lib.g_signal_connect_data(scripts, "script-message-received::chooseFolder", cast(void*) &onChooseFolder, view, null, 0);
    lib.webkit_user_content_manager_register_script_message_handler(scripts, "chooseFolder", null);
    if (content.address.length) lib.webkit_web_view_load_uri(view, content.address.toStringz);
    else lib.webkit_web_view_load_plain_text(view, content.message.toStringz);

    auto loop = lib.g_main_loop_new(null, 0);
    lib.g_signal_connect_data(window, "close-request", &onClose, loop, null, 0);
    if (content.picture.length) {
        overlay = lib.gtk_overlay_new();
        lib.gtk_overlay_set_child(overlay, view);
        showSplash(content.picture);
        connect(view, "load-changed", &onLoadChanged);
    }
    lib.gtk_window_set_child(window, content.picture.length ? overlay : view);
    lib.gtk_window_present(window);
    lib.g_main_loop_run(loop);
}

/// Cover the page with a picture. The page below already has its size, so it can arrange itself.
private void showSplash(string picture) {
    enum center = 3, applicationPriority = 600;
    enum shortest = 1200, longest = 15_000; // Milliseconds
    static immutable css = ".splash{background:#13151e;}.splash picture{background:#fff;border-radius:16px;}";
    auto styles = lib.gtk_css_provider_new();
    lib.gtk_css_provider_load_from_data(styles, css.ptr, css.length);
    lib.gtk_style_context_add_provider_for_display(lib.gdk_display_get_default(), styles, applicationPriority);
    auto image = lib.gtk_picture_new_for_filename(picture.toStringz);
    lib.gtk_widget_set_halign(image, center);
    lib.gtk_widget_set_valign(image, center);
    lib.gtk_widget_set_hexpand(image, 1);
    splash = lib.gtk_box_new(0, 0);
    lib.gtk_widget_add_css_class(splash, "splash");
    lib.gtk_box_append(splash, image);
    lib.gtk_overlay_add_overlay(overlay, splash);
    lib.g_timeout_add(shortest, cast(void*) &onSplashTime, null);
    lib.g_timeout_add(longest, cast(void*) &onSplashTimeout, null);
}

private void hideSplash() {
    if (splash is null || !isLoaded || !wasSplashLongEnough) return;
    lib.gtk_overlay_remove_overlay(overlay, splash);
    splash = null;
}

private extern (C) void onLoadChanged(void*, int event, void*) nothrow {
    enum finished = 3; // Also after errors
    if (event != finished) return;
    isLoaded = true;
    try hideSplash();
    catch (Exception) {}
}

private extern (C) int onSplashTime(void*) nothrow {
    wasSplashLongEnough = true;
    try hideSplash();
    catch (Exception) {}
    return 0;
}

private extern (C) int onSplashTimeout(void*) nothrow {
    isLoaded = true;
    return onSplashTime(null);
}

private void connect(F)(void* instance, const char* signal, F callback) {
    lib.g_signal_connect_data(instance, signal, cast(void*) callback, null, null, 0);
}

private extern (C) int onClose(void*, void* loop) nothrow {
    try lib.g_main_loop_quit(loop);
    catch (Exception) {}
    return 0;
}

/// The window only shows the studio, neither other websites nor local files.
/// Links that the user clicks open in the browser.
private extern (C) int onNavigation(void*, void* decision, int type, void*) nothrow {
    enum newWindow = 1, response = 2;
    if (type == response) return 0;
    try {
        auto action = lib.webkit_navigation_policy_decision_get_navigation_action(decision);
        const uri = lib.webkit_uri_request_get_uri(lib.webkit_navigation_action_get_request(action));
        const address = uri.fromStringz;
        if (isAllowed(address, allowedOrigin)) return 0;
        if (type == newWindow && address.startsWith("https://", "http://") && lib.webkit_navigation_action_is_user_gesture(action))
            lib.gtk_show_uri(window, uri, 0);
        lib.webkit_policy_decision_ignore(decision);
    } catch (Exception) {}
    return 1;
}

private bool isAllowed(const(char)[] address, string origin) @safe pure nothrow @nogc {
    if (address == "about:blank") return true;
    if (!origin.length) return false;
    if (address.startsWith("blob:")) address = address["blob:".length .. $];
    return address.startsWith(origin) && address.length > origin.length && address[origin.length] == '/';
}

/// Camera, microphone, location and so on are not needed.
private extern (C) int onPermission(void*, void* request, void*) nothrow {
    try lib.webkit_permission_request_deny(request);
    catch (Exception) {}
    return 1;
}

private extern (C) void onDownload(void*, void* download, void*) nothrow {
    try connect(download, "decide-destination", &onDestination);
    catch (Exception) {}
}

/// Ask where to save. In Flatpak, this dialog gives access to the chosen file only.
private extern (C) int onDestination(void* download, const(char)* name, void*) nothrow {
    try {
        auto dialog = lib.gtk_file_dialog_new();
        lib.gtk_file_dialog_set_initial_name(dialog, name);
        lib.gtk_file_dialog_save(dialog, window, null, &onFileChosen, lib.g_object_ref(download));
        lib.g_object_unref(dialog);
    } catch (Exception) {}
    return 1;
}

private extern (C) void onFileChosen(void* dialog, void* result, void* download) nothrow {
    try {
        auto file = lib.gtk_file_dialog_save_finish(dialog, result, null);
        auto path = file is null ? null : lib.g_file_get_path(file);
        if (path is null) {
            lib.webkit_download_cancel(download);
        } else {
            // The dialog has already asked whether to replace the file
            lib.webkit_download_set_allow_overwrite(download, 1);
            lib.webkit_download_set_destination(download, path);
            lib.g_free(path);
        }
        if (file !is null) lib.g_object_unref(file);
        lib.g_object_unref(download);
    } catch (Exception) {}
}

/// The page asks for a directory. In Flatpak, this dialog gives access to the chosen one only.
private extern (C) void onChooseFolder(void*, void*, void* view) nothrow {
    try {
        auto dialog = lib.gtk_file_dialog_new();
        lib.gtk_file_dialog_set_title(dialog, "Projektordner öffnen");
        lib.gtk_file_dialog_select_folder(dialog, window, null, &onFolderChosen, lib.g_object_ref(view));
        lib.g_object_unref(dialog);
    } catch (Exception) {}
}

private extern (C) void onFolderChosen(void* dialog, void* result, void* view) nothrow {
    try {
        scope(exit) lib.g_object_unref(view);
        auto file = lib.gtk_file_dialog_select_folder_finish(dialog, result, null);
        if (file is null) return; // Cancelled
        scope(exit) lib.g_object_unref(file);
        auto path = lib.g_file_get_path(file);
        if (path is null) return;
        scope(exit) lib.g_free(path);
        const script = folderScript(path.fromStringz.idup);
        lib.webkit_web_view_evaluate_javascript(view, script.toStringz, script.length, null, null, null, null, null);
    } catch (Exception) {}
}

private string folderScript(string path) {
    import std.json : JSONValue;
    return "document.dispatchEvent(new CustomEvent('folderchosen', {detail: " ~ JSONValue(path).toString ~ "}))";
}

unittest {
    import std.algorithm : canFind;
    assert(folderScript(`/a"b\c`).canFind(`{detail: "\/a\"b\\c"}`));


    enum origin = "http://127.0.0.1:8788";
    foreach (good; [origin ~ "/", origin ~ "/?token=x", "blob:" ~ origin ~ "/1-2", "about:blank"])
        assert(isAllowed(good, origin));
    foreach (bad; ["http://127.0.0.1:87880/", origin ~ ".example/", origin, "file:///etc/passwd", "https://example.org/",
        "blob:https://example.org/1", "data:text/html,x", ""]) assert(!isAllowed(bad, origin));
    assert(!isAllowed("/", ""));
}
