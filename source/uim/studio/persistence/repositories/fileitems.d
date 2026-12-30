module uim.studio.persistence.repositories.fileitems;

import std.file;
import std.path : baseName, buildPath, stripExtension;
import std.string : endsWith;
import std.uuid : randomUUID;
import vibe.core.log : logWarn;
import uim.studio.domain.entities.language;
import uim.studio.domain.entities.snippet;
import uim.studio.domain.entities.template_;
import uim.studio.domain.types.workspace : validName;
import languages = uim.studio.persistence.mappers.languagemapper;
import snippets = uim.studio.persistence.mappers.snippetmapper;
import templates = uim.studio.persistence.mappers.templatemapper;
import uim.studio.ports.repositories.items;

alias FileLanguages = FileItems!(Language, languages.toRecord, languages.fromRecord);
alias FileSnippets = FileItems!(Snippet, snippets.toRecord, snippets.fromRecord);
alias FileTemplates = FileItems!(Template, templates.toRecord, templates.fromRecord);

/// One JSON file per item.
final class FileItems(T, alias toRecord, alias fromRecord) : ItemStore!T {
    private string root;

    this(string directory) {
        root = directory;
        mkdirRecurse(root);
    }

    T[] list() {
        T[] result;
        foreach (entry; dirEntries(root, SpanMode.shallow)) {
            const file = baseName(entry.name);
            if (entry.isSymlink || !entry.isFile || !file.endsWith(".json")) continue;
            try {
                auto item = fromRecord(readText(entry.name));
                item.validate();
                if (item.id != file.stripExtension) throw new Exception("id does not match the file name");
                result ~= item;
            } catch (Exception error) {
                // One damaged file must not hide the others
                logWarn("Ignoring %s: %s", entry.name, error.msg);
            }
        }
        return result;
    }

    void save(T item) {
        item.validate();
        const temporary = buildPath(root, randomUUID().toString ~ ".tmp");
        scope(failure) if (exists(temporary)) std.file.remove(temporary);
        write(temporary, toRecord(item));
        rename(temporary, path(item.id));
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
