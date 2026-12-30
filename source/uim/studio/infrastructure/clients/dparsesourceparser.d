module uim.studio.infrastructure.clients.dparsesourceparser;

import std.algorithm : canFind, map, max, min, sort, startsWith;
import std.array : join;
import std.ascii : isAlpha, isAlphaNum;
import std.path : baseName, stripExtension;
import std.string : strip, toLower;
import dparse.ast;
import dparse.lexer;
import dparse.parser : parseModule;
import dparse.rollback_allocator : RollbackAllocator;
import uim.studio.domain.enumerations.symbols;
import uim.studio.domain.types.source : DeclaredName = Declaration, Occurrence, Problem, Scope, SourceFile, SourceUnit;
import uim.studio.ports.gateways.sourceparser;

/// Reads D code with libdparse.
final class DparseSourceParser : ISourceParser {
    enum maxProblems = 5;

    SourceUnit parse(SourceFile file) @trusted {
        SourceUnit unit;
        unit.file = file.path;
        unit.isTest = file.isTest;
        unit.isApi = file.isApi;
        unit.isView = file.isView;
        unit.moduleName = file.path.baseName.stripExtension;
        if (file.problem.length) {
            unit.problems ~= Problem(file.path, 0, file.problem);
            return unit;
        }
        if (file.isView) {
            unit.scopes = [Scope(0, file.text.length)];
            addNames(unit, file.text, 0, 1);
            return unit;
        }

        try {
            parseCode(unit, file);
        } catch (Exception error) {
            unit.problems ~= Problem(file.path, 0, error.msg);
        }
        return unit;
    }

    private static void parseCode(ref SourceUnit unit, SourceFile file) {
        LexerConfig configuration;
        configuration.fileName = file.path;
        configuration.stringBehavior = StringBehavior.source;
        auto cache = StringCache(StringCache.defaultBucketCount);
        const(Token)[] tokens = getTokensForParser(cast(ubyte[]) file.text.dup, configuration, &cache);
        if (const line = tooComplexLine(tokens)) {
            unit.problems ~= Problem(file.path, line, "Der Code ist zu tief verschachtelt für die Analyse.");
            return;
        }
        RollbackAllocator allocator;
        auto tree = parseModule(tokens, file.path, &allocator,
            (string name, size_t line, size_t column, string message, bool isError) {
                if (isError && unit.problems.length < maxProblems) {
                    unit.problems ~= Problem(file.path, line, message.idup);
                }
            });
        unit.lines = tokens.length ? tokens[$ - 1].line : 0;
        // Strings of tokens belong to the cache, therefore the collector copies them
        auto collector = new Collector(tokens, file, unit.isTest);
        collector.visit(tree);
        collector.finish(unit);
    }
}

/// The parser is recursive, so extreme code would overflow the stack and end the server.
/// Returns the line where a limit is exceeded, or 0.
private size_t tooComplexLine(const(Token)[] tokens) {
    enum maxDepth = 200;       // Brackets in brackets
    enum maxLength = 5000;     // Tokens of one expression or statement
    enum maxBranches = 5000;   // `else if` chains are nested statements
    size_t depth;
    size_t length;
    size_t branches;
    foreach (ref token; tokens) {
        length++;
        switch (token.type) {
            case tok!"(", tok!"[", tok!"{": depth++; break;
            case tok!")", tok!"]", tok!"}": if (depth) depth--; break;
            case tok!"else": branches++; break;
            default: break;
        }
        if (token.type == tok!"," || token.type == tok!";" || token.type == tok!"{" || token.type == tok!"}") {
            length = 0;
        }
        if (depth > maxDepth || length > maxLength || branches > maxBranches) {
            return max(token.line, 1);
        }
    }
    return 0;
}

private void addNames(ref SourceUnit unit, string text, size_t offset, size_t line) {
    for (size_t index = 0; index < text.length;) {
        if (text[index] == '\n') {
            line++;
        }
        if (!isAlpha(text[index]) && text[index] != '_') {
            index++;
            continue;
        }
        const start = index;
        while (index < text.length && (isAlphaNum(text[index]) || text[index] == '_')) {
            index++;
        }
        Occurrence occurrence;
        occurrence.name = text[start .. index].idup;
        occurrence.offset = offset;
        occurrence.line = line;
        occurrence.isLoose = true;
        unit.occurrences ~= occurrence;
    }
}

