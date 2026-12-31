module uim.studio.infrastructure.configuration.settings;

import std.ascii : isAlphaNum;
import std.algorithm : all, canFind, filter, startsWith;
import std.array : array, split;
import std.conv : ConvException, to;
import std.exception : enforce;
import std.file : exists, readText, thisExePath;
import std.json;
import std.path : absolutePath, buildNormalizedPath, buildPath, dirName, expandTilde;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.access;
import uim.studio.domain.types.toolchain;
import uim.studio.domain.types.workspace : validName;

enum defaultConfigurationFile = "config/default.json";

enum StorageKind { memory, filesystem }

/// `off` runs compilers and programs with all rights of the server.
enum SandboxKind { required, off }

/// Typed configuration. The initial values are the defaults.
struct Settings {
    string address = "127.0.0.1"; /// Where the server listens
    string publicUrl;            /// Address in the browser, if it is not the one of this computer
    ushort port = 8787;
    string tlsCertificate;
    string tlsKey;
    string token;                /// Secret that clients need. Empty if everything on this computer has access
    bool accounts;               /// Whether users have to log in
    string adminPassword;        /// For the first account. Generated if empty
    string githubApi = "https://api.github.com";
    string githubCertificates;   /// File with trusted certificates. Empty for those of the system
    StorageKind storage = StorageKind.filesystem;
    string storagePath = "data";
    SandboxKind sandbox = SandboxKind.required;
    string mounts;               /// Further directories with compilers, separated by colons
    bool network;                /// Whether programs may use the network on request
    string readable;             /// Directories for programs on request, separated by colons
    string writable;
    bool folders;                /// Whether projects in directories of this computer can be edited
    uint buildTimeout = 120;     /// In seconds
    uint runTimeout = 10;
    uint parallel = 4;           /// How many users can build at the same time
    string logLevel = "info";
    Compiler[] compilers;

    bool publicServer() const { return publicUrl.length != 0 || address != "127.0.0.1"; }

    bool usesTls() const { return tlsCertificate.length > 0; }

    /// Address in the browser, without a slash at the end.
    string origin() const {
        return publicUrl.length ? publicUrl : (usesTls ? "https://" : "http://") ~ "127.0.0.1:" ~ port.to!string;
    }

    /// Expected Host header.
    string host() const {
        import std.string : indexOf;
        const text = origin;
        return text[text.indexOf("://") + 3 .. $];
    }

    /// Whether nobody else on this computer can act as the user.
    bool isProtected() const { return token.length > 0 || accounts; }

    string[] mountedDirectories() const { return directories(mounts); }

    /// Resources for programs that ask for them.
    Access access() const { return Access(network, directories(readable), directories(writable)); }

    /// Address for the browser, which stores the token as a cookie.
    string entrance() const { return origin ~ (token.length ? "/?token=" ~ token : ""); }

    private static string[] directories(string text) {
        import std.algorithm : map;
        return text.split(":").filter!(path => path.length > 0).map!(path => expandTilde(path)).array;
    }

    /// Assign a value by its name in the configuration file.
    void set(string key, string value) {
        try {
            switch (key) {
                case "server.address": address = value; break;
                case "server.publicUrl": publicUrl = value; break;
                case "accounts.enabled": accounts = value.to!bool; break;
                case "accounts.adminPassword": adminPassword = value; break;
                case "github.api": githubApi = value; break;
                case "github.certificates": githubCertificates = value; break;
                case "build.parallel": parallel = value.to!uint; break;
                case "server.port": port = value.to!ushort; break;
                case "server.tlsCertificate": tlsCertificate = value; break;
                case "server.tlsKey": tlsKey = value; break;
                case "server.token": token = value; break;
                case "access.network": network = value.to!bool; break;
                case "access.read": readable = value; break;
                case "access.write": writable = value; break;
                case "access.folders": folders = value.to!bool; break;
                case "storage.type": storage = value.to!StorageKind; break;
                case "storage.path": storagePath = value; break;
                case "build.sandbox": sandbox = value.to!SandboxKind; break;
                case "build.mounts": mounts = value; break;
                case "build.buildTimeout": buildTimeout = value.to!uint; break;
                case "build.runTimeout": runTimeout = value.to!uint; break;
                case "logging.level": logLevel = value; break;
                default: throw new ValidationException("Unknown setting " ~ key);
            }
        } catch (ConvException) {
            throw new ValidationException("Invalid value for the setting " ~ key);
        }
    }

