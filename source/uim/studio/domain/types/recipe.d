module uim.studio.domain.types.recipe;

import std.algorithm : count, startsWith;
import std.json;
import std.regex : ctRegex, matchFirst;
import std.string : lineSplitter, strip;

/// Formats in which dub describes a package.
enum RecipeFormat { json, sdl }

string fileName(RecipeFormat format) @safe pure nothrow @nogc {
    return format == RecipeFormat.json ? "dub.json" : "dub.sdl";
}

/// Path of the recipe that dub uses, or null. Like dub, this prefers JSON.
string recipeFile(const string[string] files) @safe pure {
    foreach (format; [RecipeFormat.json, RecipeFormat.sdl])
        if (format.fileName in files) return format.fileName;
    return null;
}

/// Text value at the top level of the recipe, or null if there is none or the recipe is broken.
string recipeValue(const string[string] files, string key) {
    const file = recipeFile(files);
    if (file is null) return null;
    if (file == RecipeFormat.sdl.fileName) return sdlValue(files[file], key);
    try {
        auto recipe = parseJSON(files[file], 16);
        if (recipe.type != JSONType.object || key !in recipe || recipe[key].type != JSONType.string) return null;
        return recipe[key].str;
    } catch (JSONException) {
        return null; // The user may be editing the file
    }
}

/// Enough of SDLang for simple tags with one text value outside of blocks.
private string sdlValue(string text, string key) {
    long depth;
    foreach (line; text.lineSplitter) {
        const content = line.strip;
        if (content.startsWith("//") || content.startsWith("#") || content.startsWith("--")) continue;
        if (depth <= 0) {
            auto found = content.matchFirst(ctRegex!("^(\\w+)\\s+[\"`]([^\"`]*)[\"`]"));
            if (!found.empty && found[1] == key) return found[2];
        }
        depth += cast(long) content.count('{') - cast(long) content.count('}');
    }
    return null;
}

unittest {
    const sdl = "// name \"no\"\nconfiguration \"x\" {\n    targetType \"executable\"\n}\nname `demo`\ntargetType \"library\"\n";
    assert(recipeValue(["dub.sdl": sdl], "targetType") == "library");
    assert(recipeValue(["dub.sdl": sdl], "name") == "demo");
    assert(recipeValue(["dub.sdl": sdl, "dub.json": `{"name":"json"}`], "name") == "json");
    foreach (broken; ["", "[]", `{"name":1}`]) assert(recipeValue(["dub.json": broken], "name") is null);
    assert(recipeFile(["x": ""]) is null);
}