private size_t endOf(ref const Token token) {
    return token.index + (token.text.length ? token.text.length : str(token.type).length);
}

/// Properties that attributes give to a declaration.
private struct Modifiers {
    Visibility visibility = Visibility.public_;
    bool isExplicitlyPublic; // Imports are private by default
    bool isOverride;
    bool isExternal;
    bool hasAttribute;
    bool isTest;
}

private struct Region {
    size_t start;
    size_t end;
}

/// Collects declarations, scopes and occurrences from a syntax tree.
private final class Collector : ASTVisitor {
    alias visit = ASTVisitor.visit;

    private const(Token)[] _tokens;
    private SourceUnit _unit;
    private int _scope;
    private int _owner = -1;
    private Modifiers _default;    // for the current body
    private Modifiers _modifiers;  // of the current declaration
    private Region _declaration;   // including attributes
    private bool _isTest;
    private uint _typeDepth;       // inside of types, where parameters have no body
    private bool _inLambda;
    private bool _isPublicImport;
    private bool _hasSeveralLoopVariables;
    private bool[size_t] _ignored; // offsets of names that are not references
    private Region[] _skipped;
    private Region[] _tests;
    private Region[] _withs;
    private Region[] _generators;  // arguments of mixin() and __traits()
    private string[int] _lastComment; // by scope, for "ditto"

    this(const(Token)[] tokens, SourceFile file, bool isTest) {
        _tokens = tokens;
        _isTest = isTest;
        _default.isTest = isTest;
        _unit.moduleName = file.path.baseName.stripExtension;
        _unit.scopes = [Scope(0, size_t.max)];
    }

    /// Move the result into a unit.
    void finish(ref SourceUnit unit) {
        collectOccurrences();
        unit.moduleName = _unit.moduleName;
        unit.comment = _unit.comment;
        unit.hasMain = _unit.hasMain;
        unit.scopes = _unit.scopes;
        unit.declarations = _unit.declarations;
        unit.occurrences = _unit.occurrences;
        unit.imports = _unit.imports;
    }

    // Helpers

    private static Region regionOf(const BaseNode node) {
        return node.tokens.length ? Region(node.tokens[0].index, endOf(node.tokens[$ - 1])) : Region.init;
    }

    private void openScope(ScopeKind kind, const BaseNode node, int owner = -1, string[] bases = null) {
        const region = regionOf(node);
        _unit.scopes ~= Scope(region.start, region.end, _scope, kind, owner, bases);
        _scope = cast(int) _unit.scopes.length - 1;
    }

    private void inScope(ScopeKind kind, const BaseNode node, scope void delegate() content) {
        const previous = _scope;
        openScope(kind, node);
        content();
        _scope = previous;
    }

    private bool isInFunction() const {
        for (int index = _scope; index >= 0; index = _unit.scopes[index].parent) {
            if (_unit.scopes[index].kind == ScopeKind.function_) {
                return true;
            }
        }
        return false;
    }

    private ScopeKind scopeKind() const {
        return _unit.scopes[_scope].kind;
    }

    private SymbolKind variableKind() const {
        final switch (scopeKind) {
            case ScopeKind.module_: return SymbolKind.variable;
            case ScopeKind.aggregate: return SymbolKind.field;
            case ScopeKind.function_, ScopeKind.block: return SymbolKind.localVariable;
        }
    }

    private int declare(ref const Token name, SymbolKind kind, string comment, string signature) {
        _ignored[name.index] = true;
        return declare(name.text, name.line, kind, comment, signature);
    }

