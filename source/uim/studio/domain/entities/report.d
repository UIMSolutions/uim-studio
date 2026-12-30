module uim.studio.domain.entities.report;

import uim.studio.domain.enumerations.symbols;
import uim.studio.domain.types.documentation;
import uim.studio.domain.types.source;

@safe:

/// A place in the project.
struct Location {
    string file;
    size_t line;
}

/// A declared name together with its documentation and usage.
struct Identifier {
    string name;
    string qualifiedName;   /// Without the module
    SymbolKind kind;
    Visibility visibility;
    UsageStatus usage;
    string reason;          /// Why it counts as implicitly used
    string moduleName;
    string file;
    size_t line;
    string signature;
    Documentation documentation;
    uint references;        /// From production code
    uint testReferences;
    bool isUncertain;       /// References match several declarations with this name
    bool isLocal;           /// Parameters, imports and everything inside of functions
    bool isTest;
    Location[] locations;   /// First places that refer to it

    /// Whether it belongs into the documentation of its module.
    bool isDocumented() const pure nothrow @nogc {
        return !isLocal && !isTest && kind != SymbolKind.module_ && visibility >= Visibility.protected_;
    }
}

/// A module and its place in the import graph.
struct SourceModule {
    string name;
    string file;
    Documentation documentation;
    size_t lines;
    bool isTest;
    string[] imports;          /// Modules of the project
    string[] externalImports;  /// Modules of libraries
    string[] importedBy;
}

/// Result of analyzing a project.
struct Report {
    SourceModule[] modules;
    Identifier[] identifiers;
    Problem[] problems;

    /// Number of public and protected names, and how many of them are documented.
    size_t[2] coverage() const pure nothrow @nogc {
        size_t[2] result;
        foreach (ref identifier; identifiers) {
            if (identifier.isDocumented) {
                result[0]++;
                result[1] += !identifier.documentation.isEmpty;
            }
        }
        return result;
    }
}
