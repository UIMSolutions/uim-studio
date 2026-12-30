module uim.studio.infrastructure.clients.text;

/// Text from an external program. Invalid UTF-8 is replaced.
string toText(const(ubyte)[] data) {
    import std.encoding : sanitize;

    return sanitize(cast(string) data.idup);
}

unittest {
    import std.utf : validate;

    const text = toText([0x61, 0xff, 0xc3, 0xa4]);
    validate(text);
    assert(text[0] == 'a' && text[$ - 2 .. $] == "ä");
}