    private int declare(string name, size_t line, SymbolKind kind, string comment, string signature) {
        if (name.length == 0 || name == "_") {
            return -1;
        }
        DeclaredName declaration;
        declaration.name = name.idup;
        declaration.line = line;
        declaration.kind = kind;
        declaration.scopeIndex = _scope;
        declaration.owner = _owner;
        declaration.signature = signature;
        declaration.visibility = _modifiers.visibility;
        if (_owner >= 0) {
            declaration.visibility = min(declaration.visibility, _unit.declarations[_owner].visibility);
        }
        declaration.ownVisibility = _modifiers.visibility;
        declaration.isOverride = _modifiers.isOverride;
        declaration.isExternal = _modifiers.isExternal;
        declaration.hasAttribute = _modifiers.hasAttribute;
        declaration.isTest = _isTest || _modifiers.isTest;
        declaration.isLocal = isInFunction;
        if (comment.strip.toLower == "ditto") {
            comment = _lastComment.get(_scope, null);
        }
        declaration.comment = comment.idup;
        _lastComment[_scope] = declaration.comment;
        _unit.declarations ~= declaration;
        return cast(int) _unit.declarations.length - 1;
    }

    /// Declare a name that contains others, and visit its content.
    private void declareWithBody(int index, ScopeKind kind, const BaseNode node, string[] bases,
        scope void delegate() content) {
        const previousScope = _scope;
        const previousOwner = _owner;
        const previousDefault = _default;
        if (index >= 0) {
            const region = regionOf(node);
            _unit.declarations[index].start = region.start;
            _unit.declarations[index].end = region.end;
            _owner = index;
        }
        openScope(kind, node, index, bases);
        _default = Modifiers.init;
        _default.isTest = previousDefault.isTest || _modifiers.isTest;
        _modifiers = _default;
        content();
        _default = previousDefault;
        _owner = previousOwner;
        _scope = previousScope;
    }

    /// Source text between two offsets on one line, without comments.
    private string textBetween(size_t start, size_t end) const {
        enum maxLength = 600;
        string result;
        size_t previousEnd = start;
        foreach (ref token; tokensIn(Region(start, end))) {
            if (result.length && token.index > previousEnd) {
                result ~= " ";
            }
            result ~= token.text.length ? token.text : str(token.type);
            previousEnd = endOf(token);
            if (result.length > maxLength) {
                import std.utf : toUTF8, byDchar;
                import std.range : take;

                return result.byDchar.take(maxLength).toUTF8 ~ " …";
            }
        }
        return result.strip;
    }

    private const(Token)[] tokensIn(Region region) const {
        size_t find(size_t offset) {
            size_t low;
            size_t high = _tokens.length;
            while (low < high) {
                const middle = (low + high) / 2;
                if (_tokens[middle].index < offset) {
                    low = middle + 1;
                } else {
                    high = middle;
                }
            }
            return low;
        }

        const first = find(region.start);
        return _tokens[first .. max(first, find(region.end))];
    }

    private string signatureUntil(const BaseNode body_, const BaseNode node) const {
        const start = _declaration.end ? min(_declaration.start, regionOf(node).start) : regionOf(node).start;
        if (body_ !is null && body_.tokens.length) {
            return textBetween(start, body_.tokens[0].index);
        }
        auto text = textBetween(start, regionOf(node).end);
        return text.length && text[$ - 1] == ';' ? text[0 .. $ - 1] : text;
    }

    // Attributes

    private Modifiers apply(Modifiers modifiers, const Attribute[] attributes) {
        foreach (attribute; attributes) {
            const type = attribute.attribute.type;
            if (isProtection(type)) {
                modifiers.isExplicitlyPublic = type == tok!"public";
            }
            switch (type) {
                case tok!"private": modifiers.visibility = Visibility.private_; break;
                case tok!"package": modifiers.visibility = Visibility.package_; break;
                case tok!"protected": modifiers.visibility = Visibility.protected_; break;
                case tok!"public": modifiers.visibility = Visibility.public_; break;
                case tok!"export":
                    modifiers.visibility = Visibility.public_;
                    modifiers.isExternal = true;
                    break;
                case tok!"override": modifiers.isOverride = true; break;
                default: break;
            }
            if (attribute.linkageAttribute !is null) {
                modifiers.isExternal |= attribute.linkageAttribute.identifier.text != "D";
            }
            modifiers.hasAttribute |= isUserDefined(attribute.atAttribute);
        }
        return modifiers;
    }

    private static bool isProtection(IdType type) {
        return type == tok!"private" || type == tok!"package" || type == tok!"protected" || type == tok!"public"
            || type == tok!"export";
    }

    private static bool isUserDefined(const AtAttribute attribute) {
        static immutable builtIn = ["safe", "trusted", "system", "nogc", "property", "disable", "live", "mustuse"];
        return attribute !is null && !builtIn.canFind(attribute.identifier.text);
    }

