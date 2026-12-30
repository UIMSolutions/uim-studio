module uim.studio.persistence.repositories.memory;

import uim.studio.domain.entities.language;
import uim.studio.domain.types.workspace;
import uim.studio.ports.repositories.languages;
import uim.studio.ports.repositories.snapshots;

/// Snapshots that are lost when the server stops.
final class MemorySnapshots : SnapshotStore {
    private string[string] items;

    bool insert(WorkspaceId id, string data) {
        if (id.value in items) return false;
        items[id.value] = data;
        return true;
    }

    string lookup(WorkspaceId id) { return items.get(id.value, null); }

    string[] names() { return items.keys; }
}

/// Languages that are lost when the server stops.
final class MemoryLanguages : LanguageStore {
    private Language[string] items;

    Language[] list() { return items.values; }

    void save(Language language) { items[language.id] = language; }

    bool remove(string id) { return items.remove(id); }
}
