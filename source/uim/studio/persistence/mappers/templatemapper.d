module uim.studio.persistence.mappers.templatemapper;

import std.json;
import uim.studio.domain.entities.template_;

string toRecord(const Template item) {
    JSONValue result;
    result["id"] = item.id;
    result["name"] = item.name;
    result["description"] = item.description;
    result["files"] = JSONValue(item.files);
    return result.toPrettyString;
}

/// Throws: JSONException if the record is damaged
Template fromRecord(string record) {
    auto json = parseJSON(record, 3);
    string[string] files;
    foreach (path, content; json["files"].object) files[path] = content.str;
    return Template(json["id"].str, json["name"].str, json["description"].str, files);
}

unittest {
    const item = Template("a", "A", "Ä", ["dub.json": "{\"name\":\"{{name}}\"}\n", "source/app.d": ""]);
    assert(fromRecord(toRecord(item)) == item);
}
