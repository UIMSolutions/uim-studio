module uim.studio.ports.repositories.languages;

import uim.studio.domain.entities.language;

/// Driven port: languages that the user has added.
interface LanguageStore {
    Language[] list();
    /// Add or replace a language.
    void save(Language language);
    /// Returns false if there is no such language.
    bool remove(string id);
}
