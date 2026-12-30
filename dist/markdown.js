'use strict';
// Toolbar and preview for Markdown files. HTML in the text is shown as text, so a file cannot run scripts.
const markdown = (() => {
  const parser = markdownit({linkify: true}), preview = id('preview'), bar = id('markdown');
  const isMarkdown = () => language(p.active).mode === 'text/x-markdown';
  // Remember where a block comes from, to scroll both sides together
  parser.core.ruler.push('lines', state => {
    for (const token of state.tokens) if (token.map && token.nesting !== -1) token.attrSet('data-line', String(token.map[0]));
  });
  // Pictures would need requests to other servers, and projects only have text files
  parser.renderer.rules.image = (tokens, index) =>
    '<span class="picture">Bild: ' + parser.utils.escapeHtml(tokens[index].content || tokens[index].attrGet('src')) + '</span>';
  parser.renderer.rules.fence = (tokens, index) => {
    const token = tokens[index], name = token.info.trim().split(/\s+/)[0].toLowerCase();
    return '<pre data-line="' + token.map[0] + '"><code data-code="' + parser.utils.escapeHtml(name) + '">'
      + parser.utils.escapeHtml(token.content) + '</code></pre>\n';
  };

  /// Color the code of an element like in the editor.
  function colorize(element, mime) {
    const mode = CodeMirror.getMode({indentUnit: 4}, mime), state = CodeMirror.startState(mode);
    const lines = element.textContent.split('\n');
    element.replaceChildren();
    lines.forEach((line, index) => {
      if (index) element.append('\n');
      if (!line && mode.blankLine) mode.blankLine(state);
      const stream = new CodeMirror.StringStream(line);
      while (!stream.eol()) {
        const style = mode.token(stream, state), part = document.createElement('span');
        part.className = style ? 'cm-' + style.trim().split(/\s+/).join(' cm-') : '';
        part.textContent = stream.current();
        element.append(part);
        stream.start = stream.pos;
      }
    });
  }
  /// Identifier of a heading, like on GitHub.
  const slug = text => text.toLowerCase().replace(/[^\p{L}\p{N}\s_-]/gu, '').trim().replace(/\s/g, '-');

  function render() {
    if (preview.hidden) return;
    preview.innerHTML = parser.render(cm.getValue());
    const extensions = {javascript: 'js', typescript: 'ts', markdown: 'md'};
    for (const code of preview.querySelectorAll('[data-code]')) {
      const name = extensions[code.dataset.code] ?? code.dataset.code, mime = language('x.' + name).mode;
      if (mime) colorize(code, mime);
    }
    for (const item of preview.querySelectorAll('li')) {
      const text = item.firstChild?.nodeName === 'P' ? item.firstChild.firstChild : item.firstChild;
      const found = text?.nodeType === Node.TEXT_NODE && text.data.match(/^\[([ xX])\]\s/);
      if (!found) continue;
      const box = document.createElement('input');
      box.type = 'checkbox'; box.disabled = true; box.checked = found[1] !== ' ';
      text.data = text.data.slice(found[0].length);
      text.before(box, ' ');
      item.className = 'task';
    }
    const used = new Map();
    for (const heading of preview.querySelectorAll('h1,h2,h3,h4,h5,h6')) {
      const name = slug(heading.textContent), count = used.get(name) ?? 0;
      used.set(name, count + 1);
      heading.dataset.anchor = count ? name + '-' + count : name;
    }
    for (const link of preview.querySelectorAll('a')) {
      link.title = link.getAttribute('href');
      if (/^https?:/.test(link.title)) { link.target = '_blank'; link.rel = 'noopener noreferrer'; }
    }
  }
  preview.addEventListener('click', event => {
    const link = event.target.closest('a');
    if (!link || link.target) return;
    event.preventDefault();
    let [path, anchor] = link.getAttribute('href').split('#');
    try { path = decodeURIComponent(path); anchor = decodeURIComponent(anchor ?? ''); } catch { return; }
    if (path) {
      // Relative to the directory of this file
      const parts = path.startsWith('/') ? [] : p.active.split('/').slice(0, -1);
      for (const part of path.split('/')) if (part === '..') parts.pop(); else if (part && part !== '.') parts.push(part);
      const file = parts.join('/');
      if (!Object.hasOwn(p.files, file)) { id('state').textContent = 'Nicht im Projekt: ' + path; return; }
      openFile(file);
    }
    if (anchor) [...preview.querySelectorAll('[data-anchor]')].find(e => e.dataset.anchor === anchor)?.scrollIntoView();
  });

  function show(view) {
    if (view) { db.markdownView = view; save(); }
    const isActive = isMarkdown(), chosen = db.markdownView ?? 'split';
    bar.hidden = !isActive;
    preview.hidden = !isActive || chosen === 'edit';
    id('editor').hidden = isActive && chosen === 'preview';
    for (const b of bar.querySelectorAll('[data-view]')) {
      b.classList.toggle('on', b.dataset.view === chosen);
      b.setAttribute('aria-pressed', b.dataset.view === chosen);
    }
    for (const b of bar.querySelectorAll('[data-format]')) b.disabled = chosen === 'preview' || !!cm.getOption('readOnly');
    render();
    cm.refresh();
  }

  // Formatting
  /// Put marks around the selection, or remove them.
  function wrap(mark, placeholder) {
    const from = cm.getCursor('from'), to = cm.getCursor('to'), text = cm.getSelection(), size = mark.length;
    const outside = [{line: from.line, ch: from.ch - size}, {line: to.line, ch: to.ch + size}];
    if (from.ch >= size && cm.getRange(outside[0], from) === mark && cm.getRange(to, outside[1]) === mark) {
      cm.replaceRange(text, ...outside);
      cm.setSelection(outside[0], {line: to.line, ch: to.ch - (from.line === to.line ? size : 0)});
      return;
    }
    const content = text || placeholder, lines = content.split('\n');
    cm.replaceSelection(mark + content + mark);
    const start = {line: from.line, ch: from.ch + size};
    cm.setSelection(start, {line: from.line + lines.length - 1, ch: lines.at(-1).length + (lines.length === 1 ? start.ch : 0)});
  }
  /// Put a mark at the start of all selected lines, or remove it.
  function prefix(pattern, markOf) {
    const from = cm.getCursor('from').line, end = cm.getCursor('to'), to = end.ch === 0 && end.line > from ? end.line - 1 : end.line;
    const lines = [];
    for (let i = from; i <= to; i++) lines.push(cm.getLine(i));
    const isMarked = lines.every(line => pattern.test(line));
    const changed = lines.map((line, i) => isMarked ? line.replace(pattern, '') : markOf(i) + line.replace(pattern, ''));
    cm.replaceRange(changed.join('\n'), {line: from, ch: 0}, {line: to, ch: cm.getLine(to).length});
    cm.setSelection({line: from, ch: from === to ? changed[0].length : 0}, {line: to, ch: changed.at(-1).length});
  }
  /// Insert a block with empty lines around it.
  function insert(block, selected) {
    const {line} = cm.getCursor('to'), isEmpty = !cm.getLine(line).trim();
    const before = isEmpty ? (line && cm.getLine(line - 1).trim() ? '\n' : '') : '\n\n';
    const start = cm.indexFromPos({line, ch: cm.getLine(line).length}) + before.length + block.indexOf(selected);
    cm.replaceRange(before + block + '\n', {line, ch: cm.getLine(line).length});
    cm.setSelection(cm.posFromIndex(start), cm.posFromIndex(start + selected.length));
  }
  const formats = {
    heading() {
      const {line} = cm.getCursor(), text = cm.getLine(line), level = text.match(/^(#{0,6})\s?/)[1].length;
      const mark = level >= 3 ? '' : '#'.repeat(level + 1) + ' ';
      cm.replaceRange(mark + text.replace(/^#{1,6}\s+/, ''), {line, ch: 0}, {line, ch: text.length});
    },
    bold: () => wrap('**', 'fett'),
    italic: () => wrap('*', 'kursiv'),
    strike: () => wrap('~~', 'durchgestrichen'),
    code() {
      if (cm.getSelection().includes('\n')) cm.replaceSelection('```d\n' + cm.getSelection().replace(/\n$/, '') + '\n```');
      else wrap('`', 'code');
    },
    link() {
      const text = cm.getSelection() || 'Text', from = cm.getCursor('from');
      cm.replaceSelection('[' + text + '](https://)');
      const {line, ch} = cm.getCursor();
      cm.setSelection(text === 'Text' ? {line: from.line, ch: from.ch + 1} : {line, ch: ch - 9},
        text === 'Text' ? {line: from.line, ch: from.ch + 5} : {line, ch: ch - 1});
    },
    list: () => prefix(/^\s*[-*+]\s+(?!\[[ xX]\])/, () => '- '),
    numbers: () => prefix(/^\s*\d+[.)]\s+/, i => i + 1 + '. '),
    tasks: () => prefix(/^\s*[-*+]\s+\[[ xX]\]\s+/, () => '- [ ] '),
    quote: () => prefix(/^>\s?/, () => '> '),
    table: () => insert('| Spalte 1 | Spalte 2 |\n| --- | --- |\n| Wert | Wert |', 'Spalte 1')
  };
  function format(name) {
    if (!isMarkdown() || cm.getOption('readOnly') || id('editor').hidden) return CodeMirror.Pass;
    cm.operation(formats[name]);
    cm.focus();
  }
  bar.addEventListener('click', event => {
    const {format: name, view} = event.target.closest('button')?.dataset ?? {};
    if (name) format(name); else if (view) show(view);
  });
  const keys = {};
  for (const [key, name] of [['B', 'bold'], ['I', 'italic'], ['K', 'link']])
    for (const modifier of ['Ctrl-', 'Cmd-']) keys[modifier + key] = () => format(name);
  cm.addKeyMap(keys);

  let waiting = 0;
  cm.on('change', () => { clearTimeout(waiting); waiting = setTimeout(render, 150); });
  cm.on('scroll', () => {
    if (preview.hidden || id('editor').hidden) return;
    const {top, height, clientHeight} = cm.getScrollInfo();
    if (top + clientHeight >= height - 2 && top) { preview.scrollTop = preview.scrollHeight; return; }
    const line = cm.lineAtHeight(top, 'local');
    let before = null, after = null;
    for (const block of preview.querySelectorAll('[data-line]')) {
      if (Number(block.dataset.line) <= line) before = block; else { after = block; break; }
    }
    const place = block => block.getBoundingClientRect().top - preview.getBoundingClientRect().top + preview.scrollTop;
    if (!before) { preview.scrollTop = 0; return; }
    const start = Number(before.dataset.line), share = after ? (line - start) / (Number(after.dataset.line) - start) : 0;
    preview.scrollTop = place(before) + (after ? share * (place(after) - place(before)) : 0) - 12;
  });
  document.addEventListener('fileopen', () => show());
  show();
  return {slug, colorize};
})();
