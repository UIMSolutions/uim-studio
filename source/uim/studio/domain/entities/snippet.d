module uim.studio.domain.entities.snippet;

import std.algorithm : all;
import std.ascii : isAlpha, isAlphaNum, isControl;
import std.exception : enforce;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.workspace : validName;

@safe:

/// A piece of code that the editor inserts. In the body, `${1:text}` marks a place to
/// fill in, equal numbers are edited together, and `${0}` is the final cursor position.
struct Snippet {
    string id;
    string name;
    string language;    /// Id of a language, or empty for all
    string prefix;      /// Word that the tab key replaces with the body
    string text;
    bool isBuiltIn;

    /// Check the rules that do not depend on other objects.
    void validate() const {
        enforce!ValidationException(validName(id),
            "Die Kennung braucht 1 bis 32 Kleinbuchstaben, Ziffern oder Bindestriche.");
        enforce!ValidationException(name.length && name.length <= 60 && name.all!(c => !isControl(c)),
            "Der Name braucht 1 bis 60 Zeichen.");
        enforce!ValidationException(!language.length || validName(language), "Die Sprache ist ungültig.");
        enforce!ValidationException(prefix.length && prefix.length <= 32 && isAlpha(prefix[0])
            && prefix.all!(c => isAlphaNum(c) || c == '_'),
            "Das Kürzel braucht 1 bis 32 Buchstaben, Ziffern oder Unterstriche und beginnt mit einem Buchstaben.");
        enforce!ValidationException(text.length && text.length <= 65_536, "Der Code braucht 1 Byte bis 64 KiB.");
    }
}

/// Snippets that always exist and cannot be changed.
Snippet[] builtInSnippets() pure {
    return [
        Snippet("d-main", "Einstiegspunkt", "d", "main",
            "void main(string[] args)\n{\n    ${0}\n}\n", true),
        Snippet("d-class", "Klasse mit Konstruktor", "d", "cls",
            "final class ${1:Name}\n{\n    private ${2:string} ${3:value};\n\n    this(${2} ${3})\n    {\n"
            ~ "        this.${3} = ${3};\n    }\n}\n", true),
        Snippet("d-interface", "Schnittstelle", "d", "iface",
            "/// ${2:Beschreibung}\ninterface ${1:Name}\n{\n    ${0}\n}\n", true),
        Snippet("d-struct", "Struktur", "d", "st", "struct ${1:Name}\n{\n    ${0}\n}\n", true),
        Snippet("d-foreach", "Schleife über Elemente", "d", "fe",
            "foreach (${1:item}; ${2:items})\n{\n    ${0}\n}", true),
        Snippet("d-try", "Ausnahme behandeln", "d", "try",
            "try\n{\n    ${0}\n}\ncatch (${1:Exception} error)\n{\n    ${2:throw error;}\n}", true),
        Snippet("d-unittest", "Testblock", "d", "ut", "unittest\n{\n    assert(${1:true});\n}\n", true),
        Snippet("d-benchmark", "Funktionen vergleichen", "d", "bench",
            "import std.datetime.stopwatch : benchmark;\nimport std.stdio : writefln;\n\n"
            ~ "auto times = benchmark!(${1:first}, ${2:second})(${3:10_000});\n"
            ~ "foreach (index, time; times)\n    writefln(\"%s: %s\", index, time / ${3});\n", true),
        Snippet("d-doc", "Ddoc-Kommentar", "d", "doc",
            "/// ${1:Beschreibung}\n/// Params:\n///   ${2:name} = ${3:Bedeutung}\n/// Returns: ${4:Ergebnis}\n", true)
    ];
}

unittest {
    import std.exception : assertThrown;

    foreach (snippet; builtInSnippets) snippet.validate();
    foreach (bad; [Snippet("A", "A", "", "a", "x"), Snippet("a", "", "", "a", "x"), Snippet("a", "A", "../d", "a", "x"),
        Snippet("a", "A", "", "1a", "x"), Snippet("a", "A", "", "a b", "x"), Snippet("a", "A", "", "a", "")])
        assertThrown!ValidationException(bad.validate());
}
