const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { Script, createContext } = require('node:vm');

const context = createContext({});
new Script(fs.readFileSync('dist/search.js', 'utf8')).runInContext(context);
const plain = value => JSON.parse(JSON.stringify(value));
const find = (text, wanted, options = {}) =>
  plain(context.findMatches(text, context.searchPattern(wanted, options), options)).map(m => [m.line, m.column, text.slice(m.from, m.to)]);

test('text is found with its position', () => {
  assert.deepEqual(find('ab\n\nAb ab', 'ab'), [[0, 0, 'ab'], [2, 0, 'Ab'], [2, 3, 'ab']]);
  assert.deepEqual(find('ab Ab', 'ab', { isCase: true }), [[0, 0, 'ab']]);
  assert.deepEqual(find('a.b axb', 'a.b'), [[0, 0, 'a.b']]);
  assert.deepEqual(find('über überall x_über', 'über', { isWord: true }), [[0, 0, 'über']]);
  assert.deepEqual(find('a1\nb22', '^\\w\\d+$', { isRegex: true }), [[0, 0, 'a1'], [1, 0, 'b22']]);
  assert.deepEqual(find('a\nb c', 'a\\nb', { isRegex: true }), [[0, 0, 'a\nb']]);
  assert.deepEqual(find('abc', 'x*', { isRegex: true }), []);
  assert.equal(find('aaaa', 'a', { limit: 2 }).length, 2);
  for (const bad of ['(', ')(', '[']) assert.throws(() => context.searchPattern(bad, { isRegex: true, isWord: true }), { name: 'SyntaxError' });
});

test('replacements use groups only with regular expressions', () => {
  const replace = (text, wanted, replacement, isRegex = true) =>
    context.findMatches(text, context.searchPattern(wanted, { isRegex }), { replacement, isRegex })[0].replacement;
  assert.equal(replace('f(a, b)', '(\\w), (\\w)', '$2, $1$3$$'), 'b, a$3$');
  assert.equal(replace('ab', '(?<x>a)b', '$<x>\\n[$&]\\t$12'), 'a\n[ab]\ta2');
  assert.equal(replace('a', 'a', '$1\\n$&', false), '$1\\n$&');
});

test('files are sorted by directory, age and size', () => {
  const files = [{ path: 'b/a.d', size: 5, time: 10 }, { path: 'z.d', size: 1, time: 0 }, { path: 'a/z.d', size: 9, time: 30 }, { path: 'a/c.d', size: 5, time: 20 }];
  const order = (key, isReversed) => context.sortFiles(files, key, isReversed).map(file => file.path).join(' ');
  assert.equal(order('directory'), 'z.d a/c.d a/z.d b/a.d');
  assert.equal(order('directory', true), 'b/a.d a/z.d a/c.d z.d');
  assert.equal(order('age'), 'a/z.d a/c.d b/a.d z.d');
  assert.equal(order('age', true), 'b/a.d a/c.d a/z.d z.d');
  assert.equal(order('size'), 'a/z.d a/c.d b/a.d z.d');
  assert.deepEqual(['a/B.D', 'Makefile', '.gitignore', 'x.tar.gz'].map(context.fileType), ['d', '', '', 'gz']);
});
