module uim.studio.domain.types.debugging;

import uim.studio.domain.entities.report : Location;

@safe:

/// `inspect` reads the state again without moving the program.
enum DebugCommand { next, step, finish, continue_, pause, stop, inspect }

enum DebugStatus { paused, running, finished }

struct StackFrame {
    string name;
    Location location;     /// Without a file for code outside of the project
}

struct Variable {
    string name;
    string value;          /// JSON values as JSON, structs and classes as the name of their type
    Variable[] fields;     /// Of structs, classes and lists of them
    bool isMissing;        /// Whether the watched value does not exist here. The value says why.
    bool isChanged;        /// Whether the watched value differs from the last pause
}

enum maxWatches = 50;

/// Whether a text is the path of a value, for example `order.items[0].name` or `stock["x"]`.
/// Calls and assignments are not possible, because watching must not change the program.
bool isValuePath(string text) pure nothrow @nogc {
    import std.ascii : isAlpha, isAlphaNum, isDigit;

    if (text.length > 200) return false;
    size_t index;
    bool takeName() {
        if (index == text.length || !(isAlpha(text[index]) || text[index] == '_')) return false;
        while (index < text.length && (isAlphaNum(text[index]) || text[index] == '_')) index++;
        return true;
    }

    if (!takeName) return false;
    while (index < text.length) {
        const separator = text[index++];
        if (separator == '.') {
            if (!takeName) return false;
            continue;
        }
        if (separator != '[' || index == text.length) return false;
        if (text[index] == '"') {
            index++;
            while (index < text.length && text[index] != '"') {
                if (text[index] == '\\' || text[index] < ' ') return false;
                index++;
            }
            index++;
        } else {
            const start = index;
            while (index < text.length && isDigit(text[index])) index++;
            if (index == start || index - start > 9) return false;
        }
        if (index >= text.length || text[index++] != ']') return false;
    }
    return true;
}

/// Path of a field or an element.
string pathOf(string parent, string name) pure {
    return !parent.length || (name.length && name[0] == '[') ? parent ~ name : parent ~ "." ~ name;
}

/// What a debugged program looks like at the moment.
struct DebugState {
    string session;
    DebugStatus status;
    string reason;
    StackFrame[] frames;   /// Innermost first
    Variable[] variables;  /// Of the innermost frame
    Variable[] watches;    /// Values that the user has chosen
    string output;
}

unittest {
    foreach (good; ["a", "this.a_1", "a.b[0].c", `a["ä b"][2]`]) assert(isValuePath(good));
    foreach (bad; ["", "1", "a b", "a()", "a = 1", "a.", "a[b]", "a[\"\n\"]", `a["\"]`, "a\n", "$_shell", `a["`, `a["b"`, "a[", "a[1"])
        assert(!isValuePath(bad));
    assert(pathOf("a", "b") == "a.b" && pathOf("a", "[0]") == "a[0]" && pathOf("", "a") == "a");
}
