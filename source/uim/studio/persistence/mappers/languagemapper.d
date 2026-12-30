module uim.studio.persistence.mappers.languagemapper;

import std.algorithm : map;
import std.array : array;
import std.json;
import uim.studio.domain.entities.language;

string toRecord(const Language language) {
    return JSONValue([
        "id": JSONValue(language.id),
        "name": JSONValue(language.name),
        "extensions": JSONValue(language.extensions.dup),
        "editorMode": JSONValue(language.editorMode),
        "fileTemplate": JSONValue(language.fileTemplate)
    ]).toPrettyString;
}

/// Throws: JSONException if the record is damaged
Language fromRecord(string record) {
    auto json = parseJSON(record, 4);
    return Language(json["id"].str, json["name"].str, json["extensions"].array.map!(item => item.str).array,
        json["editorMode"].str, json["fileTemplate"].str);
}

unittest {
    const language = Language("c", "C \"99\"", ["c", "h"], "", "// {module}\n");
    assert(fromRecord(toRecord(language)) == language);
}
