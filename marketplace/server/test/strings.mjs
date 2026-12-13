// Lists every English text the web pages show, so each can have an Urdu entry.
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
export function uiStrings(root) {
  const out = new Set();
  const pub = join(root, 'public');
  for (const f of readdirSync(pub).filter((x) => x.endsWith('.js') && !['urdu.js', 'sw.js'].includes(x))) {
    const s = readFileSync(join(pub, f), 'utf8');
    for (const m of s.matchAll(/\bt\(\s*'((?:\\.|[^'\\])*)'/g)) out.add(m[1].replace(/\\'/g, "'"));
    // Label tables: STATUS, KSTATUS, STATUS_TEXT and TABS.
    for (const block of s.matchAll(/(?:STATUS|KSTATUS|STATUS_TEXT|TABS)\s*=\s*([\[{][\s\S]*?[\]}]);/g)) {
      for (const m of block[1].matchAll(/(?:^|[:,\[]\s*)'((?:\\.|[^'\\])*)'(?=\s*[\],}])/gm)) out.add(m[1]);
    }
  }
  // Error messages from the server are shown through t() too.
  for (const f of readdirSync(join(root, 'src'))) {
    const s = readFileSync(join(root, 'src', f), 'utf8');
    for (const m of s.matchAll(/(?:bad|HttpError|forbidden)\([^)]*?'((?:\\.|[^'\\])*)'\s*\)/g)) out.add(m[1]);
  }
  return [...out].filter((x) => /[A-Za-z]/.test(x) && !/^[a-z_-]+$/.test(x));
}
