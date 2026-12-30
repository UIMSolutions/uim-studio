module uim.studio.domain.tests.ddoc;

version (unittest):

import uim.studio.domain.services.ddoc;
import uim.studio.domain.types.documentation;

unittest {
    const result = parseDocumentation("Adds $(D a) and $(REF b, std,math).\n\nNote: this is $(LPAREN)fast$(RPAREN)\n"
        ~ "Params:\n  a = first\n      value\n  b = second\nReturns: the sum\nExample:\n---\nReturns: no section\n---");
    assert(result.text == "Adds a and b.");
    assert(result.parameters == [DocParameter("a", "first value"), DocParameter("b", "second")]);
    assert(result.sections == [DocSection("Note", "this is (fast)"), DocSection("Returns", "the sum"),
            DocSection("Example", "---\nReturns: no section\n---")]);
}

unittest {
    assert(parseDocumentation("").isEmpty);
    assert(expandMacros("$(B a $(I b)) $(LINK2 http://x, text)") == "a b text (http://x)");
    assert(expandMacros("broken $(B a") == "broken $(B a");
    // A URL or a sentence is not a section
    assert(parseDocumentation("See http://example.org\nUse it like this: x").sections.length == 0);
}