    private void applyStorageClasses(const StorageClass[] classes) {
        foreach (class_; classes) {
            _modifiers.hasAttribute |= isUserDefined(class_.atAttribute);
            _modifiers.isExternal |= class_.linkageAttribute !is null || class_.token.type == tok!"extern";
        }
    }

    private void applyMemberAttributes(const MemberFunctionAttribute[] attributes) {
        foreach (attribute; attributes) {
            _modifiers.isOverride |= attribute.tokenType == tok!"override";
            _modifiers.hasAttribute |= isUserDefined(attribute.atAttribute);
        }
    }

    // Structure

    override void visit(const ModuleDeclaration node) {
        if (node.moduleName !is null) {
            _unit.moduleName = node.moduleName.identifiers.map!(token => token.text).join(".").idup;
        }
        _unit.comment = node.comment.idup;
        _skipped ~= regionOf(node);
    }

    override void visit(const Declaration node) {
        const modifiers = apply(_default, node.attributes);
        if (node.attributeDeclaration !is null) {
            _default = apply(_default, [node.attributeDeclaration.attribute]);
            return;
        }
        const previousDefault = _default;
        const previousDeclaration = _declaration;
        if (node.declarations.length || node.conditionalDeclaration !is null) {
            _default = modifiers;
        }
        _modifiers = modifiers;
        _declaration = regionOf(node);
        node.accept(this);
        _default = previousDefault;
        _declaration = previousDeclaration;
    }

    override void visit(const ConditionalDeclaration node) {
        const condition = node.compileCondition;
        const isUnittest = condition !is null && condition.versionCondition !is null
            && condition.versionCondition.token.type == tok!"unittest";
        const previous = _default;
        _default.isTest |= isUnittest;
        if (condition !is null) {
            visit(condition);
        }
        foreach (declaration; node.trueDeclarations) {
            if (isUnittest) {
                _tests ~= regionOf(declaration);
            }
            visit(declaration);
        }
        _default = previous;
        foreach (declaration; node.falseDeclarations) {
            visit(declaration);
        }
        _default = previous;
    }

    override void visit(const VersionCondition node) {
        _skipped ~= regionOf(node);
    }

    override void visit(const VersionSpecification node) {
        _skipped ~= regionOf(node);
    }

    override void visit(const DebugCondition node) {
        _skipped ~= regionOf(node);
    }

    override void visit(const DebugSpecification node) {
        _skipped ~= regionOf(node);
    }

    override void visit(const LinkageAttribute node) {
        _skipped ~= regionOf(node);
    }

    override void visit(const ImportDeclaration node) {
        _skipped ~= regionOf(node);
        _isPublicImport = _modifiers.isExplicitlyPublic;
        foreach (import_; node.singleImports) {
            declareImport(import_, node);
        }
        if (node.importBindings is null) {
            return;
        }
        const source = node.importBindings.singleImport;
        declareImport(source, node);
        foreach (binding; node.importBindings.importBinds) {
            const target = binding.right.text.length ? binding.right.text : binding.left.text;
            const index = declare(binding.left, SymbolKind.import_, null,
                "import " ~ chain(source.identifierChain) ~ " : " ~ target.idup);
            setImport(index, target);
        }
    }

    private void declareImport(const SingleImport node, const ImportDeclaration declaration) {
        if (node is null || node.identifierChain is null) {
            return;
        }
        const name = chain(node.identifierChain);
        _unit.imports ~= name;
        if (node.rename.text.length) {
            setImport(declare(node.rename, SymbolKind.import_, null,
                "import " ~ node.rename.text.idup ~ " = " ~ name), null);
        }
    }

    private void setImport(int index, string target) {
        if (index < 0) {
            return;
        }
        auto declaration = &_unit.declarations[index];
        declaration.target = target.idup;
        if (!_isPublicImport) {
            declaration.visibility = Visibility.private_;
        }
    }

    private static string chain(const IdentifierChain node) {
        return node.identifiers.map!(token => token.text).join(".").idup;
    }

    override void visit(const Unittest node) {
        _tests ~= regionOf(node);
        const previous = _isTest;
        _isTest = true;
        inFunction(node);
        _isTest = previous;
    }

