module uim.studio.domain.types.access;

/// Local resources that programs may use in addition to their own directory.
/// Comes from the configuration of the operator and never from a project.
struct Access {
    bool network;
    string[] readable;   /// Absolute paths of directories
    string[] writable;

    bool isEmpty() const @safe pure nothrow @nogc {
        return !network && !readable.length && !writable.length;
    }
}

/// How commands are kept away from the rest of the computer.
struct Protection {
    string name;
    bool isActive;
    Access access;       /// What programs get when this is requested
}
