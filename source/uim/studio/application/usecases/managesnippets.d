module uim.studio.application.usecases.managesnippets;

import std.algorithm : canFind, sort;
import std.exception : enforce;
import uim.studio.application.usecases.managelanguages;
import uim.studio.domain.entities.snippet;
import uim.studio.domain.exceptions.errors;
import uim.studio.ports.repositories.items;

/// Manages the code snippets of the editor.
final class ManageSnippets {
    enum maxSnippets = 500;
    private SnippetStore store;
    private ManageLanguages languages;

    this(SnippetStore store, ManageLanguages languages) {
        this.store = store;
        this.languages = languages;
    }

    /// Built-in snippets first, then the others by name.
    Snippet[] list() {
        auto added = store.list();
        added.sort!((a, b) => a.name < b.name);
        return builtInSnippets ~ added;
    }

    Snippet get(string id) {
        foreach (snippet; list) if (snippet.id == id) return snippet;
        throw new NotFoundException("Das Snippet " ~ id ~ " gibt es nicht.");
    }

    void create(Snippet snippet) {
        const snippets = list;
        enforce!ValidationException(snippets.length < maxSnippets, "Es gibt bereits zu viele Snippets.");
        enforce!ConflictException(!snippets.canFind!(other => other.id == snippet.id),
            "Die Kennung " ~ snippet.id ~ " ist vergeben.");
        save(snippet, snippets);
    }

    void update(Snippet snippet) {
        enforce!ConflictException(!get(snippet.id).isBuiltIn, "Mitgelieferte Snippets sind nicht änderbar.");
        save(snippet, list);
    }

    void remove(string id) {
        enforce!ConflictException(!get(id).isBuiltIn, "Mitgelieferte Snippets sind nicht löschbar.");
        store.remove(id);
    }

    private void save(Snippet snippet, const Snippet[] others) {
        snippet.isBuiltIn = false;
        snippet.validate();
        enforce!ValidationException(!snippet.language.length
            || languages.list.canFind!(language => language.id == snippet.language),
            "Die Sprache " ~ snippet.language ~ " gibt es nicht.");
        foreach (other; others)
            enforce!ConflictException(other.id == snippet.id || other.prefix != snippet.prefix
                || other.language != snippet.language,
                "Das Kürzel " ~ snippet.prefix ~ " gehört bereits zu " ~ other.name ~ ".");
        store.save(snippet);
    }
}

unittest {
    import std.exception : assertThrown;
    import uim.studio.persistence.repositories.memory : MemoryLanguages, MemorySnippets;

    auto snippets = new ManageSnippets(new MemorySnippets, new ManageLanguages(new MemoryLanguages));
    const count = snippets.list.length;
    snippets.create(Snippet("log", "Log", "d", "log", "x"));
    assertThrown!ConflictException(snippets.create(Snippet("log", "Log", "d", "other", "x")));
    assertThrown!ConflictException(snippets.create(Snippet("log-2", "Log", "d", "log", "x")));
    assertThrown!ValidationException(snippets.create(Snippet("log-2", "Log", "zig", "log", "x")));
    snippets.create(Snippet("log-2", "Log", "", "log", "x"));
    snippets.update(Snippet("log", "Log", "d", "log", "y"));
    assert(snippets.get("log").text == "y" && snippets.list.length == count + 2);
    assertThrown!ConflictException(snippets.remove("d-main"));
    snippets.remove("log");
    assertThrown!NotFoundException(snippets.remove("log"));
}
