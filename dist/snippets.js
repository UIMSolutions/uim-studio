'use strict';
// Snippets contain ${1:text} for places to fill in and ${0} for the final cursor position.
function parseSnippet(source) {
  const defaults = {}, stops = new Map();
  const pattern = /\$\{(\d{1,2})(?::([^}]*))?\}/g;
  for (const [, number, text] of source.matchAll(pattern)) defaults[number] ??= text;
  let text = '', end = 0;
  for (const match of source.matchAll(pattern)) {
    text += source.slice(end, match.index);
    end = match.index + match[0].length;
    const from = text.length, number = Number(match[1]);
    text += defaults[match[1]] ?? '';
    if (!stops.has(number)) stops.set(number, []);
    stops.get(number).push([from, text.length]);
  }
  text += source.slice(end);
  if (!stops.has(0)) stops.set(0, [[text.length, text.length]]);
  // Zero comes last
  const order = [...stops.keys()].sort((a, b) => (a || Infinity) - (b || Infinity));
  return {text, stops: order.map(number => stops.get(number))};
}

/// Lets the tab key of an editor expand snippets and visit their places.
function enableSnippets(editor, find) {
  let active = null;
  function finish() {
    if (active) for (const group of active.groups) for (const marker of group) marker.clear();
    active = null;
  }
  function next() {
    const group = active.groups[++active.index].map(marker => marker.find()).filter(Boolean);
    if (active.index === active.groups.length - 1) finish();
    if (group.length) editor.setSelections(group.map(range => ({anchor: range.from, head: range.to})));
  }
  function isInside() {
    const cursor = editor.getCursor();
    return active.doc === editor.getDoc() && active.groups[active.index].some(marker => {
      const range = marker.find();
      return range && CodeMirror.cmpPos(range.from, cursor) <= 0 && CodeMirror.cmpPos(cursor, range.to) <= 0;
    });
  }
  function insert(source, from = editor.getCursor('from'), to = editor.getCursor('to')) {
    finish();
    const doc = editor.getDoc(), indent = doc.getLine(from.line).slice(0, from.ch).match(/^\s*/)[0];
    const {text, stops} = parseSnippet(source.replace(/\n(?!\n)/g, '\n' + indent));
    editor.operation(() => {
      doc.replaceRange(text, from, to);
      const start = doc.indexFromPos(from);
      const groups = stops.map(group => group.map(([a, b]) => doc.markText(doc.posFromIndex(start + a),
        doc.posFromIndex(start + b), {inclusiveLeft: true, inclusiveRight: true, clearWhenEmpty: false})));
      active = {doc, groups, index: -1};
      next();
    });
    editor.focus();
  }
  editor.addKeyMap({
    Tab() {
      if (active && isInside()) return next();
      finish();
      if (editor.somethingSelected() || editor.listSelections().length > 1) return CodeMirror.Pass;
      const cursor = editor.getCursor();
      const word = editor.getLine(cursor.line).slice(0, cursor.ch).match(/(?<![\w.])[A-Za-z]\w*$/)?.[0];
      const source = word && find(word);
      if (!source) return CodeMirror.Pass;
      insert(source, {line: cursor.line, ch: cursor.ch - word.length}, cursor);
    },
    Esc() {
      if (!active) return CodeMirror.Pass;
      finish();
      editor.setCursor(editor.getCursor());
    }
  });
  return insert;
}