    private void inFunction(Node)(const Node node) {
        const previousDefault = _default;
        _default = Modifiers.init;
        _modifiers = _default;
        inScope(ScopeKind.function_, node, { node.accept(this); });
        _default = previousDefault;
    }

    override void visit(const Destructor node) { inFunction(node); }
    override void visit(const Postblit node) { inFunction(node); }
    override void visit(const Invariant node) { inFunction(node); }
    override void visit(const StaticConstructor node) { inFunction(node); }
    override void visit(const StaticDestructor node) { inFunction(node); }
    override void visit(const SharedStaticConstructor node) { inFunction(node); }
    override void visit(const SharedStaticDestructor node) { inFunction(node); }

    // Types

    private void declareAggregate(Node)(const Node node, SymbolKind kind, const BaseClassList list = null) {
        string[] bases;
        if (list !is null) {
            foreach (base; list.items) {
                // The last identifier that does not belong to template arguments
                string name;
                foreach (ref token; base.tokens) {
                    if (token.type == tok!"!") {
                        break;
                    }
                    if (token.type == tok!"identifier") {
                        name = token.text.idup;
                    }
                }
                bases ~= name;
            }
        }
        const index = declare(node.name, kind, node.comment, signatureUntil(node.structBody, node));
        declareWithBody(index, ScopeKind.aggregate, node, bases, { node.accept(this); });
    }

    override void visit(const ClassDeclaration node) {
        declareAggregate(node, SymbolKind.class_, node.baseClassList);
    }

    override void visit(const InterfaceDeclaration node) {
        declareAggregate(node, SymbolKind.interface_, node.baseClassList);
    }

    override void visit(const StructDeclaration node) {
        if (node.name.text.length == 0) {
            node.accept(this); // Members of anonymous structs belong to the outer type
            return;
        }
        declareAggregate(node, SymbolKind.struct_);
    }

    override void visit(const UnionDeclaration node) {
        if (node.name.text.length == 0) {
            node.accept(this);
            return;
        }
        declareAggregate(node, SymbolKind.union_);
    }

    override void visit(const TemplateDeclaration node) {
        const first = node.declarations.length ? node.declarations[0] : null;
        auto signature = signatureUntil(first, node);
        if (signature.length && signature[$ - 1] == '{') {
            signature = signature[0 .. $ - 1].strip;
        }
        const index = declare(node.name, SymbolKind.template_, node.comment, signature);
        declareWithBody(index, ScopeKind.aggregate, node, null, { node.accept(this); });
    }

    override void visit(const EponymousTemplateDeclaration node) {
        const index = declare(node.name, SymbolKind.constant, node.comment, signatureUntil(null, node));
        declareWithBody(index, ScopeKind.function_, node, null, { node.accept(this); });
    }

    override void visit(const EnumDeclaration node) {
        const index = declare(node.name, SymbolKind.enum_, node.comment, signatureUntil(node.enumBody, node));
        declareWithBody(index, ScopeKind.aggregate, node, null, { node.accept(this); });
    }

    override void visit(const EnumMember node) {
        declare(node.name, SymbolKind.enumMember, node.comment, textBetween(regionOf(node).start, regionOf(node).end));
        node.accept(this);
    }

    override void visit(const AnonymousEnumMember node) {
        declare(node.name, isInFunction ? SymbolKind.localVariable : SymbolKind.constant, node.comment,
            "enum " ~ textBetween(regionOf(node).start, regionOf(node).end));
        node.accept(this);
    }

    // Functions

    override void visit(const FunctionDeclaration node) {
        applyMemberAttributes(node.memberFunctionAttributes);
        const kind = scopeKind == ScopeKind.aggregate ? SymbolKind.method : SymbolKind.function_;
        const index = declare(node.name, kind, node.comment, signatureUntil(node.functionBody, node));
        if (index >= 0) {
            _unit.declarations[index].hasBody = hasBody(node.functionBody);
            _unit.hasMain |= node.name.text == "main" && _scope == 0;
        }
        declareWithBody(index, ScopeKind.function_, node, null, { node.accept(this); });
    }

