module uim.studio.domain.services.ddoc;

import std.algorithm : canFind, countUntil, startsWith;
import std.array : join, replace;
import std.ascii : isAlphaNum;
import std.string : indexOf, splitLines, strip, stripRight, toLower;
import uim.studio.domain.types.documentation;

@safe:

private immutable string[] knownSections = [
    "params", "returns", "throws", "see_also", "example", "examples", "note", "notes", "bugs", "deprecated",
    "author", "authors", "date", "license", "copyright", "version", "history", "standards", "warning",
    "complexity", "preconditions", "postconditions", "remarks", "since", "macros", "todo"
];

/// Split a documentation comment into its text, parameters and sections.
Documentation parseDocumentation(string comment) pure {
    Documentation result;
    string title;
    string[] lines;

    void finish() {
        const text = lines.join("\n").trimLines;
        lines = null;
        switch (title.toLower) {
            case "":
                result.text = text.expandMacros;
                break;
            case "macros":
                break;
            case "params":
                result.parameters ~= parseParameters(text);
                break;
            default:
                if (text.length) {
                    result.sections ~= DocSection(title.replace("_", " "), text.expandMacros);
                }
        }
    }

    bool isCode;
    foreach (line; comment.splitLines) {
        const content = line.strip;
        if (content.isCodeFence) {
            isCode = !isCode;
            lines ~= "---";
            continue;
        }
        if (!isCode) {
            const colon = content.indexOf(':');
            if (colon > 0 && knownSections.canFind(content[0 .. colon].toLower)
                && (colon + 1 == content.length || content[colon + 1] == ' ')) {
                finish();
                title = content[0 .. colon];
                lines = [content[colon + 1 .. $].strip];
                continue;
            }
        }
        lines ~= line.stripRight;
    }
    if (isCode) {
        lines ~= "---";
    }
    finish();
    return result;
}

private bool isCodeFence(string line) pure {
    if (line.length < 3) {
        return false;
    }
    // Ddoc allows a language after the dashes
    return line.startsWith("---") || line.startsWith("```");
}

/// Remove empty lines at both ends.
private string trimLines(string text) pure {
    auto lines = text.splitLines;
    while (lines.length && lines[0].strip.length == 0) {
        lines = lines[1 .. $];
    }
    while (lines.length && lines[$ - 1].strip.length == 0) {
        lines = lines[0 .. $ - 1];
    }
    return lines.join("\n");
}

private DocParameter[] parseParameters(string text) pure {
    DocParameter[] result;
    foreach (line; text.splitLines) {
        const content = line.strip;
        const equals = content.indexOf('=');
        if (equals > 0 && isName(content[0 .. equals].strip)) {
            result ~= DocParameter(content[0 .. equals].strip, content[equals + 1 .. $].strip.expandMacros);
        } else if (result.length && content.length) {
            result[$ - 1].text ~= (result[$ - 1].text.length ? " " : "") ~ content.expandMacros;
        }
    }
    return result;
}

private bool isName(string text) pure nothrow @nogc {
    foreach (character; text) {
        if (!isAlphaNum(character) && character != '_' && character != '.') {
            return false;
        }
    }
    return text.length > 0;
}

/// Replace Ddoc macros with their readable content, for example `$(D foo)` with "foo".
string expandMacros(string text) pure {
    const start = text.indexOf("$(");
    if (start < 0) {
        return text;
    }
    size_t depth;
    foreach (index; start + 1 .. text.length) {
        if (text[index] == '(') {
            depth++;
        } else if (text[index] == ')' && --depth == 0) {
            return text[0 .. start] ~ expandMacro(text[start + 2 .. index]) ~ expandMacros(text[index + 1 .. $]);
        }
    }
    return text;
}

private string expandMacro(string content) pure {
    size_t length;
    while (length < content.length && (isAlphaNum(content[length]) || content[length] == '_')) {
        length++;
    }
    const name = content[0 .. length];
    const argument = content[length .. $].strip;
    const comma = argument.countUntil(',');
    switch (name) {
        case "LPAREN": return "(";
        case "RPAREN": return ")";
        case "DOLLAR": return "$";
        case "COMMA": return ",";
        case "REF", "MREF", "REF_ALTTEXT", "GLOSSARY":
            return comma < 0 ? argument : argument[0 .. comma].strip;
        case "LINK2", "HTTP", "HTTPS", "WEB":
            return comma < 0 ? argument
                : expandMacros(argument[comma + 1 .. $].strip) ~ " (" ~ argument[0 .. comma].strip ~ ")";
        default:
            return expandMacros(argument);
    }
}
