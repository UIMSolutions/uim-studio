module uim.studio.application.usecases.managelanguages;

import std.algorithm : canFind, sort;
import std.exception : enforce;
import uim.studio.application.dtos.project;
import uim.studio.domain.entities.language;
import uim.studio.domain.exceptions.errors;
import uim.studio.ports.repositories.languages;

/// A language from the point of view of one project.
struct ProjectLanguage {
    Language language;
    bool isEnabled;
    size_t files;
}

/// Manages the languages and shows which of them a project uses.
final class ManageLanguages {
    enum maxLanguages = 100;
    private LanguageStore store;

    this(LanguageStore store) { this.store = store; }

    /// Built-in languages first, then the others by name.
    Language[] list() {
        auto added = store.list();
        added.sort!((a, b) => a.name < b.name);
        return builtInLanguages ~ added;
    }

    Language get(string id) {
        foreach (language; list) if (language.id == id) return language;
        throw new NotFoundException("Die Sprache " ~ id ~ " gibt es nicht.");
    }

    void create(Language language) {
        const languages = list;
        enforce!ValidationException(languages.length < maxLanguages, "Es gibt bereits zu viele Sprachen.");
        foreach (other; languages)
            enforce!ConflictException(other.id != language.id, "Die Kennung " ~ language.id ~ " ist vergeben.");
        save(language, languages);
    }

    void update(Language language) {
        enforce!ConflictException(!get(language.id).isBuiltIn, "Mitgelieferte Sprachen sind nicht änderbar.");
        save(language, list);
    }

    void remove(string id) {
        enforce!ConflictException(!get(id).isBuiltIn, "Mitgelieferte Sprachen sind nicht löschbar.");
        store.remove(id);
    }

    private void save(Language language, const Language[] others) {
        language.isBuiltIn = false;
        language.validate();
        foreach (other; others)
            if (other.id != language.id)
                foreach (extension; language.extensions)
                    enforce!ConflictException(!other.extensions.canFind(extension),
                        "Die Dateiendung " ~ extension ~ " gehört bereits zu " ~ other.name ~ ".");
        store.save(language);
    }

    /// All languages. Without an explicit choice, a project uses the languages of its files.
    ProjectLanguage[] forProject(Project project) {
        const chosen = project.languages;
        ProjectLanguage[] result;
        foreach (language; list) {
            const files = project.filesWith(language.extensions).length;
            result ~= ProjectLanguage(language, chosen is null ? files > 0 : chosen.canFind(language.id), files);
        }
        return result;
    }
}

unittest {
    import std.exception : assertThrown;
    import uim.studio.persistence.repositories.memory : MemoryLanguages;

    auto languages = new ManageLanguages(new MemoryLanguages);
    const count = languages.list.length;
    languages.create(Language("c", "C", ["c"]));
    assertThrown!ConflictException(languages.create(Language("c", "C", ["h"])));
    assertThrown!ConflictException(languages.create(Language("other", "Other", ["d"])));
    languages.update(Language("c", "C", ["c", "h"]));
    assert(languages.get("c").extensions == ["c", "h"] && languages.list.length == count + 1);
    assertThrown!ConflictException(languages.update(Language("d", "D", ["d"])));
    assertThrown!ConflictException(languages.remove("json"));
    assertThrown!NotFoundException(languages.update(Language("x", "X", ["x"])));

    auto project = Project("demo", ["source/app.d": "", "dub.json": "{}"]);
    foreach (item; languages.forProject(project))
        assert(item.isEnabled == (item.language.id == "d" || item.language.id == "json"));
    project.files[projectFile] = `{"languages":["c"]}`;
    foreach (item; languages.forProject(project)) assert(item.isEnabled == (item.language.id == "c"));

    languages.remove("c");
    assertThrown!NotFoundException(languages.remove("c"));
}