    override void visit(const Constructor node) {
        const index = declare("this", node.line, SymbolKind.constructor, node.comment,
            signatureUntil(node.functionBody, node));
        _unit.declarations[index].hasBody = hasBody(node.functionBody);
        declareWithBody(index, ScopeKind.function_, node, null, { node.accept(this); });
    }

    private static bool hasBody(const FunctionBody node) {
        if (node is null || node.missingFunctionBody !is null) {
            return false;
        }
        // Derived classes override methods with an empty body
        const block = node.specifiedFunctionBody is null ? null : node.specifiedFunctionBody.blockStatement;
        return block is null || block.declarationsAndStatements !is null;
    }

    override void visit(const FunctionLiteralExpression node) {
        const previousDefault = _default;
        const previousLambda = _inLambda;
        const previousDepth = _typeDepth;
        _default = Modifiers.init;
        _modifiers = _default;
        _inLambda = true;
        _typeDepth = 0;
        inScope(ScopeKind.function_, node, {
            if (node.identifier.text.length) {
                declareLambdaParameter(node.identifier);
            }
            node.accept(this);
        });
        _typeDepth = previousDepth;
        _inLambda = previousLambda;
        _default = previousDefault;
    }

    private void declareLambdaParameter(ref const Token name) {
        const index = declare(name, SymbolKind.parameter, null, name.text.idup);
        if (index >= 0) {
            _unit.declarations[index].requirement = "required by signature";
        }
    }

    override void visit(const Parameters node) {
        // Names in here belong to the function, but not those of nested bodies
        node.accept(this);
    }

    override void visit(const FunctionBody node) {
        const previous = _inLambda;
        _inLambda = false;
        node.accept(this);
        _inLambda = previous;
    }

    override void visit(const SpecifiedFunctionBody node) {
        const previous = _inLambda;
        _inLambda = false;
        node.accept(this);
        _inLambda = previous;
    }

    override void visit(const Parameter node) {
        if (_typeDepth > 0) {
            _ignored[node.name.index] = true;
        } else if (_inLambda) {
            if (node.name.text.length) {
                declareLambdaParameter(node.name);
            } else if (node.tokens.length == 1 && node.tokens[0].type == tok!"identifier") {
                // The parser takes the name in `(a, b) => a + b` for a type
                declareLambdaParameter(node.tokens[0]);
            }
        } else if (node.name.text.length) {
            declare(node.name, SymbolKind.parameter, null, textBetween(regionOf(node).start, regionOf(node).end));
        }
        _typeDepth++;
        if (node.type !is null) {
            visit(node.type);
        }
        _typeDepth--;
        if (node.default_ !is null) {
            dynamicDispatch(node.default_);
        }
    }

    override void visit(const TypeSuffix node) {
        _typeDepth++;
        node.accept(this);
        _typeDepth--;
    }

    override void visit(const TemplateTypeParameter node) { declareTemplateParameter(node); }
    override void visit(const TemplateAliasParameter node) { declareTemplateParameter(node); }
    override void visit(const TemplateValueParameter node) { declareTemplateParameter(node); }
    override void visit(const TemplateTupleParameter node) { declareTemplateParameter(node); }

    private void declareTemplateParameter(Node)(const Node node) {
        if (_typeDepth == 0) {
            declare(node.identifier, SymbolKind.templateParameter, null,
                textBetween(regionOf(node).start, regionOf(node).end));
        }
        node.accept(this);
    }

    override void visit(const IsExpression node) {
        // Its template parameters are only visible in some branches
        _typeDepth++;
        node.accept(this);
        _typeDepth--;
    }

    // Variables

    override void visit(const VariableDeclaration node) {
        applyStorageClasses(node.storageClasses);
        const modifiers = _modifiers;
        bool isConstant;
        foreach (class_; node.storageClasses) {
            isConstant |= class_.token.type == tok!"enum";
        }
        const kind = isConstant && !isInFunction ? SymbolKind.constant : variableKind;
        const signature = signatureUntil(null, node);
        foreach (declarator; node.declarators) {
            _modifiers = modifiers;
            declare(declarator.name, kind, declarator.comment.length ? declarator.comment : node.comment, signature);
        }
        if (node.autoDeclaration !is null) {
            foreach (part; node.autoDeclaration.parts) {
                _modifiers = modifiers;
                declare(part.identifier, kind, node.comment, signature);
            }
        }
        node.accept(this);
    }

