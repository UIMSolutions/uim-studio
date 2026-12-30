module uim.studio.application.services.markdownrenderer;

import std.algorithm : canFind, max;
import std.array : appender, join, replace, replicate;
import std.string : splitLines;
import uim.studio.domain.entities.report;
import uim.studio.domain.enumerations.symbols;
import uim.studio.domain.types.documentation;

@safe:

/// Text or code of a documentation comment.
struct DocPart {
    bool isCode;
    string text;
}

/// Separate the code blocks of a documentation text, which are enclosed in lines of `---`.
DocPart[] splitCode(string text) pure {
    DocPart[] result;
    string[] lines;
    bool isCode;
    void finish() {
        if (lines.length) result ~= DocPart(isCode, lines.join("\n"));
        lines = null;
    }
    foreach (line; text.splitLines) {
        if (line == "---") {
            finish();
            isCode = !isCode;
        } else {
            lines ~= line;
        }
    }
    finish();
    return result;
}

/// Documentation of all modules as GitHub-flavored Markdown.
string renderMarkdown(string title, const Report report) {
    auto output = appender!string;
    output ~= "# " ~ escape(title) ~ "\n";
    foreach (ref module_; report.modules) {
        if (module_.isTest) continue;
        output ~= "\n## " ~ escape(module_.name) ~ "\n";
        render(output, module_.documentation);
        foreach (ref identifier; report.identifiers) {
            if (!identifier.isDocumented || identifier.file != module_.file) continue;
            output ~= "\n### " ~ escape(identifier.qualifiedName) ~ "\n";
            renderCode(output, identifier.signature);
            render(output, identifier.documentation);
        }
    }
    return output.data;
}

private void render(Output)(ref Output output, const Documentation documentation) {
    renderText(output, documentation.text);
    if (documentation.parameters.length) {
        output ~= "\n| Parameter | Bedeutung |\n|---|---|\n";
        foreach (parameter; documentation.parameters)
            output ~= "| " ~ escape(parameter.name) ~ " | " ~ escape(parameter.text).replace("|", "\\|") ~ " |\n";
    }
    foreach (section; documentation.sections) {
        output ~= "\n**" ~ escape(section.title) ~ "**\n";
        renderText(output, section.text);
    }
}

private void renderText(Output)(ref Output output, string text) {
    foreach (part; splitCode(text)) {
        if (part.isCode) renderCode(output, part.text);
        else output ~= "\n" ~ escape(part.text) ~ "\n";
    }
}

private void renderCode(Output)(ref Output output, string code) {
    size_t longest;
    size_t current;
    foreach (character; code) {
        current = character == '`' ? current + 1 : 0;
        longest = max(longest, current);
    }
    const fence = "`".replicate(max(3, longest + 1));
    output ~= "\n" ~ fence ~ "d\n" ~ code ~ "\n" ~ fence ~ "\n";
}

private string escape(string text) {
    auto output = appender!string;
    bool isLineStart = true;
    foreach (character; text) {
        if ("\\*_[]<>&`".canFind(character) || (isLineStart && "#+-=~".canFind(character))) output ~= '\\';
        output ~= character;
        if (character != ' ') isLineStart = character == '\n';
    }
    return output.data;
}

unittest {
    assert(splitCode("a\n---\nb\n---\nc") == [DocPart(false, "a"), DocPart(true, "b"), DocPart(false, "c")]);
    assert(escape("<img> a_b\n# x") == "\\<img\\> a\\_b\n\\# x");
}
