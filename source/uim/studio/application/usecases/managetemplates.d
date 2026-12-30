module uim.studio.application.usecases.managetemplates;

import std.algorithm : canFind, sort;
import std.exception : enforce;
import std.regex : matchFirst, regex;
import uim.studio.application.dtos.project;
import uim.studio.domain.entities.template_;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.recipe;
import uim.studio.domain.types.workspace : validName;
import uim.studio.ports.repositories.items;

/// Manages project templates and creates projects from them.
final class ManageTemplates {
    enum maxTemplates = 100;
    private TemplateStore store;

    this(TemplateStore store) { this.store = store; }

    /// Built-in templates first, then the others by name.
    Template[] list() {
        auto added = store.list();
        added.sort!((a, b) => a.name < b.name);
        return builtInTemplates ~ added;
    }

    Template get(string id) {
        foreach (item; list) if (item.id == id) return item;
        throw new NotFoundException("Die Vorlage " ~ id ~ " gibt es nicht.");
    }

    void create(Template item) {
        const templates = list;
        enforce!ValidationException(templates.length < maxTemplates, "Es gibt bereits zu viele Vorlagen.");
        enforce!ConflictException(!templates.canFind!(other => other.id == item.id),
            "Die Kennung " ~ item.id ~ " ist vergeben.");
        save(item);
    }

    void update(Template item) {
        enforce!ConflictException(!get(item.id).isBuiltIn, "Mitgelieferte Vorlagen sind nicht änderbar.");
        save(item);
    }

    void remove(string id) {
        enforce!ConflictException(!get(id).isBuiltIn, "Mitgelieferte Vorlagen sind nicht löschbar.");
        store.remove(id);
    }

    /// Files of a new project.
    string[string] instantiate(string id, string project) {
        enforce!ValidationException(validName(project), "Ungültiger Projektname.");
        return get(id).instantiate(project);
    }

    /// Files of a project for use in a template. The name in the recipe becomes a placeholder.
    static string[string] filesOf(Project project) {
        auto result = project.files.dup;
        const file = recipeFile(result);
        if (file is null || recipeValue(result, "name") != project.name) return result;
        // Valid project names have no characters with a special meaning
        const pattern = file == RecipeFormat.json.fileName ? `"name"\s*:\s*"` ~ project.name ~ `"`
            : "^\\s*name\\s+[\"`]" ~ project.name ~ "[\"`]";
        auto found = result[file].matchFirst(regex(pattern, "m"));
        if (!found.empty)
            result[file] = found.pre ~ found.hit[0 .. $ - project.name.length - 1] ~ "{{name}}" ~ found.hit[$ - 1 .. $]
                ~ found.post;
        return result;
    }

    private void save(Template item) {
        item.isBuiltIn = false;
        item.validate();
        store.save(item);
    }
}

unittest {
    import std.exception : assertThrown;
    import uim.studio.persistence.repositories.memory : MemoryTemplates;

    auto templates = new ManageTemplates(new MemoryTemplates);
    foreach (recipe; [["dub.json", `{"targetType":"library","name" : "my-app"}`],
        ["dub.sdl", "targetType \"library\"\nname \"my-app\"\n"]]) {
        const project = Project("my-app", [recipe[0]: recipe[1], "source/app.d": "my-app"]);
        auto files = ManageTemplates.filesOf(project);
        assert(files[recipe[0]].canFind("{{name}}") && files["source/app.d"] == "my-app");
        templates.create(Template("mine", "Mine", "", files));
        assert(templates.instantiate("mine", "my-app") == project.files);
        assert(recipeValue(templates.instantiate("mine", "other"), "name") == "other");
        assertThrown!ConflictException(templates.create(Template("mine", "Mine", "", files)));
        templates.update(Template("mine", "New", "", files));
        assert(templates.get("mine").name == "New");
        assertThrown!ValidationException(templates.instantiate("mine", "../x"));
        templates.remove("mine");
    }
    assertThrown!NotFoundException(templates.instantiate("mine", "x"));
    assertThrown!ConflictException(templates.remove("console"));
}
