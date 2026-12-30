module uim.studio.ports.repositories.items;

import uim.studio.domain.entities.language;
import uim.studio.domain.entities.snippet;
import uim.studio.domain.entities.template_;

/// Driven port: entities with an id that the user has added.
interface ItemStore(T) {
    T[] list();
    /// Returns false if there is no such item.
    bool find(string id, out T item);
    /// Add or replace an item.
    void save(T item);
    /// Returns false if there is no such item.
    bool remove(string id);
}

alias LanguageStore = ItemStore!Language;
alias SnippetStore = ItemStore!Snippet;
alias TemplateStore = ItemStore!Template;
