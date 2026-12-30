/// Rules of the usage analysis together with the real parser.
module uim.studio.application.tests.analysis;

version (unittest):

import std.algorithm : canFind, filter, map;
import std.array : array;
import std.conv : to;
import uim.studio.application.dtos.project;
import uim.studio.application.services.markdownrenderer;
import uim.studio.application.usecases.analyzeproject;
import uim.studio.domain.entities.report;
import uim.studio.domain.enumerations.symbols;
import uim.studio.domain.services.usageanalyzer;
import uim.studio.domain.types.source;
import uim.studio.infrastructure.clients.dparsesourceparser;

private Identifier[] analyzeCode(string code, bool isApi = false) {
    auto unit = new DparseSourceParser().parse(SourceFile("source/demo.d", code, null, false, isApi));
    assert(unit.problems.length == 0, unit.problems.to!string);
    return new UsageAnalyzer().analyze([unit]);
}

private string[] unusedIn(string code) {
    return analyzeCode("module demo;\nvoid main() { run(); }\n" ~ code)
        .filter!(item => item.usage == UsageStatus.unused).map!(item => item.qualifiedName).array;
}

unittest {
    // Shadowing: only the inner variable is used
    assert(unusedIn("int x; void run() { int x = 1; assert(x == 1); }") == ["x"]);
    assert(unusedIn("int x; void run() { int x = 1; assert(.x == 1); }") == ["run.x"]);
    // Members with the same name in two enumerations
    assert(unusedIn("enum A { one } enum B { one } void run() { auto a = A.one; assert(a == a.init); auto b = B.init; assert(b == b); }")
            == ["B.one"]);
    // Inherited names win over nothing, but both could be meant
    assert(unusedIn("class A { int y; } class B : A { void f() { y = 1; } } void run() { (new B).f(); }") == []);
    // Loop variables are needed unless there are several
    assert(unusedIn("void run() { foreach (i; 0 .. 3) {} foreach (i, c; \"ab\") { assert(c); } }") == ["run.i"]);
    // Lambdas and types of callbacks
    assert(unusedIn("void run() { auto f = (int a, int b) => a; f(1, 2); void delegate(int q) g; g(1); }") == []);
    // Named initializers use the field
    assert(unusedIn("struct P { int a; int b; } void run() { P p = {a: 1}; assert(p == p); }") == ["P.b"]);
    // Selective, renamed and local imports
    assert(unusedIn("import std.conv : to, text; void run() { import io = std.stdio; assert(1.to!string); }")
            == ["text", "run.io"]);
}

unittest {
    // Syntax errors are reported and do not stop the analysis
    auto unit = new DparseSourceParser().parse(SourceFile("source/bad.d", "module bad; int a; void f( { }"));
    assert(unit.problems.length > 0 && unit.moduleName == "bad");
    foreach (code; ["", "#!/usr/bin/rdmd\nvoid main() {}", "module m;", "\"", "/*", "}}}}", "class"]) {
        new UsageAnalyzer().analyze([new DparseSourceParser().parse(SourceFile("source/bad.d", code))]);
    }
}

unittest {
    auto project = Project("demo", [
        "dub.json": `{"targetType":"library"}`,
        "source/app.d": "/// Start\nmodule app; import lib.a, std.stdio; import lib.a : f; int x = f();",
        "source/lib/a.d": "module lib.a;\n/// Adds.\n/// Params:\n///   a = first\nint f(int a = 1) { return a; }\nprivate int g;",
        "tests/t.d": "module t; import lib.a; unittest { f(); }"
    ]);
    const report = new AnalyzeProject(new DparseSourceParser).analyze(project);
    assert(report.modules.length == 3 && report.problems.length == 0);
    assert(report.modules[0].imports == ["lib.a"] && report.modules[0].externalImports == ["std.stdio"]);
    assert(report.modules[1].importedBy == ["app", "t"]);
    foreach (item; report.identifiers) {
        if (item.name == "f" && item.kind == SymbolKind.function_)
            assert(item.references == 1 && item.testReferences == 1 && item.locations[0] == Location("source/app.d", 2));
        if (item.name == "x") assert(item.usage == UsageStatus.publicUnused);
        if (item.name == "g") assert(item.usage == UsageStatus.unused);
    }
    assert(report.coverage == [2, 1]);
    const markdown = renderMarkdown("demo", report);
    assert(markdown.canFind("## lib.a\n\n### f\n") && markdown.canFind("| a | first |") && !markdown.canFind("### g"));
}
