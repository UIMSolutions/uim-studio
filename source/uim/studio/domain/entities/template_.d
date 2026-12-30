module uim.studio.domain.entities.template_;

import std.algorithm : all;
import std.array : replace;
import std.ascii : isControl;
import std.exception : enforce;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.workspace : validFileSet, validName;

@safe:

/// Files from which new projects are created. In their contents, `{{name}}` stands for the
/// name of the project and `{{module}}` for the same name as a D identifier.
struct Template {
    string id;
    string name;
    string description;
    string[string] files;
    bool isBuiltIn;

    void validate() const {
        enforce!ValidationException(validName(id),
            "Die Kennung braucht 1 bis 32 Kleinbuchstaben, Ziffern oder Bindestriche.");
        enforce!ValidationException(name.length && name.length <= 60 && name.all!(c => !isControl(c)),
            "Der Name braucht 1 bis 60 Zeichen.");
        enforce!ValidationException(description.length <= 500, "Die Beschreibung ist länger als 500 Zeichen.");
        enforce!ValidationException(validFileSet(files), "Ungültige Dateien. Erlaubt sind 256 Dateien und 1 MiB "
            ~ "mit dub.json oder dub.sdl und source/app.d.");
    }

    /// Files of a new project.
    string[string] instantiate(string project) const pure {
        string[string] result;
        foreach (path, content; files)
            result[path] = content.replace("{{name}}", project).replace("{{module}}", project.replace("-", "_"));
        return result;
    }
}

/// Templates that always exist and cannot be changed.
Template[] builtInTemplates() pure {
    return [
        Template("console", "Konsolenprogramm", "Ein Modul mit main.", [
            "dub.json": recipe, "README.md": readme, "source/app.d": consoleApp], true),
        Template("layered", "Programm mit Schichten",
            "Domäne, Anwendungsfall, Port und Adapter in getrennten Modulen, mit Test.", [
            "dub.json": recipe,
            "README.md": readme ~ layers,
            "source/app.d": layeredApp,
            "source/domain/person.d": person,
            "source/ports/people.d": people,
            "source/application/greet.d": greet,
            "source/infrastructure/memory.d": memory
        ], true)
    ];
}

private enum recipe = `{
    "name": "{{name}}",
    "targetType": "executable",
    "sourcePaths": ["source"]
}
`;

private enum readme = "# {{name}}

Nach dem Entpacken mit DUB und einem D-Compiler:

```sh
dub test
dub run
```
";

private enum layers = "
## Schichten

- domain: Regeln ohne Ein- und Ausgabe
- ports: Schnittstellen nach außen
- application: Anwendungsfälle
- infrastructure: Umsetzung der Schnittstellen
";

private enum consoleApp = `module app;

import std.stdio;

void main()
{
    writeln("Hallo UIM!");
}
`;

private enum layeredApp = `module app;

import std.stdio : writeln;
import application.greet : Greet;
import domain.person : Person;
import infrastructure.memory : MemoryPeople;

void main()
{
    auto greet = new Greet(new MemoryPeople([Person("UIM")]));
    foreach (line; greet.execute())
        writeln(line);
}
`;

private enum person = `module domain.person;

/// Eine Person, die begrüßt werden kann.
struct Person
{
    string name;

    bool isValid() const @safe
    {
        return name.length > 0;
    }
}
`;

private enum people = `module ports.people;

import domain.person : Person;

/// Zugriff auf gespeicherte Personen.
interface People
{
    Person[] list();
}
`;

private enum greet = `module application.greet;

import domain.person : Person;
import ports.people : People;

/// Begrüßt alle gültigen Personen.
final class Greet
{
    private People people;

    this(People people)
    {
        this.people = people;
    }

    string[] execute()
    {
        string[] result;
        foreach (person; people.list())
            if (person.isValid)
                result ~= "Hallo " ~ person.name ~ "!";
        return result;
    }
}

unittest
{
    import infrastructure.memory : MemoryPeople;

    auto greet = new Greet(new MemoryPeople([Person("Ada"), Person("")]));
    assert(greet.execute() == ["Hallo Ada!"]);
}
`;

private enum memory = `module infrastructure.memory;

import domain.person : Person;
import ports.people : People;

/// Personen im Arbeitsspeicher.
final class MemoryPeople : People
{
    private Person[] people;

    this(Person[] people)
    {
        this.people = people;
    }

    Person[] list()
    {
        return people;
    }
}
`;

unittest {
    import std.algorithm : canFind;
    import std.exception : assertThrown;

    foreach (item; builtInTemplates) {
        item.validate();
        foreach (content; item.instantiate("my-app")) assert(!content.canFind("{{"));
    }
    auto files = ["dub.sdl": "name \"{{name}}\"", "source/app.d": "module {{module}};"];
    assert(Template("a", "A", "", files).instantiate("my-app")
        == ["dub.sdl": "name \"my-app\"", "source/app.d": "module my_app;"]);
    assertThrown!ValidationException(Template("a", "A", "", ["source/app.d": ""]).validate());
}
