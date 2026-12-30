module uim.studio.domain.services.usageanalyzer;

import std.algorithm : canFind, startsWith;
import uim.studio.domain.entities.report;
import uim.studio.domain.enumerations.symbols;
import uim.studio.domain.services.ddoc;
import uim.studio.domain.types.source;

@safe:

/**
  * Finds out which identifiers of a package are used.
  *
  * Local names, members and module-level names are resolved through their scopes.
  * There is no type inference: `value.name` counts for every declaration called
  * `name` that is visible there. The analysis therefore reports too few unused
  * identifiers rather than too many.
  */
final class UsageAnalyzer {
    enum maxLocations = 200;

    private static struct Entry {
        size_t unit;
        size_t declaration;
        uint references;
        uint testReferences;
        bool isCertain;
        bool hasAddress;
        Location[] locations;
    }

    private static struct Place {
        size_t unit;
        size_t scope_;
    }

    private SourceUnit[] _units;
    private Entry[] _entries;
    private size_t[] _firstEntry;                 // by unit
    private size_t[][string][][] _visible;        // by unit, scope and name
    private size_t[][string] _shared;             // module-level names and members
    private Place[][string] _aggregates;          // by type name
    private bool[string] _interfaceMethods;

    /// Params:
    ///   units = parsed files of the package
    ///   checkpoint = called between files, may be null
    Identifier[] analyze(SourceUnit[] units, scope void delegate() @safe checkpoint = null) {
        _units = units;
        _entries = null;
        _firstEntry = null;
        _visible = null;
        _shared = null;
        _aggregates = null;
        _interfaceMethods = null;
        foreach (index; 0 .. units.length) {
            collect(index);
        }
        foreach (index; 0 .. units.length) {
            foreach (ref occurrence; units[index].occurrences) {
                resolve(index, occurrence);
            }
            if (checkpoint !is null) {
                checkpoint();
            }
        }

        Identifier[] result;
        foreach (index, ref unit; units) {
            if (unit.isView) {
                continue;
            }
            result ~= describeModule(unit);
            foreach (entry; _firstEntry[index] .. _firstEntry[index] + unit.declarations.length) {
                result ~= describe(_entries[entry]);
            }
        }
        return result;
    }

    // Index

    private void collect(size_t unitIndex) {
        auto unit = &_units[unitIndex];
        _firstEntry ~= _entries.length;
        auto visible = new size_t[][string][unit.scopes.length];
        foreach (index, ref declaration; unit.declarations) {
            const entry = _entries.length;
            _entries ~= Entry(unitIndex, index);
            visible[declaration.scopeIndex][declaration.name] ~= entry;
            if (isShared(*unit, declaration)) {
                _shared[declaration.name] ~= entry;
            }
            if (declaration.kind == SymbolKind.method && declaration.owner >= 0
                && unit.declarations[declaration.owner].kind == SymbolKind.interface_) {
                _interfaceMethods[declaration.name] = true;
            }
        }
        _visible ~= visible;
        foreach (index, ref scope_; unit.scopes) {
            if (scope_.kind == ScopeKind.aggregate && scope_.owner >= 0) {
                _aggregates[unit.declarations[scope_.owner].name] ~= Place(unitIndex, index);
            }
        }
    }

    /// Whether other scopes can refer to the declaration.
    private static bool isShared(ref const SourceUnit unit, ref const Declaration declaration) {
        switch (declaration.kind) {
            case SymbolKind.import_, SymbolKind.parameter, SymbolKind.templateParameter,
                SymbolKind.localVariable, SymbolKind.constructor:
                return false;
            default:
                const kind = unit.scopes[declaration.scopeIndex].kind;
                return kind == ScopeKind.module_ || kind == ScopeKind.aggregate;
        }
    }

    // Resolution

