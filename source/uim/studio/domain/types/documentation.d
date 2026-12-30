module uim.studio.domain.types.documentation;

@safe:

/// Named part of a documentation comment, for example "Returns".
struct DocSection {
    string title;
    string text;
}

struct DocParameter {
    string name;
    string text;
}

/// Parsed documentation comment. Code blocks in texts are enclosed in lines of `---`.
struct Documentation {
    string text;
    DocParameter[] parameters;
    DocSection[] sections;

    bool isEmpty() const pure nothrow @nogc {
        return text.length == 0 && parameters.length == 0 && sections.length == 0;
    }
}
