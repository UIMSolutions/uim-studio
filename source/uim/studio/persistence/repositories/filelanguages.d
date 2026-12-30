module uim.studio.persistence.repositories.filelanguages;

import std.file;
import std.path : baseName, buildPath, stripExtension;
import std.string : endsWith;
import std.uuid : randomUUID;
import vibe.core.log : logWarn;
import uim.studio.domain.entities.language;
import uim.studio.domain.types.workspace : validName;
import uim.studio.persistence.mappers.languagemapper;
import uim.studio.ports.repositories.languages;

/// One JSON file per language.
final class FileLanguages : LanguageStore {
    private string root;

    this(string directory) {
        root = directory;
        mkdirRecurse(root);
    }

    Language[] list() {
        Language[] result;
        foreach (entry; dirEntries(root, SpanMode.shallow)) {
            const file = baseName(entry.name);
            if (entry.isSymlink || !entry.isFile || !file.endsWith(".json")) continue;
            try {
                auto language = fromRecord(readText(entry.name));
                language.validate();
                if (language.id != file.stripExtension) throw new Exception("id does not match the file name");
                result ~= language;
            } catch (Exception error) {
                // One damaged file must not hide the other languages
                logWarn("Ignoring language %s: %s", file, error.msg);
            }
        }
        return result;
    }

    void save(Language language) {
        language.validate();
        const temporary = buildPath(root, randomUUID().toString ~ ".tmp");
        scope(failure) if (exists(temporary)) std.file.remove(temporary);
        write(temporary, toRecord(language));
        rename(temporary, path(language.id));
    }

    bool remove(string id) {
        if (!validName(id) || !exists(path(id))) return false;
        std.file.remove(path(id));
        return true;
    }

    private string path(string id) {
        return buildPath(root, id ~ ".json");
    }
}

unittest {
    const root = buildPath(tempDir(), randomUUID().toString);
    scope(exit) rmdirRecurse(root);
    auto store = new FileLanguages(root);
    store.save(Language("c", "C", ["c"]));
    store.save(Language("c", "C", ["c", "h"]));
    write(buildPath(root, "broken.json"), "{");
    assert(store.list() == [Language("c", "C", ["c", "h"])]);
    assert(!store.remove("../c") && store.remove("c") && !store.remove("c"));
}
