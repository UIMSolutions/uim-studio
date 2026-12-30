module uim.studio.domain.types.workspace;

import std.ascii : isAlphaNum, isLower, isDigit;
import std.string : split;
import uim.foundation.core.typedidentifier : TypedIdentifier;

alias WorkspaceId = TypedIdentifier!("studio.workspace", string);
enum maxBytes = 1_048_576;

@safe pure:

bool validName(string name) {
    if (!name.length || name.length > 32 || !isLower(name[0]) || name == "constructor")
        return false;
    foreach (char c; name)
        if (!isLower(c) && !isDigit(c) && c != '-') return false;
    return true;
}

bool validPath(string path) {
    if (path.length > 120 || path == "__proto__" || path == "constructor") return false;
    foreach (part; path.split("/")) {
        if (!part.length || (!isAlphaNum(part[0]) && part[0] != '_')) return false;
        foreach (char c; part)
            if (!isAlphaNum(c) && c != '_' && c != '-' && c != '.') return false;
    }
    return path.length != 0;
}

unittest {
    assert(validName("neko-1") && validPath("source/domain/material.d"));
    foreach (s; ["../x", "/tmp", "a//b", "a/..", "a\\b", "a:b", "<img>", "__proto__", ""])
        assert(!validPath(s));
    assert(!validName("../x") && !validName("constructor"));
}
