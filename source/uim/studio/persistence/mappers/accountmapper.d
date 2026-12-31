module uim.studio.persistence.mappers.accountmapper;

import std.algorithm : map;
import std.array : array;
import std.conv : to;
import std.json;
import uim.studio.domain.entities.account;
import uim.studio.domain.entities.sharedproject;
import uim.studio.domain.types.identity;

string toRecord(const Tenant item) {
    JSONValue json = ["id": item.id, "name": item.name];
    json["isDisabled"] = item.isDisabled;
    return json.toPrettyString;
}

Tenant tenantOf(string record) {
    auto json = parseJSON(record, 2);
    return Tenant(json["id"].str, json["name"].str, json["isDisabled"].boolean);
}

string toRecord(const User item) {
    JSONValue json = ["id": item.id, "name": item.name, "passwordHash": item.passwordHash, "role": item.role.to!string];
    json["isDisabled"] = item.isDisabled;
    return json.toPrettyString;
}

User userOf(string record) {
    auto json = parseJSON(record, 2);
    return User(json["id"].str, json["name"].str, json["passwordHash"].str, json["role"].str.to!Role,
        json["isDisabled"].boolean);
}

string toRecord(const Group item) {
    JSONValue json = ["id": item.id, "name": item.name];
    json["members"] = item.members.dup;
    return json.toPrettyString;
}

Group groupOf(string record) {
    auto json = parseJSON(record, 3);
    return Group(json["id"].str, json["name"].str, json["members"].array.map!(item => item.str).array);
}

string toRecord(const Credential item) {
    return JSONValue(["id": item.id, "login": item.login, "secret": item.secret]).toPrettyString;
}

Credential credentialOf(string record) {
    auto json = parseJSON(record, 2);
    return Credential(json["id"].str, json["login"].str, json["secret"].str);
}

string toRecord(const SharedProject item) {
    JSONValue json = ["id": item.id, "name": item.name, "owner": item.owner, "editor": item.editor];
    json["revision"] = item.revision;
    json["members"] = item.members.map!((member) {
        JSONValue result = ["id": member.id, "right": member.right.to!string];
        result["isGroup"] = member.isGroup;
        return result;
    }).array;
    return json.toPrettyString;
}

SharedProject projectOf(string record) {
    auto json = parseJSON(record, 4);
    return SharedProject(json["id"].str, json["name"].str, json["owner"].str,
        json["members"].array.map!(item => ProjectMember(item["isGroup"].boolean, item["id"].str,
            item["right"].str.to!ProjectRight)).array, json["revision"].get!ulong, json["editor"].str);
}

string toRecord(const ProjectContent item) {
    JSONValue json = ["id": item.id];
    json["files"] = JSONValue(item.files);
    json["times"] = JSONValue(item.times);
    return json.toString;
}

ProjectContent contentOf(string record) {
    auto json = parseJSON(record, 3);
    string[string] files;
    foreach (path, content; json["files"].object) files[path] = content.str;
    long[string] times;
    // Missing in projects of older versions
    if ("times" in json) foreach (path, time; json["times"].object) times[path] = time.get!long;
    return ProjectContent(json["id"].str, files, times);
}

unittest {
    const user = User("ada", "Ada \"L\"", "x", Role.admin, true);
    assert(userOf(toRecord(user)) == user && tenantOf(toRecord(Tenant("a", "Ä"))) == Tenant("a", "Ä"));
    assert(groupOf(toRecord(Group("a", "A", ["b"]))) == Group("a", "A", ["b"]) && groupOf(toRecord(Group("a", "A"))).members.length == 0);
    const project = SharedProject("p", "p", "ada", [ProjectMember(true, "team", ProjectRight.write)], 3, "bob");
    assert(projectOf(toRecord(project)) == project);
    auto content = ProjectContent("p", ["a.d": "x\n"], ["a.d": 1_700_000_000_000]);
    assert(contentOf(`{"id":"p","files":{"a.d":""}}`).times.length == 0);
    assert(contentOf(toRecord(content)) == content && credentialOf(toRecord(Credential("a", "b", "c"))) == Credential("a", "b", "c"));
}
