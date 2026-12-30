'use strict';
// Colors for data types, functions and identifiers. The modes of CodeMirror do not tell them apart.
{
  const introducesType = /^(struct|class|interface|union|extends|implements)$/;
  const moreTypes = /^(string|dstring|ptrdiff_t|noreturn)$/;
  // PascalCase, or a single letter as for template parameters. Constants in capitals are not types.
  const looksLikeType = /^_*([A-Z]\w*[a-z]\w*|[A-Z])$/;
  // Also template arguments as in `to!string(x)`, but not `a !is b` and `a != b`
  const call = {d: /^\s*(\(|!\s*(\(|(?!(is|in)\b)\w))/, javascript: /^\s*(\?\.)?\(/};

  for (const [mime, name] of [['text/x-d', 'd'], ['text/javascript', 'javascript'], ['text/typescript', 'javascript']]) {
    const original = CodeMirror.resolveMode(mime), wrapper = 'studio-' + mime.split('/')[1];
    const classify = (stream, previous, style) => {
      const word = stream.current(), isCall = stream.match(call[name], false);
      if (style === 'builtin') return 'type';
      if (style === 'atom') return name === 'd' && isCall ? 'function' : style;
      if (!/^(variable(-2)?|def|property)$/.test(style)) return style;
      if (introducesType.test(previous) || looksLikeType.test(word) || name === 'd' && moreTypes.test(word)) return 'type';
      return isCall ? 'function' : style;
    };
    CodeMirror.defineMode(wrapper, config => {
      const base = CodeMirror.getMode(config, original);
      return {...base,
        startState: column => Object.assign(base.startState(column), {previousWord: ''}),
        token(stream, state) {
          const style = base.token(stream, state);
          if (!stream.current().trim()) return style;
          const result = style ? classify(stream, state.previousWord, style) : style;
          state.previousWord = stream.current();
          return result;
        }};
    });
    CodeMirror.defineMIME(mime, wrapper);
  }
}
