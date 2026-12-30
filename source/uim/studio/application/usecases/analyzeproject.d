module uim.studio.application.usecases.analyzeproject;

import std.algorithm : canFind, sort, startsWith, uniq;
import std.array : array;
import uim.studio.application.dtos.project;
import uim.studio.domain.entities.report;
import uim.studio.domain.services.ddoc;
import uim.studio.domain.services.usageanalyzer;
import uim.studio.domain.types.source;
import uim.studio.ports.gateways.sourceparser;

/// Finds declarations, their usage, their documentation and the imports between modules.
final class AnalyzeProject {
    private ISourceParser parser;

    this(ISourceParser parser) { this.parser = parser; }

    /// Params:
    ///   project = only its D files are analyzed
    ///   checkpoint = called between files, so that other requests are served. May be null.
    Report analyze(Project project, scope void delegate() @safe checkpoint = null) {
        const isLibrary = project.isLibrary;
        SourceUnit[] units;
        foreach (path; project.filesWith(["d", "di", "dt"])) {
            SourceFile file;
            file.path = path;
            file.text = project.files[path];
            file.isTest = path.startsWith("test/") || path.startsWith("tests/");
            file.isView = path[$ - 3 .. $] == ".dt";
            file.isApi = isLibrary && !file.isTest;
            units ~= parser.parse(file);
            if (checkpoint !is null) checkpoint();
        }

        Report report;
        report.identifiers = new UsageAnalyzer().analyze(units, checkpoint);
        report.modules = describeModules(units);
        foreach (ref unit; units) report.problems ~= unit.problems;
        return report;
    }

    private static SourceModule[] describeModules(SourceUnit[] units) {
        size_t[string] positions;
        SourceModule[] result;
        foreach (ref unit; units) {
            if (unit.isView) continue;
            positions[unit.moduleName] = result.length;
            result ~= SourceModule(unit.moduleName, unit.file, parseDocumentation(unit.comment), unit.lines, unit.isTest);
        }
        size_t index;
        foreach (ref unit; units) {
            if (unit.isView) continue;
            foreach (name; unit.imports.dup.sort.uniq) {
                if (auto position = name in positions) {
                    result[index].imports ~= name;
                    if (!result[*position].importedBy.canFind(unit.moduleName))
                        result[*position].importedBy ~= unit.moduleName;
                } else {
                    result[index].externalImports ~= name;
                }
            }
            index++;
        }
        return result;
    }
}
