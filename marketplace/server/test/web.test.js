import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { UR } from '../public/urdu.js';
import { uiStrings } from './strings.mjs';
import { ROOT } from './d1-shim.js';

test('every English text on the web pages has Urdu', () => {
  const missing = uiStrings(ROOT).filter((s) => !(s in UR));
  assert.deepEqual(missing, []);
});

test('Urdu keeps every {placeholder}', () => {
  const ph = (s) => [...s.matchAll(/\{\w+\}/g)].map((m) => m[0]).sort().join();
  for (const [en, ur] of Object.entries(UR)) assert.equal(ph(ur), ph(en), en);
});

test('pages use no inline scripts or styles (they would be blocked)', () => {
  for (const f of readdirSync(join(ROOT, 'public')).filter((x) => x.endsWith('.html'))) {
    const s = readFileSync(join(ROOT, 'public', f), 'utf8');
    assert.doesNotMatch(s, /<script(?![^>]*\bsrc=)/, f);
    assert.doesNotMatch(s, /\sstyle=/, f);
  }
  for (const f of readdirSync(join(ROOT, 'public')).filter((x) => x.endsWith('.js'))) {
    const s = readFileSync(join(ROOT, 'public', f), 'utf8');
    assert.doesNotMatch(s, /innerHTML|javascript:/, f);
  }
});

test('the service worker caches files that exist', () => {
  const sw = readFileSync(join(ROOT, 'public', 'sw.js'), 'utf8');
  const files = JSON.parse(/FILES = (\[[^\]]+\])/.exec(sw)[1].replace(/'/g, '"'));
  for (const f of files) if (f !== '/') assert.ok(readdirSync(join(ROOT, 'public', f.split('/').slice(0, -1).join('/'))).includes(f.split('/').pop()), f);
});
