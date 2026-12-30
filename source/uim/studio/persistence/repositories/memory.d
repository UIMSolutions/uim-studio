module uim.studio.persistence.repositories.memory;

import uim.studio.domain.entities.language;
import uim.studio.domain.entities.snippet;
import uim.studio.domain.entities.template_;
import uim.studio.domain.types.workspace;
import uim.studio.ports.repositories.items;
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

/// Items that are lost when the server stops.
final class MemoryItems(T) : ItemStore!T {
    private T[string] items;

    T[] list() { return items.values; }

    bool find(string id, out T item) {
        if (auto found = id in items) {
            item = *found;
            return true;
        }
        return false;
    }

    void save(T item) { items[item.id] = item; }

    bool remove(string id) { return items.remove(id); }
}

alias MemoryLanguages = MemoryItems!Language;
alias MemorySnippets = MemoryItems!Snippet;
alias MemoryTemplates = MemoryItems!Template;