    override void visit(const Declarator node) {
        withTemplateParameters(node, node.templateParameters);
    }

    override void visit(const AutoDeclarationPart node) {
        withTemplateParameters(node, node.templateParameters);
    }

    override void visit(const AliasDeclaration node) {
        applyStorageClasses(node.storageClasses);
        const modifiers = _modifiers;
        const kind = SymbolKind.alias_;
        const signature = signatureUntil(null, node);
        foreach (initializer; node.initializers) {
            _modifiers = modifiers;
            declare(initializer.name, kind, node.comment, signature);
        }
        if (node.declaratorIdentifierList !is null) {
            foreach (ref name; node.declaratorIdentifierList.identifiers) {
                _modifiers = modifiers;
                declare(name, kind, node.comment, signature);
            }
        }
        // Parameters in here are part of a function type
        _typeDepth++;
        node.accept(this);
        _typeDepth--;
    }

    override void visit(const AliasInitializer node) {
        const previous = _typeDepth;
        _typeDepth = 0;
        inScope(ScopeKind.block, node, {
            if (node.templateParameters !is null) {
                visit(node.templateParameters);
            }
            _typeDepth = 1;
            if (node.type !is null) {
                visit(node.type);
            }
            if (node.parameters !is null) {
                visit(node.parameters);
            }
            if (node.functionLiteralExpression !is null) {
                visit(node.functionLiteralExpression);
            }
        });
        _typeDepth = previous;
    }

    private void withTemplateParameters(Node)(const Node node, const TemplateParameters parameters) {
        if (parameters is null) {
            node.accept(this);
        } else {
            inScope(ScopeKind.function_, node, { node.accept(this); });
        }
    }

    // Statements

    override void visit(const BlockStatement node) { inBlock(node); }
    override void visit(const ForStatement node) { inBlock(node); }
    override void visit(const ForeachStatement node) { inBlock(node); }
    override void visit(const IfStatement node) { inBlock(node); }
    override void visit(const WhileStatement node) { inBlock(node); }

    override void visit(const Catch node) {
        inScope(ScopeKind.block, node, {
            _modifiers = Modifiers.init;
            if (node.identifier.text.length) {
                declare(node.identifier, SymbolKind.localVariable, null, "catch " ~ node.identifier.text.idup);
            }
            node.accept(this);
        });
    }

    private void inBlock(Node)(const Node node) {
        inScope(ScopeKind.block, node, { node.accept(this); });
    }

    override void visit(const ForeachTypeList node) {
        _hasSeveralLoopVariables = node.items.length > 1;
        node.accept(this);
        _hasSeveralLoopVariables = false;
    }

    override void visit(const ForeachType node) {
        _modifiers = Modifiers.init;
        const index = declare(node.identifier, SymbolKind.localVariable, null,
            "foreach " ~ textBetween(regionOf(node).start, regionOf(node).end));
        if (index >= 0 && !_hasSeveralLoopVariables) {
            _unit.declarations[index].requirement = "required by the loop";
        }
        node.accept(this);
    }

    override void visit(const IfCondition node) {
        if (node.identifier.text.length) {
            _modifiers = Modifiers.init;
            declare(node.identifier, SymbolKind.localVariable, null,
                textBetween(regionOf(node).start, regionOf(node).end));
        }
        node.accept(this);
    }

    override void visit(const WithStatement node) {
        _withs ~= regionOf(node);
        node.accept(this);
    }

    override void visit(const LabeledStatement node) {
        _ignored[node.identifier.index] = true;
        node.accept(this);
    }

    override void visit(const TemplateMixinExpression node) {
        if (node.identifier.text.length) {
            _ignored[node.identifier.index] = true;
        }
        node.accept(this);
    }

    override void visit(const MixinExpression node) {
        _generators ~= regionOf(node);
        node.accept(this);
    }

    override void visit(const MixinDeclaration node) {
        if (node.mixinExpression !is null) {
            _generators ~= regionOf(node);
        }
        node.accept(this);
    }

    override void visit(const TraitsExpression node) {
        _generators ~= regionOf(node);
        node.accept(this);
    }

    // Occurrences

