module uim.studio.presentation.rest.mapper;

import std.algorithm : map;
import std.array : array;
import std.conv : to;
import std.json;
import std.string : chomp;
import uim.studio.domain.entities.language;
import uim.studio.domain.entities.performance;
import uim.studio.domain.entities.report;
import uim.studio.domain.entities.snippet;
import uim.studio.domain.entities.template_;
import uim.studio.domain.enumerations.symbols;
import uim.studio.domain.types.access;
import uim.studio.domain.types.debugging;
import uim.studio.domain.types.folder;
import uim.studio.domain.types.toolchain;

/// Name of an enumeration value, without the underscore that avoids D keywords.
private string nameOf(T)(T value) if (is(T == enum)) {
    return value.to!string.chomp("_");
}

JSONValue toJson(const Language language) {
    JSONValue result;
    result["id"] = language.id;
    result["name"] = language.name;
    result["extensions"] = language.extensions.dup;
    result["editorMode"] = language.editorMode;
    result["fileTemplate"] = language.fileTemplate;
    result["isBuiltIn"] = language.isBuiltIn;
    return result;
}

JSONValue toJson(const Snippet snippet) {
    JSONValue result;
    result["id"] = snippet.id;
    result["name"] = snippet.name;
    result["language"] = snippet.language;
    result["prefix"] = snippet.prefix;
    result["text"] = snippet.text;
    result["isBuiltIn"] = snippet.isBuiltIn;
    return result;
}

/// Without the files, which can be large.
JSONValue toSummary(const Template item) {
    JSONValue result;
    result["id"] = item.id;
    result["name"] = item.name;
    result["description"] = item.description;
    result["isBuiltIn"] = item.isBuiltIn;
    return result;
}

JSONValue toJson(const Template item) {
    auto result = toSummary(item);
    result["files"] = JSONValue(item.files);
    return result;
}

JSONValue toJson(const Folder folder) {
    JSONValue result;
    result["path"] = folder.path;
    result["name"] = folder.name;
    result["files"] = JSONValue(folder.files);
    result["versions"] = JSONValue(folder.versions);
    result["times"] = JSONValue(folder.times);
    result["directories"] = folder.directories.dup;
    result["skipped"] = folder.skipped.dup;
    return result;
}

JSONValue toJson(const Protection protection) {
    JSONValue result;
    result["name"] = protection.name;
    result["isActive"] = protection.isActive;
    result["network"] = protection.access.network;
    result["read"] = protection.access.readable.dup;
    result["write"] = protection.access.writable.dup;
    return result;
}

JSONValue toJson(const CompilerStatus status) {
    JSONValue result;
    result["id"] = status.compiler.id;
    result["name"] = status.compiler.name;
    result["language"] = status.compiler.language;
    result["isAvailable"] = status.isAvailable;
    result["details"] = status.details;
    return result;
}

private JSONValue toJson(const CommandResult command) {
    JSONValue result;
    result["exitCode"] = command.exitCode;
    result["output"] = command.output;
    result["isTimeout"] = command.isTimeout;
    result["isTruncated"] = command.isTruncated;
    return result;
}

private JSONValue toJson(const Location location) {
    JSONValue result;
    result["file"] = location.file;
    result["line"] = location.line;
    return result;
}

JSONValue toJson(const BuildResult build) {
    JSONValue result;
    result["action"] = build.action.nameOf;
    result["build"] = toJson(build.build);
    result["program"] = build.hasRun ? toJson(build.program) : JSONValue(null);
    result["diagnostics"] = build.diagnostics.map!((item) {
        auto json = toJson(item.location);
        json["column"] = item.column;
        json["severity"] = item.severity.nameOf;
        json["message"] = item.message;
        return json;
    }).array;
    return result;
}

JSONValue toJson(const Benchmark benchmark) {
    JSONValue result;
    result["compiler"] = benchmark.compiler.id;
    result["build"] = toJson(benchmark.build);
    result["exitCode"] = benchmark.measurement.exitCode;
    result["isTimeout"] = benchmark.measurement.isTimeout;
    result["samples"] = benchmark.measurement.samples.dup;
    result["fastest"] = benchmark.timing.fastest;
    result["median"] = benchmark.timing.median;
    result["mean"] = benchmark.timing.mean;
    result["deviation"] = benchmark.timing.deviation;
    return result;
}

JSONValue toJson(const Profile profile) {
    JSONValue result;
    result["kind"] = profile.kind.nameOf;
    result["build"] = toJson(profile.build);
    result["program"] = profile.hasRun ? toJson(profile.program) : JSONValue(null);
    result["total"] = profile.total;
    result["entries"] = profile.entries.map!((item) {
        auto json = toJson(item.location);
        json["name"] = item.name;
        json["count"] = item.count;
        json["amount"] = item.amount;
        json["share"] = item.share;
        if (profile.kind == ProfileKind.time) json["totalShare"] = item.totalShare;
        else json["type"] = item.type;
        return json;
    }).array;
    return result;
}

private JSONValue toJson(const Variable variable) {
    JSONValue result;
    result["name"] = variable.name;
    result["value"] = variable.value;
    if (variable.fields.length) result["fields"] = variable.fields.map!(item => toJson(item)).array;
    return result;
}

JSONValue toJson(const DebugState state) {
    JSONValue result;
    result["session"] = state.session;
    result["status"] = state.status.nameOf;
    result["reason"] = state.reason;
    result["output"] = state.output;
    result["frames"] = state.frames.map!((item) {
        auto json = toJson(item.location);
        json["name"] = item.name;
        return json;
    }).array;
    result["variables"] = state.variables.map!(item => toJson(item)).array;
    result["watches"] = state.watches.map!((item) {
        auto json = toJson(item);
        json["isMissing"] = item.isMissing;
        json["isChanged"] = item.isChanged;
        return json;
    }).array;
    return result;
}

JSONValue toJson(const Report report) {
    JSONValue result;
    result["modules"] = report.modules.map!((item) {
        JSONValue json;
        json["name"] = item.name;
        json["file"] = item.file;
        json["lines"] = item.lines;
        json["imports"] = item.imports.dup;
        json["externalImports"] = item.externalImports.dup;
        json["importedBy"] = item.importedBy.dup;
        return json;
    }).array;
    result["declarations"] = report.identifiers.map!((item) {
        auto json = toJson(Location(item.file, item.line));
        json["name"] = item.qualifiedName;
        json["module"] = item.moduleName;
        json["kind"] = item.kind.nameOf;
        json["visibility"] = item.visibility.nameOf;
        json["usage"] = item.usage.nameOf;
        json["reason"] = item.reason;
        json["signature"] = item.signature;
        json["documentation"] = item.documentation.text;
        json["references"] = item.references;
        json["testReferences"] = item.testReferences;
        json["isUncertain"] = item.isUncertain;
        json["isLocal"] = item.isLocal;
        json["locations"] = item.locations.map!(location => toJson(location)).array;
        return json;
    }).array;
    result["problems"] = report.problems.map!((item) {
        auto json = toJson(Location(item.file, item.line));
        json["message"] = item.message;
        return json;
    }).array;
    return result;
}
