const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { Script, createContext } = require('node:vm');

const context = createContext({ navigator: { userAgent: '', platform: '' }, document: { createElement: () => ({ setAttribute() {} , style: {} }), createRange: {} } });
context.window = context;
for (const file of ['vendor/codemirror.js', 'vendor/d.js', 'vendor/javascript.js', 'highlight.js'])
  new Script(fs.readFileSync('dist/' + file, 'utf8'), { filename: file }).runInContext(context);
const { CodeMirror } = context;

/// Words of a line with their style, without what has none.
function styles(mime, line) {
  const mode = CodeMirror.getMode({ indentUnit: 4 }, mime), state = CodeMirror.startState(mode);
  const stream = new CodeMirror.StringStream(line), result = [];
  while (!stream.eol()) {
    const style = mode.token(stream, state);
    if (style) result.push(stream.current() + ':' + style);
    stream.start = stream.pos;
  }
  return result.join(' ');
}

test('data types, functions and identifiers of D are told apart', () => {
  const d = line => styles('text/x-d', line);
  assert.equal(d('string name(uint count)'), 'string:type name:function uint:type count:variable');
  assert.equal(d('struct order { Item[] items; }'), 'struct:keyword order:type Item:type items:variable');
  assert.equal(d('auto x = to!string(y);'), 'auto:keyword x:variable =:operator to:function !:operator string:type y:variable');
  assert.equal(d('if (a !is b && c != d)'), 'if:keyword a:variable !:operator is:keyword b:variable &&:operator c:variable !=:operator d:variable');
  assert.equal(d('scope(exit) exit(MAX);'), 'scope:keyword exit:atom exit:function MAX:variable');
  assert.equal(d('T get(T)() // Item'), 'T:type get:function T:type // Item:comment');
});

test('functions and types of JavaScript are told apart', () => {
  assert.equal(styles('text/javascript', 'const a = b(new Item());'),
    'const:keyword a:def =:operator b:function new:keyword Item:type');
});
