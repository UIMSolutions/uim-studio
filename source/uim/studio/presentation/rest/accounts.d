module uim.studio.presentation.rest.accounts;

import std.algorithm : map;
import std.array : array;
import std.conv : ConvException, to;
import std.json;
import uim.studio.application.usecases.manageprojects;
import uim.studio.domain.entities.account;
import uim.studio.domain.entities.sharedproject;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.identity;
import uim.studio.domain.types.repository;
import mapper = uim.studio.presentation.rest.mapper;

/// Also for all other objects
alias toJson = mapper.toJson;

/// JSON for accounts, shared projects and repositories. Password hashes and tokens never appear in it.

JSONValue toJson(const Tenant item) {
    JSONValue result = ["id": item.id, "name": item.name];
    result["isDisabled"] = item.isDisabled;
    return result;
}

JSONValue toJson(const User item) {
    JSONValue result = ["id": item.id, "name": item.name, "role": item.role.to!string];
    result["isDisabled"] = item.isDisabled;
    return result;
}

JSONValue toJson(const Group item) {
    JSONValue result = ["id": item.id, "name": item.name];
    result["members"] = item.members.dup;
    return result;
}

JSONValue toJson(const ProjectView view) {
    auto result = view.folder.files.length ? toJson(view.folder) : JSONValue(["name": view.project.name]);
    result["id"] = view.project.id;
    result["owner"] = view.project.owner;
    result["editor"] = view.project.editor;
    result["revision"] = view.project.revision;
    result["right"] = view.right.to!string;
    result["members"] = view.project.members.map!((item) {
        JSONValue member = ["id": item.id, "right": item.right.to!string];
        member["isGroup"] = item.isGroup;
        return member;
    }).array;
    return result;
}

JSONValue toJson(const Repository item) {
    JSONValue result = ["repository": item.name, "branch": item.branch, "description": item.description];
    result["isPrivate"] = item.isPrivate;
    result["canWrite"] = item.canWrite;
    return result;
}

JSONValue toJson(const RepositoryContent content) {
    auto result = toJson(content.repository);
    result["commit"] = content.commit;
    // Without files, the caller already has the latest commit
    if (content.folder.path.length) foreach (key, value; toJson(content.folder).object) result[key] = value;
    return result;
}

private string text(JSONValue json, string key) { return key in json ? json[key].str : ""; }

private bool flag(JSONValue json, string key) { return key in json ? json[key].boolean : false; }

Tenant tenantOf(JSONValue json, string id) { return Tenant(id, text(json, "name"), flag(json, "isDisabled")); }

User userOf(JSONValue json, string id) {
    return User(id, text(json, "name"), null, parseRole(text(json, "role")), flag(json, "isDisabled"));
}

Group groupOf(JSONValue json, string id) {
    return Group(id, text(json, "name"), "members" in json ? json["members"].array.map!(item => item.str).array : null);
}

ProjectMember[] membersOf(JSONValue json) {
    return json["members"].array.map!(item =>
        ProjectMember(flag(item, "isGroup"), text(item, "id"), parseRight(text(item, "right")))).array;
}

Role parseRole(string text) {
    try return text.length ? text.to!Role : Role.member;
    catch (ConvException) throw new ValidationException("Unbekannte Rolle.");
}

ProjectRight parseRight(string text) {
    try return text.to!ProjectRight;
    catch (ConvException) throw new ValidationException("Unbekanntes Recht.");
}
