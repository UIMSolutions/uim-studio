module uim.studio.application.dtos.project;

import std.algorithm : canFind, endsWith;
import std.exception : enforce;
import std.json;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.recipe;
import uim.studio.domain.types.workspace;

/// Project settings that travel with the files, for example in ZIP archives and snapshots.
enum projectFile = "uim-studio.json";

bool validFiles(string data) {
    if (data.length > maxBytes) return false;
    try {
        string[string] files;
        foreach (path, file; parseJSON(data, 3).object) {
            if (file.type != JSONType.string) return false;
            files[path] = file.str;
        }
        return validFileSet(files);
    } catch (JSONException e) { return false; }
}

/// Files of a project as sent by a client.
struct Project {
    string name;
    string[string] files;

    /// Params:
    ///   name = project name
    ///   data = JSON object with paths and contents
    static Project parse(string name, string data) {
        enforce!ValidationException(validName(name), "Ungültiger Projektname.");
        enforce!ValidationException(validFiles(data),
            "Ungültige Projektdateien. Erlaubt sind 256 Dateien und 1 MiB mit dub.json oder dub.sdl und source/app.d.");
        Project result;
        result.name = name;
        foreach (path, file; parseJSON(data, 3).object) result.files[path] = file.str;
        return result;
    }

    /// Paths with one of the extensions, sorted.
    string[] filesWith(const string[] extensions) const {
        import std.algorithm : any, sort;

        string[] result;
        foreach (path; files.byKey)
            if (extensions.any!(extension => path.endsWith("." ~ extension))) result ~= path;
        result.sort();
        return result;
    }

    /// Ids of the languages chosen for the project, or null if there is no choice.
    string[] languages() const {
        try {
            string[] result = [];
            auto settings = parseJSON(files.get(projectFile, "{}"), 4);
            if (settings.type != JSONType.object || "languages" !in settings) return null;
            foreach (item; settings["languages"].array)
                if (validName(item.str) && !result.canFind(item.str)) result ~= item.str;
            return result.length ? result : null;
        } catch (JSONException) {
            return null; // The user may be editing the file
        }
    }

    /// Whether other packages can use the public names.
    bool isLibrary() const {
        return ["library", "staticLibrary", "dynamicLibrary", "sourceLibrary"]
            .canFind(recipeValue(files, "targetType"));
    }
}

unittest {
    assert(validFiles(`{"dub.json":"{}","source/app.d":"void main(){}"}`));
    foreach (bad; ["", "[]", "{}", "null", `{"dub.json":1,"source/app.d":""}`,
        `{"dub.json":"","source/app.d":"","../x":""}`,
        `{"dub.json":"","source/app.d":"","source":""}`])
        assert(!validFiles(bad));
}

unittest {
    auto project = Project("demo", ["dub.json": `{"targetType":"library"}`, "source/app.d": "", "a.di": "",
        projectFile: `{"languages":["d","c","d","../x"]}`]);
    assert(project.isLibrary && project.languages == ["d", "c"]);
    assert(project.filesWith(["d", "di"]) == ["a.di", "source/app.d"]);
    foreach (broken; ["", "[]", `{"languages":3}`, `{"languages":[1]}`]) {
        project.files[projectFile] = broken;
        assert(project.languages is null);
    }
}
