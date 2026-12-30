module uim.studio.domain.enumerations.symbols;

@safe:

/// What an identifier stands for.
enum SymbolKind {
    module_,
    class_,
    interface_,
    struct_,
    union_,
    enum_,
    enumMember,
    function_,
    method,
    constructor,
    variable,
    field,
    constant,
    alias_,
    template_,
    import_,
    parameter,
    templateParameter,
    localVariable
}

/// Ordered from hidden to visible, so that the lower one of two levels wins.
enum Visibility {
    private_,
    package_,
    protected_,
    public_
}

/// Result of the usage analysis for one identifier.
enum UsageStatus {
    used,         /// Referenced by production code of the package
    testOnly,     /// Referenced by tests only
    implicit,     /// Not referenced by name, but needed, for example an override
    publicUnused, /// Not referenced in the package, but callers of the library may use it
    unused        /// Not referenced and not reachable from outside
}

enum ScopeKind {
    module_,
    aggregate,
    function_,
    block
}

string label(SymbolKind kind) pure nothrow @nogc {
    final switch (kind) {
        case SymbolKind.module_: return "module";
        case SymbolKind.class_: return "class";
        case SymbolKind.interface_: return "interface";
        case SymbolKind.struct_: return "struct";
        case SymbolKind.union_: return "union";
        case SymbolKind.enum_: return "enum";
        case SymbolKind.enumMember: return "enum member";
        case SymbolKind.function_: return "function";
        case SymbolKind.method: return "method";
        case SymbolKind.constructor: return "constructor";
        case SymbolKind.variable: return "variable";
        case SymbolKind.field: return "field";
        case SymbolKind.constant: return "constant";
        case SymbolKind.alias_: return "alias";
        case SymbolKind.template_: return "template";
        case SymbolKind.import_: return "import";
        case SymbolKind.parameter: return "parameter";
        case SymbolKind.templateParameter: return "template parameter";
        case SymbolKind.localVariable: return "local variable";
    }
}

string label(Visibility visibility) pure nothrow @nogc {
    final switch (visibility) {
        case Visibility.private_: return "private";
        case Visibility.package_: return "package";
        case Visibility.protected_: return "protected";
        case Visibility.public_: return "public";
    }
}

string label(UsageStatus status) pure nothrow @nogc {
    final switch (status) {
        case UsageStatus.used: return "used";
        case UsageStatus.testOnly: return "used by tests only";
        case UsageStatus.implicit: return "used implicitly";
        case UsageStatus.publicUnused: return "public, unused in package";
        case UsageStatus.unused: return "unused";
    }
}
