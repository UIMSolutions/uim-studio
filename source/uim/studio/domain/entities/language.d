module uim.studio.domain.entities.language;

import std.algorithm : all, canFind;
import std.ascii : isControl, isDigit, isLower;
import std.exception : enforce;
import uim.studio.domain.exceptions.errors;
import uim.studio.domain.types.workspace : validName;

@safe:

/// Syntax modes that the editor ships with. Empty means plain text.
immutable string[] editorModes = [
    "", "text/x-d", "text/javascript", "text/typescript", "application/json", "text/x-markdown"
];

/// A programming language that projects can use.
struct Language {
    string id;
    string name;
    string[] extensions;   /// Lower case, without a dot
    string editorMode;     /// One of editorModes
    string fileTemplate;   /// Content of new files, `{module}` is replaced
    bool isBuiltIn;

    /// Check the rules that do not depend on other languages.
    void validate() const {
        enforce!ValidationException(validName(id),
            "Die Kennung braucht 1 bis 32 Kleinbuchstaben, Ziffern oder Bindestriche.");
        enforce!ValidationException(name.length && name.length <= 60 && name.all!(c => !isControl(c)),
            "Der Name braucht 1 bis 60 Zeichen.");
        enforce!ValidationException(extensions.length && extensions.length <= 10,
            "Eine Sprache braucht 1 bis 10 Dateiendungen.");
        foreach (index, extension; extensions) {
            enforce!ValidationException(extension.length && extension.length <= 12
                && extension.all!(c => isLower(c) || isDigit(c)),
                "Dateiendungen bestehen aus höchstens 12 Kleinbuchstaben oder Ziffern.");
            enforce!ValidationException(!extensions[0 .. index].canFind(extension),
                "Die Dateiendung " ~ extension ~ " ist doppelt.");
        }
        enforce!ValidationException(editorModes.canFind(editorMode), "Unbekannte Syntaxhervorhebung.");
        enforce!ValidationException(fileTemplate.length <= 16_384, "Die Vorlage ist größer als 16 KiB.");
    }
}

/// Languages that always exist and cannot be changed.
Language[] builtInLanguages() pure {
    return [
        Language("d", "D", ["d", "di"], "text/x-d", "module {module};\n", true),
        Language("javascript", "JavaScript", ["js", "mjs", "cjs"], "text/javascript", "", true),
        Language("typescript", "TypeScript", ["ts"], "text/typescript", "", true),
        Language("json", "JSON", ["json"], "application/json", "{}\n", true),
        Language("markdown", "Markdown", ["md"], "text/x-markdown", "", true),
        Language("diet", "Diet", ["dt"], "", "", true),
        Language("sdlang", "SDLang", ["sdl"], "", "", true)
    ];
}

unittest {
    import std.exception : assertThrown;

    foreach (language; builtInLanguages) language.validate();
    Language("c", "C", ["c", "h"]).validate();
    foreach (bad; [Language("C", "C", ["c"]), Language("c", "", ["c"]), Language("c", "C"),
        Language("c", "C", [".c"]), Language("c", "C", ["c", "c"]), Language("c", "C", ["c"], "text/html")])
        assertThrown!ValidationException(bad.validate());
}
