import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const read = path => readFileSync(new URL(path, import.meta.url), 'utf8');

// The Mac rejects the whole request for one option it doesn't list, and the editor then
// puts the old choice back. The native self-test sends each listed option for real.
test('the Mac accepts every option the editor sends to /api/simulator', () => {
  const swift = read('../../mtmr-src/MTMR/AppSchemeHandler.swift');
  const accepted = new Set([...swift.match(/static let simulatorKeys: Set<String> = \[([^\]]*)\]/)[1].matchAll(/"(\w+)"/g)].map(m => m[1]));
  const shell = read('../StudioShell.jsx');
  const state = shell.match(/\[simulatorPrefs,setSimulatorPrefs\] = useState\(\{([^}]*)\}\)/)[1];
  const sent = new Set([...state.matchAll(/(\w+):/g)].map(m => m[1]));
  for (const source of [shell, read('../components/Studio/SettingsPage.jsx')]) {
    for (const [, body] of source.matchAll(/(?:onPrefs|updateSimulatorPrefs|api\('simulator',)\(?\s*\{([^}]*)\}/g)) {
      for (const part of body.split(',')) sent.add(part.split(':')[0].trim());
    }
  }
  assert.ok(sent.has('notchLook') && sent.has('enabled') && sent.size >= 8, [...sent].join());
  assert.deepEqual([...sent].filter(key => !accepted.has(key)), []);
});