    private void resolve(size_t unitIndex, ref const Occurrence occurrence) {
        if (occurrence.isLoose) {
            credit(unitIndex, occurrence, lexical(unitIndex, occurrence).entries ~ elsewhere(unitIndex, occurrence.name));
            return;
        }
        if (occurrence.isQualified) {
            auto members = qualified(unitIndex, occurrence);
            // `value.name` can also call an imported or a local function
            credit(unitIndex, occurrence, members.length ? members
                    : imports(unitIndex, occurrence) ~ elsewhere(unitIndex, occurrence.name));
            return;
        }

        auto found = lexical(unitIndex, occurrence);
        if (found.entries.length && !found.passedBase && !occurrence.isInWith) {
            credit(unitIndex, occurrence, found.entries ~ importTargets(found.entries));
            return;
        }
        size_t[] candidates;
        size_t[] members;
        foreach (entry; elsewhere(unitIndex, occurrence.name)) {
            if (isModuleLevel(entry)) {
                candidates ~= entry;
            } else {
                members ~= entry;
            }
        }
        if (found.entries.length) {
            candidates = found.entries ~ importTargets(found.entries);
        }
        if (candidates.length == 0 || found.passedBase || occurrence.isInWith) {
            candidates ~= members;
        }
        credit(unitIndex, occurrence, candidates);
    }

    private static struct Found {
        size_t[] entries;
        bool passedBase; // Left a type that can inherit the name
    }

    /// Search the scopes from the inside to the outside.
    private Found lexical(size_t unitIndex, ref const Occurrence occurrence) {
        Found result;
        auto scopes = _units[unitIndex].scopes;
        for (int index = occurrence.scopeIndex; index >= 0 && scopes.length; index = scopes[index].parent) {
            if (auto entries = occurrence.name in _visible[unitIndex][index]) {
                result.entries = *entries;
                return result;
            }
            result.passedBase |= scopes[index].bases.length > 0;
        }
        return result;
    }

    private size_t[] qualified(size_t unitIndex, ref const Occurrence occurrence) {
        auto scopes = _units[unitIndex].scopes;
        if (occurrence.qualifier == "this") {
            for (int index = occurrence.scopeIndex; index >= 0; index = scopes[index].parent) {
                if (scopes[index].kind == ScopeKind.aggregate) {
                    return _visible[unitIndex][index].get(occurrence.name, null);
                }
            }
            return null;
        }
        size_t[] result;
        foreach (position; _aggregates.get(occurrence.qualifier, null)) {
            result ~= _visible[position.unit][position.scope_].get(occurrence.name, null);
        }
        return result;
    }

    /// Selective imports with this name that are visible at the occurrence.
    private size_t[] imports(size_t unitIndex, ref const Occurrence occurrence) {
        size_t[] result;
        auto scopes = _units[unitIndex].scopes;
        for (int index = occurrence.scopeIndex; index >= 0; index = scopes[index].parent) {
            foreach (entry; _visible[unitIndex][index].get(occurrence.name, null)) {
                if (declarationOf(entry).kind == SymbolKind.import_) {
                    result ~= entry;
                }
            }
            if (result.length) {
                return result ~ importTargets(result);
            }
        }
        return result;
    }

    /// Declarations in this package that selective imports refer to.
    private size_t[] importTargets(const size_t[] entries) {
        size_t[] result;
        foreach (entry; entries) {
            const declaration = declarationOf(entry);
            if (declaration.kind == SymbolKind.import_ && declaration.target.length) {
                foreach (target; _shared.get(declaration.target, null)) {
                    if (isModuleLevel(target)) {
                        result ~= target;
                    }
                }
            }
        }
        return result;
    }

    /// All shared declarations with a name, except private ones of other modules.
    private size_t[] elsewhere(size_t unitIndex, string name) {
        size_t[] result;
        foreach (entry; _shared.get(name, null)) {
            const declaration = declarationOf(entry);
            // A value can leave the module even if its type is private
            const isReachable = isModuleLevel(entry)
                ? declaration.visibility != Visibility.private_ : declaration.ownVisibility != Visibility.private_;
            if (_entries[entry].unit == unitIndex || isReachable) {
                result ~= entry;
            }
        }
        return result;
    }