    /// Params:
    ///   file = path of the configuration, or empty
    void validate(string file = null) const {
        enforce!ValidationException((tlsCertificate.length > 0) == (tlsKey.length > 0),
            "server.tlsCertificate and server.tlsKey have to be set together");
        enforce!ValidationException(port > 0 && storagePath.length, "server.port and storage.path must not be empty");
        enforce!ValidationException(mountedDirectories.all!(path => path.startsWith("/") && path != "/"),
            "build.mounts needs absolute paths of directories");
        enforce!ValidationException(!token.length || (token.length >= 16 && token.all!(c => isAlphaNum(c) || c == '-')),
            "server.token needs at least 16 letters, digits or hyphens");
        enforce!ValidationException(!publicUrl.length || validOrigin(publicUrl),
            "server.publicUrl has to look like https://studio.example.org");
        enforce!ValidationException(validOrigin(githubApi) || validOrigin(githubApi.chompSuffix("/api/v3")),
            "github.api has to look like https://api.github.com or https://github.example.org/api/v3");
        enforce!ValidationException(address == "127.0.0.1" || usesTls,
            "Non-loopback listeners require a TLS certificate and key");
        if (publicServer) {
            enforce!ValidationException(accounts && publicUrl.startsWith("https://"),
                "Public servers require accounts.enabled and an HTTPS server.publicUrl");
            enforce!ValidationException(!network && !readable.length && !mounts.length,
                "Public servers cannot grant network access, shared read paths or extra build mounts");
            enforce!ValidationException(githubApi.startsWith("https://"),
                "Public servers require HTTPS for github.api");
        }
        if (accounts) {
            enforce!ValidationException(!token.length, "server.token cannot be combined with accounts.enabled");
            enforce!ValidationException(!folders, "access.folders cannot be combined with accounts.enabled");
            enforce!ValidationException(!access.writable.length,
                "access.write cannot be combined with accounts.enabled, because all tenants would share it");
            enforce!ValidationException(sandbox == SandboxKind.required, "accounts.enabled needs the sandbox");
            enforce!ValidationException(storage == StorageKind.filesystem, "accounts.enabled needs the storage filesystem");
        }
        enforce!ValidationException(parallel >= 1 && parallel <= 64, "build.parallel has to be between 1 and 64");
        foreach (path; access.readable ~ access.writable) {
            enforce!ValidationException(path.startsWith("/") && path == buildNormalizedPath(path),
                "access.read and access.write need absolute paths without a slash at the end");
            foreach (reserved; ["/usr", "/etc", "/proc", "/dev", "/sys", "/app", "/work", "/home/studio"])
                enforce!ValidationException(!overlaps(path, reserved), path ~ " cannot be made accessible");
            // Programs must not read other projects or give themselves more access
            enforce!ValidationException(!overlaps(path, storagePath.absolutePath.buildNormalizedPath),
                path ~ " cannot be made accessible, because it overlaps with storage.path");
            enforce!ValidationException(!file.length || !overlaps(path, file.absolutePath.buildNormalizedPath),
                path ~ " cannot be made accessible, because it contains the configuration");
        }
        enforce!ValidationException(buildTimeout >= 1 && buildTimeout <= 3600 && runTimeout >= 1 && runTimeout <= 3600,
            "Timeouts have to be between 1 and 3600 seconds");
        enforce!ValidationException(["debug", "info", "warn", "error"].canFind(logLevel),
            "logging.level has to be debug, info, warn or error");
        foreach (index, compiler; compilers) {
            enforce!ValidationException(validName(compiler.id) && compiler.name.length && validName(compiler.language)
                && compiler.executable.length && compiler.executable[0] != '-' && compiler.buildCommand.length,
                "Incomplete compiler " ~ compiler.id);
            foreach (other; compilers[0 .. index])
                enforce!ValidationException(other.id != compiler.id, "Duplicate compiler " ~ compiler.id);
        }
    }
}

/// Whether a text is a protocol and a host without a path. HTTP is only for this computer.
private bool validOrigin(string text) {
    import std.regex : matchFirst;
    return !text.matchFirst(`^(https://[a-z0-9.-]+|http://(127\.0\.0\.1|localhost))(:[0-9]{1,5})?$`).empty;
}

private string chompSuffix(string text, string suffix) {
    import std.string : chomp;
    return text.chomp(suffix);
}

private bool overlaps(string a, string b) @safe pure {
    return a == "/" || b == "/" || a == b || a.startsWith(b ~ "/") || b.startsWith(a ~ "/");
}

/// Directory with the files for the browser: of an installation, or of the source code.
string resourceDirectory() {
    const prefix = thisExePath.dirName.dirName;
    foreach (path; [buildPath(prefix, "share/uim-studio/dist"), "dist", buildPath(prefix, "dist")])
        if (exists(buildPath(path, "index.html"))) return path;
    throw new ValidationException("The directory dist with the user interface is missing");
}

