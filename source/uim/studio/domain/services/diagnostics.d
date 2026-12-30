module uim.studio.domain.services.diagnostics;

import std.conv : to;
import std.regex : ctRegex, matchFirst;
import std.string : splitLines;
import uim.studio.domain.entities.report : Location;
import uim.studio.domain.types.toolchain;

/// Find messages about lines of code in the output of a compiler.
/// Understands `file(line,column): Error: …` (DMD, LDC) and `file:line:column: error: …` (GDC, GCC).
Diagnostic[] parseDiagnostics(string output) {
    enum maxDiagnostics = 200;
    static immutable pattern = ctRegex!(
        `^(?:\./)?([\w./-]+?)(?:\((\d{1,9})(?:,(\d{1,9}))?\)|:(\d{1,9})(?::(\d{1,9}))?):\s+`
        ~ `(?:(?:fatal )?(Error|error|Warning|warning|Deprecation|note): ?|\s{2,})?(.*)$`);
    Diagnostic[] result;
    foreach (line; output.splitLines) {
        auto match = line.length <= 4096 ? line.matchFirst(pattern) : typeof(line.matchFirst(pattern)).init;
        if (match.empty) continue;
        Diagnostic diagnostic;
        const row = match[2].length ? match[2] : match[4];
        const column = match[3].length ? match[3] : match[5];
        diagnostic.location = Location(match[1], row.to!size_t);
        diagnostic.column = column.length ? column.to!size_t : 0;
        diagnostic.message = match[7];
        switch (match[6]) {
            case "Error", "error": diagnostic.severity = Severity.error; break;
            case "Warning", "warning", "Deprecation": diagnostic.severity = Severity.warning; break;
            default: diagnostic.severity = Severity.note;
        }
        result ~= diagnostic;
        if (result.length == maxDiagnostics) break;
    }
    return result;
}

unittest {
    const found = parseDiagnostics("    Building demo\n"
        ~ "source/app.d(12,5): Error: undefined identifier `x`\n"
        ~ "source/app.d(3): Deprecation: old\n"
        ~ "source/a/b.d(7,1):        instantiated from here: `f`\n"
        ~ "source/app.d:4:9: error: no property ‘y’\n"
        ~ "Error dmd failed with exit code 1.\n");
    assert(found.length == 4);
    assert(found[0] == Diagnostic(Location("source/app.d", 12), 5, Severity.error, "undefined identifier `x`"));
    assert(found[1].severity == Severity.warning && found[1].column == 0);
    assert(found[2].severity == Severity.note && found[2].location.line == 7);
    assert(found[3] == Diagnostic(Location("source/app.d", 4), 9, Severity.error, "no property ‘y’"));
}