    private void credit(size_t unitIndex, ref const Occurrence occurrence, const size_t[] entries) {
        Place place;
        bool hasPlace;
        bool isCertain = !occurrence.isLoose;
        foreach (entry; entries) {
            const declaration = declarationOf(entry);
            if (declaration.kind == SymbolKind.import_) {
                continue;
            }
            const current = Place(_entries[entry].unit, declaration.scopeIndex);
            if (hasPlace && place != current) {
                isCertain = false;
            }
            place = current;
            hasPlace = true;
        }

        foreach (index, entry; entries) {
            if (entries[0 .. index].canFind(entry)) {
                continue;
            }
            const declaration = declarationOf(entry);
            auto target = &_entries[entry];
            if (target.unit == unitIndex && occurrence.offset >= declaration.start && occurrence.offset < declaration.end) {
                continue; // Recursion is not usage
            }
            if (occurrence.isTest || _units[unitIndex].isTest) {
                target.testReferences++;
            } else {
                target.references++;
            }
            target.isCertain |= isCertain;
            target.hasAddress |= occurrence.isAddress;
            if (target.locations.length < maxLocations) {
                target.locations ~= Location(_units[unitIndex].file, occurrence.line);
            }
        }
    }

    private ref const(Declaration) declarationOf(size_t entry) const {
        return _units[_entries[entry].unit].declarations[_entries[entry].declaration];
    }

    private bool isModuleLevel(size_t entry) const {
        return _units[_entries[entry].unit].scopes[declarationOf(entry).scopeIndex].kind == ScopeKind.module_;
    }

    // Result

    private Identifier describeModule(ref const SourceUnit unit) const {
        Identifier result;
        result.name = unit.moduleName;
        result.qualifiedName = unit.moduleName;
        result.kind = SymbolKind.module_;
        result.visibility = Visibility.public_;
        result.moduleName = unit.moduleName;
        result.file = unit.file;
        result.line = 1;
        result.signature = "module " ~ unit.moduleName;
        result.documentation = parseDocumentation(unit.comment);
        result.isTest = unit.isTest;
        foreach (ref other; _units) {
            if (other.file != unit.file && other.imports.canFind(unit.moduleName)) {
                if (other.isTest) {
                    result.testReferences++;
                } else {
                    result.references++;
                }
                if (result.locations.length < maxLocations) {
                    result.locations ~= Location(other.file, 1);
                }
            }
        }
        const reason = unit.hasMain ? "entry point" : unit.isTest ? "test module" : null;
        result.usage = classify(result, unit.isApi, reason);
        result.reason = result.usage == UsageStatus.implicit ? reason : null;
        return result;
    }

    private Identifier describe(ref const Entry entry) const {
        const unit = &_units[entry.unit];
        const declaration = &unit.declarations[entry.declaration];
        Identifier result;
        result.name = declaration.name;
        result.qualifiedName = qualifiedName(*unit, *declaration);
        result.kind = declaration.kind;
        result.visibility = declaration.visibility;
        result.moduleName = unit.moduleName;
        result.file = unit.file;
        result.line = declaration.line;
        result.signature = declaration.signature;
        result.documentation = parseDocumentation(declaration.comment);
        result.references = entry.references;
        result.testReferences = entry.testReferences;
        result.isUncertain = (entry.references || entry.testReferences) && !entry.isCertain;
        result.isLocal = declaration.isLocal || isLocalKind(declaration.kind);
        result.isTest = declaration.isTest || unit.isTest;
        result.locations = entry.locations.dup;

        const isApi = unit.isApi && !result.isTest
            && (!result.isLocal || (declaration.kind == SymbolKind.import_ && declaration.scopeIndex == 0))
            && declaration.visibility >= Visibility.protected_;
        const reason = implicitReason(entry.unit, *declaration);
        result.usage = classify(result, isApi, reason);
        result.reason = result.usage == UsageStatus.implicit ? reason : null;
        return result;
    }