private string randomToken() {
    import std.digest : toHexString;
    import std.stdio : File;

    ubyte[32] bytes;
    File("/dev/urandom", "rb").rawRead(bytes[]);
    return bytes.toHexString.idup;
}

/// Environment variables and the settings they override.
immutable string[2][] environmentVariables = [
    ["STUDIO_PORT", "server.port"],
    ["STUDIO_ADDRESS", "server.address"],
    ["STUDIO_PUBLIC_URL", "server.publicUrl"],
    ["STUDIO_ACCOUNTS", "accounts.enabled"],
    ["STUDIO_ADMIN_PASSWORD", "accounts.adminPassword"],
    ["STUDIO_GITHUB_API", "github.api"],
    ["STUDIO_GITHUB_CERTIFICATES", "github.certificates"],
    ["STUDIO_BUILD_PARALLEL", "build.parallel"],
    ["STUDIO_TLS_CERTIFICATE", "server.tlsCertificate"],
    ["STUDIO_TLS_KEY", "server.tlsKey"],
    ["STUDIO_TOKEN", "server.token"],
    ["STUDIO_ACCESS_NETWORK", "access.network"],
    ["STUDIO_ACCESS_READ", "access.read"],
    ["STUDIO_ACCESS_WRITE", "access.write"],
    ["STUDIO_ACCESS_FOLDERS", "access.folders"],
    ["STUDIO_STORAGE", "storage.type"],
    ["STUDIO_STORAGE_PATH", "storage.path"],
    ["STUDIO_SANDBOX", "build.sandbox"],
    ["STUDIO_BUILD_MOUNTS", "build.mounts"],
    ["STUDIO_BUILD_TIMEOUT", "build.buildTimeout"],
    ["STUDIO_RUN_TIMEOUT", "build.runTimeout"],
    ["STUDIO_LOG_LEVEL", "logging.level"]
];

/// Load the settings: built-in defaults, then the file, then the environment.
/// Params:
///   file = JSON file. If empty, the default file is used when it exists.
///   environment = environment variables
///   isDesktop = use the directories of the user and always require a token
Settings loadSettings(string file, const string[string] environment, bool isDesktop = false) {
    Settings settings;
    if (isDesktop) {
        // Browsers keep projects by address, so the port must not change between starts
        settings.port = 8788;
        settings.folders = true;
        settings.storagePath = buildPath(environment.get("XDG_DATA_HOME", expandTilde("~/.local/share")), "uim-studio");
        const path = buildPath(environment.get("XDG_CONFIG_HOME", expandTilde("~/.config")), "uim-studio/config.json");
        if (!file.length && exists(path)) file = path;
    }
    settings.compilers = defaultCompilers;
    if (!isDesktop && !file.length && exists(defaultConfigurationFile)) file = defaultConfigurationFile;
    if (file.length) {
        try settings.apply(null, parseJSON(readText(file)));
        catch (JSONException error)
            throw new ValidationException("The configuration file " ~ file ~ " is not valid: " ~ error.msg);
    }
    foreach (variable; environmentVariables)
        if (auto value = variable[0] in environment) settings.set(variable[1], *value);
    // Programs with access to the network could use the API of the studio, other users could change directories
    if (isDesktop) settings.accounts = false;
    if (settings.token == "auto" || (!settings.token.length && !settings.accounts && (isDesktop || settings.network || settings.folders)))
        settings.token = randomToken();
    settings.validate(file);
    return settings;
}

private void apply(ref Settings settings, string key, JSONValue value) {
    if (key == "compilers") {
        settings.compilers = null;
        foreach (item; value.array) settings.compilers ~= readCompiler(item);
    } else if (value.type == JSONType.object) {
        foreach (name, child; value.object) settings.apply(key.length ? key ~ "." ~ name : name, child);
    } else {
        settings.set(key, value.type == JSONType.string ? value.str : value.toString);
    }
}

/// Without commands, a compiler is used through dub.
private Compiler readCompiler(JSONValue json) {
    string[] command(string name) {
        string[] result;
        if (name in json) foreach (item; json[name].array) result ~= item.str;
        return result;
    }

    auto result = dubCompiler(json["id"].str, json["name"].str, json["executable"].str);
    if ("language" in json) result.language = json["language"].str;
    if ("build" in json) {
        result.buildCommand = command("build");
        result.testCommand = command("test");
    }
    return result;
}

