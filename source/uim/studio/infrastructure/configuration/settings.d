module uim.studio.infrastructure.configuration.settings;

import std.algorithm : all, canFind, filter, startsWith;
import std.array : array, split;
import std.conv : ConvException, to;
import std.exception : enforce;
import std.file : exists, readText;
import std.json;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.toolchain;
import uim.studio.domain.types.workspace : validName;

enum defaultConfigurationFile = "config/default.json";

enum StorageKind { memory, filesystem }

/// `off` runs compilers and programs with all rights of the server.
enum SandboxKind { required, off }

/// Typed configuration. The initial values are the defaults.
struct Settings {
    ushort port = 8787;
    string tlsCertificate;
    string tlsKey;
    StorageKind storage = StorageKind.filesystem;
    string storagePath = "data";
    SandboxKind sandbox = SandboxKind.required;
    string mounts;               /// Further directories with compilers, separated by colons
    uint buildTimeout = 120;     /// In seconds
    uint runTimeout = 10;
    string logLevel = "info";
    Compiler[] compilers;

    bool usesTls() const { return tlsCertificate.length > 0; }

    /// Address in the browser, without a slash at the end.
    string origin() const { return (usesTls ? "https://" : "http://") ~ host; }

    /// Expected Host header.
    string host() const { return "127.0.0.1:" ~ port.to!string; }

    string[] mountedDirectories() const { return mounts.split(":").filter!(path => path.length > 0).array; }

    /// Assign a value by its name in the configuration file.
    void set(string key, string value) {
        try {
            switch (key) {
                case "server.port": port = value.to!ushort; break;
                case "server.tlsCertificate": tlsCertificate = value; break;
                case "server.tlsKey": tlsKey = value; break;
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

    void validate() const {
        enforce!ValidationException((tlsCertificate.length > 0) == (tlsKey.length > 0),
            "server.tlsCertificate and server.tlsKey have to be set together");
        enforce!ValidationException(port > 0 && storagePath.length, "server.port and storage.path must not be empty");
        enforce!ValidationException(mountedDirectories.all!(path => path.startsWith("/") && path != "/"),
            "build.mounts needs absolute paths of directories");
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

/// Environment variables and the settings they override.
immutable string[2][] environmentVariables = [
    ["STUDIO_PORT", "server.port"],
    ["STUDIO_TLS_CERTIFICATE", "server.tlsCertificate"],
    ["STUDIO_TLS_KEY", "server.tlsKey"],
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
Settings loadSettings(string file, const string[string] environment) {
    Settings settings;
    settings.compilers = defaultCompilers;
    if (!file.length && exists(defaultConfigurationFile)) file = defaultConfigurationFile;
    if (file.length) {
        try settings.apply(null, parseJSON(readText(file)));
        catch (JSONException error)
            throw new ValidationException("The configuration file " ~ file ~ " is not valid: " ~ error.msg);
    }
    foreach (variable; environmentVariables)
        if (auto value = variable[0] in environment) settings.set(variable[1], *value);
    settings.validate();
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

    const compiler = readCompiler(parseJSON(
        `{"id":"gcc","name":"GCC","language":"c","executable":"gcc","build":["gcc","-g","-o","{output}","{sources}"]}`));
    assert(!compiler.usesDub && compiler.testCommand.length == 0 && compiler.language == "c");
}