    private static UsageStatus classify(ref const Identifier identifier, bool isApi, string reason) {
        if (identifier.references || (identifier.isTest && identifier.testReferences)) {
            return UsageStatus.used;
        }
        if (reason.length) {
            return UsageStatus.implicit;
        }
        if (identifier.testReferences) {
            return UsageStatus.testOnly;
        }
        return isApi ? UsageStatus.publicUnused : UsageStatus.unused;
    }

    private static bool isLocalKind(SymbolKind kind) {
        return kind == SymbolKind.import_ || kind == SymbolKind.parameter || kind == SymbolKind.templateParameter
            || kind == SymbolKind.localVariable;
    }

    private static string qualifiedName(ref const SourceUnit unit, ref const Declaration declaration) {
        string result = declaration.name;
        for (int owner = declaration.owner; owner >= 0; owner = unit.declarations[owner].owner) {
            result = unit.declarations[owner].name ~ "." ~ result;
        }
        return result;
    }

    /// Why a declaration is needed although nothing refers to it, or null.
    private string implicitReason(size_t unitIndex, ref const Declaration declaration) const {
        const unit = &_units[unitIndex];
        const owner = declaration.owner >= 0 ? &unit.declarations[declaration.owner] : null;
        if (declaration.requirement.length) {
            return declaration.requirement;
        }
        switch (declaration.kind) {
            case SymbolKind.constructor:
                return "constructor";
            case SymbolKind.parameter:
                if (owner is null) {
                    return null;
                }
                const isImposed = !owner.hasBody || owner.isOverride || owner.isExternal || owner.hasAttribute
                    || _entries[_firstEntry[unitIndex] + declaration.owner].hasAddress || (owner.kind == SymbolKind.method
                    && (owner.name in _interfaceMethods || hasExternalBase(*unit, *owner)));
                return isImposed ? "required by signature" : null;
            case SymbolKind.templateParameter:
                if (owner !is null && isLanguageHook(owner.name)) {
                    return "required by signature";
                }
                break;
            case SymbolKind.function_, SymbolKind.method:
                if (declaration.name == "main" && declaration.scopeIndex == 0) {
                    return "entry point";
                }
                if (declaration.isOverride) {
                    return "override";
                }
                if (isLanguageHook(declaration.name)) {
                    return "called by the language or library";
                }
                if (declaration.kind == SymbolKind.method && implementsAnnotated(*unit, declaration)) {
                    return "implements a method with an attribute";
                }
                if (declaration.kind == SymbolKind.method && declaration.visibility > Visibility.private_
                    && hasExternalBase(*unit, declaration)) {
                    return "may implement an external base";
                }
                break;
            default:
                break;
        }
        if (declaration.isExternal) {
            return "external linkage";
        }
        if (declaration.hasAttribute) {
            return "user-defined attribute";
        }
        if (owner !is null && owner.kind == SymbolKind.template_ && owner.name == declaration.name) {
            return "result of its template";
        }
        return null;
    }

    /// Whether the type of a method inherits from something outside of the package.
    private bool hasExternalBase(ref const SourceUnit unit, ref const Declaration method) const {
        foreach (base; unit.scopes[method.scopeIndex].bases) {
            if (base !in _aggregates) {
                return true;
            }
        }
        return false;
    }

    /// Whether a direct base in the package declares the method with a user-defined attribute.
    private bool implementsAnnotated(ref const SourceUnit unit, ref const Declaration method) const {
        foreach (base; unit.scopes[method.scopeIndex].bases) {
            if (auto places = base in _aggregates) {
                foreach (place; *places) {
                    if (auto entries = method.name in _visible[place.unit][place.scope_]) {
                        foreach (entry; *entries) {
                            if (declarationOf(entry).hasAttribute) {
                                return true;
                            }
                        }
                    }
                }
            }
        }
        return false;
    }

    private static bool isLanguageHook(string name) {
        static immutable names = ["toString", "toHash", "front", "popFront", "back", "popBack", "empty", "save"];
        return names.canFind(name)
            || (name.length > 2 && name.startsWith("op") && name[2] >= 'A' && name[2] <= 'Z');
    }
}