unittest {
    import std.exception : assertThrown;

    auto settings = loadSettings(null, ["STUDIO_PORT": "9000", "STUDIO_SANDBOX": "off", "PATH": "/x"]);
    assert(settings.port == 9000 && settings.sandbox == SandboxKind.off && settings.origin == "http://127.0.0.1:9000");
    assert(settings.compilers == defaultCompilers);
    assertThrown!ValidationException(loadSettings(null, ["STUDIO_PORT": "x"]));
    assertThrown!ValidationException(loadSettings(null, ["STUDIO_TLS_KEY": "key.pem"]));
    assertThrown!ValidationException(loadSettings(null, ["STUDIO_BUILD_MOUNTS": "opt"]));

    assert(!settings.token.length && settings.access.isEmpty && settings.entrance == settings.origin);
    settings = loadSettings(null, ["STUDIO_ACCESS_NETWORK": "true", "STUDIO_ACCESS_READ": "/srv/a:/srv/b"]);
    assert(settings.access.network && settings.access.readable == ["/srv/a", "/srv/b"] && settings.token.length == 64);
    foreach (path; ["/", "srv", "/usr/lib", "/srv/", "/srv/../etc", "/srv/studio", "/srv/studio/data/builds"])
        assertThrown!ValidationException(
            loadSettings(null, ["STUDIO_ACCESS_WRITE": path, "STUDIO_STORAGE_PATH": "/srv/studio/data"]));
    assertThrown!ValidationException(loadSettings(null, ["STUDIO_TOKEN": "short"]));

    const desktop = loadSettings(null, ["XDG_DATA_HOME": "/srv/data", "XDG_CONFIG_HOME": "/nonexistent"], true);
    assert(desktop.storagePath == "/srv/data/uim-studio" && desktop.port == 8788 && desktop.token.length == 64 && desktop.folders);
    settings = loadSettings(null, ["STUDIO_ACCESS_FOLDERS": "true"]);
    assert(settings.folders && settings.token.length == 64 && !loadSettings(null, null).folders);

    settings = loadSettings(null, ["STUDIO_ACCOUNTS": "true", "STUDIO_ACCESS_NETWORK": "true"]);
    assert(settings.accounts && !settings.token.length && settings.isProtected);
    settings = loadSettings(null, ["STUDIO_ACCOUNTS": "true", "STUDIO_ADDRESS": "0.0.0.0",
        "STUDIO_TLS_CERTIFICATE": "cert.pem", "STUDIO_TLS_KEY": "key.pem",
        "STUDIO_PUBLIC_URL": "https://studio.example.org"]);
    assert(settings.origin == "https://studio.example.org" && settings.host == "studio.example.org");
    enum url = "https://studio.example.org";
    assert(loadSettings(null, ["STUDIO_ACCOUNTS": "true", "STUDIO_PUBLIC_URL": url]).publicServer);
    foreach (bad; [["STUDIO_PUBLIC_URL": url],
        ["STUDIO_ACCOUNTS": "true", "STUDIO_PUBLIC_URL": url, "STUDIO_ADDRESS": "0.0.0.0"],
        ["STUDIO_ACCOUNTS": "true", "STUDIO_PUBLIC_URL": url, "STUDIO_ACCESS_NETWORK": "true"],
        ["STUDIO_ACCOUNTS": "true", "STUDIO_PUBLIC_URL": url, "STUDIO_ACCESS_READ": "/srv/a"],
        ["STUDIO_ACCOUNTS": "true", "STUDIO_PUBLIC_URL": url, "STUDIO_BUILD_MOUNTS": "/opt"],
        ["STUDIO_ADDRESS": "0.0.0.0"], ["STUDIO_ACCOUNTS": "true", "STUDIO_ADDRESS": "0.0.0.0"],
        ["STUDIO_ACCOUNTS": "true", "STUDIO_ACCESS_FOLDERS": "true"], ["STUDIO_ACCOUNTS": "true", "STUDIO_SANDBOX": "off"],
        ["STUDIO_ACCOUNTS": "true", "STUDIO_ACCESS_WRITE": "/srv/a"], ["STUDIO_ACCOUNTS": "true", "STUDIO_STORAGE": "memory"],
        ["STUDIO_PUBLIC_URL": "http://studio.example.org"], ["STUDIO_PUBLIC_URL": "https://a/b"],
        ["STUDIO_GITHUB_API": "http://github.example.org"]])
        assertThrown!ValidationException(loadSettings(null, bad));

    const compiler = readCompiler(parseJSON(
        `{"id":"gcc","name":"GCC","language":"c","executable":"gcc","build":["gcc","-g","-o","{output}","{sources}"]}`));
    assert(!compiler.usesDub && compiler.testCommand.length == 0 && compiler.language == "c");
}
