module uim.studio.persistence.mappers.snippetmapper;

import std.json;
import uim.studio.domain.entities.snippet;

string toRecord(const Snippet snippet) {
    return JSONValue([
        "id": snippet.id,
        "name": snippet.name,
        "language": snippet.language,
        "prefix": snippet.prefix,
        "text": snippet.text
    ]).toPrettyString;
}

/// Throws: JSONException if the record is damaged
Snippet fromRecord(string record) {
    auto json = parseJSON(record, 2);
    return Snippet(json["id"].str, json["name"].str, json["language"].str, json["prefix"].str, json["text"].str);
}

unittest {
    const snippet = Snippet("a", "Ä \"a\"", "d", "a", "x(${1:y});\n");
    assert(fromRecord(toRecord(snippet)) == snippet);
}
