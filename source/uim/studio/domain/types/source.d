module uim.studio.domain.types.source;

import uim.studio.domain.enumerations.symbols;

@safe:

/// Region of a source file in which declared names are visible.
struct Scope {
    size_t start;        /// Byte offset
    size_t end;          /// Byte offset after the last character
    int parent = -1;
    ScopeKind kind;
    int owner = -1;      /// Index of the declaration that opened it
    string[] bases;      /// Names of base classes and interfaces
}

/// A declared name.
struct Declaration {
    string name;
    SymbolKind kind;
    Visibility visibility = Visibility.public_; /// Limited by the visibility of its parents
    Visibility ownVisibility = Visibility.public_; /// As written, without its parents
    int scopeIndex;      /// Scope in which the name is visible
    int owner = -1;      /// Index of the enclosing declaration
    size_t start;        /// Region in which references are recursion and not usage
    size_t end;
    size_t line;
    string signature;
    string comment;      /// Ddoc text without comment characters
    string target;       /// Imports only: name of the imported symbol
    bool isLocal;        /// Declared inside of a function
    bool isTest;
    bool isOverride;
    bool isExternal;     /// extern(C) and similar, or export
    bool hasAttribute;   /// Has a user-defined attribute
    bool hasBody = true;
    string requirement;  /// Why the syntax needs the name even if nothing uses it
}

/// An identifier in the code that refers to a declaration.
struct Occurrence {
    string name;
    string qualifier;    /// `a` in `a.name`, if it is a simple name
    size_t offset;
    size_t line;
    int scopeIndex;
    bool isQualified;    /// Follows a dot
    bool isTest;
    bool isLoose;        /// From generated code or templates, scopes are unknown
    bool isInWith;
    bool isAddress;      /// `&name`
}

/// Location of a syntax error or another problem with a file.
struct Problem {
    string file;
    size_t line;
    string message;
}

/// Everything the analysis needs to know about one source file.
struct SourceUnit {
    string moduleName;
    string file;         /// Relative to the package
    string comment;
    size_t lines;
    bool isTest;
    bool isApi;          /// Part of a library, so public names can be used from outside
    bool isView;         /// Template file that only contains occurrences
    bool hasMain;
    Scope[] scopes;
    Declaration[] declarations;
    Occurrence[] occurrences;
    string[] imports;    /// Full module names
    Problem[] problems;
}

/// Text of a file that belongs to a package.
struct SourceFile {
    string path;         /// Relative to the package
    string text;
    string problem;      /// Set if the file could not be read
    bool isTest;
    bool isApi;
    bool isView;
}