    private void collectOccurrences() {
        auto order = new int[_unit.scopes.length];
        foreach (index, ref entry; order) {
            entry = cast(int) index;
        }
        order.sort!((a, b) => _unit.scopes[a].start != _unit.scopes[b].start
            ? _unit.scopes[a].start < _unit.scopes[b].start
            : _unit.scopes[a].end != _unit.scopes[b].end ? _unit.scopes[a].end > _unit.scopes[b].end : a < b);

        const isSkipped = mark(_skipped);
        const isTest = mark(_tests);
        const isInWith = mark(_withs);
        const isGenerator = mark(_generators);
        int current;
        size_t next = 1;
        foreach (index, ref token; _tokens) {
            while (_unit.scopes[current].end <= token.index) {
                current = _unit.scopes[current].parent;
            }
            while (next < order.length && _unit.scopes[order[next]].start <= token.index) {
                if (_unit.scopes[order[next]].end > token.index) {
                    current = order[next];
                }
                next++;
            }
            if (isSkipped[index]) {
                continue;
            }
            if (token.type == tok!"stringLiteral" && (isGenerator[index] || token.text.startsWith("q{"))) {
                const first = _unit.occurrences.length;
                addNames(_unit, token.text, token.index, token.line);
                foreach (ref occurrence; _unit.occurrences[first .. $]) {
                    occurrence.scopeIndex = current;
                    occurrence.isTest = isTest[index];
                }
                continue;
            }
            if (token.type != tok!"identifier" || token.index in _ignored) {
                continue;
            }
            addOccurrence(index, current, isTest[index], isInWith[index]);
        }
    }

    private void addOccurrence(size_t index, int scopeIndex, bool isTest, bool isInWith) {
        IdType typeAt(size_t distance) {
            return index >= distance ? _tokens[index - distance].type : tok!"";
        }

        const previous = typeAt(1);
        if (previous == tok!"goto" || previous == tok!"break" || previous == tok!"continue") {
            return;
        }
        Occurrence occurrence;
        occurrence.name = _tokens[index].text.idup;
        occurrence.offset = _tokens[index].index;
        occurrence.line = _tokens[index].line;
        occurrence.scopeIndex = scopeIndex;
        occurrence.isTest = isTest;
        occurrence.isInWith = isInWith;
        occurrence.isAddress = previous == tok!"&";
        if (previous == tok!".") {
            const before = typeAt(2);
            if (before == tok!"this") {
                occurrence.isQualified = true;
                occurrence.qualifier = "this";
                occurrence.isAddress = typeAt(3) == tok!"&";
            } else if (before == tok!"identifier") {
                occurrence.isQualified = true;
                // In `A!B.c` the qualifier is not B
                occurrence.qualifier = typeAt(3) == tok!"!" ? null : _tokens[index - 2].text.idup;
                occurrence.isAddress = typeAt(3) == tok!"&";
            } else if (isOperandEnd(before)) {
                occurrence.isQualified = true;
            } else {
                occurrence.scopeIndex = 0; // `.name` starts at the module
            }
        } else if (index + 1 < _tokens.length && _tokens[index + 1].type == tok!":") {
            // `name: value` in struct initializers and calls, or a key in an associative array
            if (previous == tok!"{" || previous == tok!"(") {
                occurrence.isQualified = true;
            } else if (previous == tok!",") {
                occurrence.isLoose = true;
            }
        }
        _unit.occurrences ~= occurrence;
    }

    private static bool isOperandEnd(IdType type) {
        switch (type) {
            case tok!")", tok!"]", tok!"}", tok!"super", tok!"$", tok!"stringLiteral", tok!"wstringLiteral",
                tok!"dstringLiteral", tok!"characterLiteral", tok!"intLiteral", tok!"uintLiteral", tok!"longLiteral",
                tok!"ulongLiteral", tok!"floatLiteral", tok!"doubleLiteral", tok!"realLiteral":
                return true;
            default:
                return isBasicType(type);
        }
    }

    /// For every token, whether it is inside of one of the regions.
    private bool[] mark(const Region[] regions) const {
        auto result = new bool[_tokens.length];
        foreach (region; regions) {
            const inside = tokensIn(region);
            if (inside.length) {
                const first = &inside[0] - &_tokens[0];
                result[first .. first + inside.length] = true;
            }
        }
        return result;
    }
}
