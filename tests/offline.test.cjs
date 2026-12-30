const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { Script } = require('node:vm');
const zip = require('../dist/vendor/fflate.js');

test('HTML loads only bundled scripts and styles', () => {
  const page = fs.readFileSync('dist/index.html', 'utf8');
  const paths = Array.from(page.matchAll(/(?:src|href)="([^"]+)"/g), m => m[1]);
  assert.ok(paths.includes('studio.js'));
  assert.ok(paths.includes('studio.css'));
  for (const path of paths) {
    assert.match(path, /^(vendor\/)?[a-z0-9.-]+\.(js|css)$/);
    const content = fs.readFileSync('dist/' + path, 'utf8');
    assert.ok(content.trim().length);
    if (path.endsWith('.js')) new Script(content, { filename: path });
  }
});

test('bundled archive codec preserves nested D files and Unicode', () => {
  const path = 'example/source/domain/material.d';
  const content = 'enum label = "Funkgerät";\n';
  const bytes = zip.zipSync({ [path]: zip.strToU8(content) });
  assert.equal(zip.strFromU8(zip.unzipSync(bytes)[path]), content);
});
