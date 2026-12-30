module uim.studio.infrastructure.clients.gdbprotocol;

import std.array : appender;
import std.ascii : isDigit;
import std.conv : to;
import std.json;

/// One line that gdb prints in its machine interface.
struct GdbRecord {
    uint token;        /// Number of the command that it answers, or 0
    char type = '\0';  /// `^` result, `*` state of the program, others are ignored
    string name;       /// For example "done", "error" or "stopped"
    JSONValue values;
}

/// Read a line. Lines that are not results or state changes have no type.
GdbRecord parseRecord(string line) {
    GdbRecord result;
    result.values = JSONValue.emptyObject;
    size_t index;
    while (index < line.length && index < 9 && isDigit(line[index])) index++;
    if (index == line.length || (line[index] != '^' && line[index] != '*')) return result;
    if (index) result.token = line[0 .. index].to!uint;
    result.type = line[index++];
    const start = index;
    while (index < line.length && line[index] != ',') index++;
    result.name = line[start .. index];
    auto parser = Parser(line, index);
    while (parser.accept(',')) {
        const name = parser.name;
        result.values[name] = parser.value;
    }
    return result;
}

private struct Parser {
    enum maxDepth = 32;
    string text;
    size_t index;
    uint depth;

    bool accept(char character) {
        if (index >= text.length || text[index] != character) return false;
        index++;
        return true;
    }

    string name() {
        const start = index;
        while (index < text.length && text[index] != '=') index++;
        const result = text[start .. index];
        accept('=');
        return result;
    }

    JSONValue value() {
        if (++depth > maxDepth) throw new Exception("gdb answer is nested too deeply");
        scope(exit) depth--;
        if (accept('"')) return JSONValue(quoted);
        if (accept('{')) {
            auto result = JSONValue.emptyObject;
            while (index < text.length && !accept('}')) {
                const key = name;
                result[key] = value;
                accept(',');
            }
            return result;
        }
        if (accept('[')) {
            JSONValue[] items;
            while (index < text.length && !accept(']')) {
                if (text[index] != '"' && text[index] != '{' && text[index] != '[') name(); // `frame={…}`
                items ~= value;
                accept(',');
            }
            return JSONValue(items);
        }
        throw new Exception("Unexpected answer of gdb");
    }

    private string quoted() {
        auto result = appender!(char[]);
        while (index < text.length && text[index] != '"') {
            char character = text[index++];
            if (character == '\\' && index < text.length) {
                character = text[index++];
                switch (character) {
                    case 'n': character = '\n'; break;
                    case 't': character = '\t'; break;
                    case 'r': character = '\r'; break;
                    case '0': .. case '7':
                        uint code = character - '0';
                        foreach (_; 0 .. 2)
                            if (index < text.length && text[index] >= '0' && text[index] <= '7')
                                code = code * 8 + text[index++] - '0';
                        character = cast(char) code;
                        break;
                    default: break;
                }
            }
            result ~= character;
        }
        accept('"');
        import uim.studio.infrastructure.clients.text;
        return toText(cast(const(ubyte)[]) result.data);
    }
}

unittest {
    auto stopped = parseRecord(`*stopped,reason="breakpoint-hit",frame={func="D main",args=[{name="n",value="\"\303\244\""}],line="5"}`);
    assert(stopped.type == '*' && stopped.name == "stopped" && stopped.token == 0);
    assert(stopped.values["frame"]["args"][0]["value"].str == `"ä"`);
    auto stack = parseRecord(`12^done,stack=[frame={level="0"},frame={level="1"}],empty=[],none={}`);
    assert(stack.token == 12 && stack.values["stack"].array.length == 2 && stack.values["empty"].array.length == 0);
    foreach (other; ["", "(gdb) ", "~\"text\"", "=thread-created,id=\"1\"", "123", "hello"])
        assert(parseRecord(other).type == '\0');
}
