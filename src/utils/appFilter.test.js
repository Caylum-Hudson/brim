import test from 'node:test';
import assert from 'node:assert/strict';
import {appFilterProblem, dockFilterError, INVALID, TOO_LONG, UNSAFE} from './appFilter.js';

test('patterns the Mac accepts have no problem', () => {
  for (const pattern of ['', undefined, 'Safari|Music', '(?i)safari', '^(Safari|Google Chrome)$', '(Photo)?shop',
    'C\\+\\+', '\\bCode\\b', '[Ss]lack', '[]a]', 'a]', '[[:alpha:]]+', '\\p{L}+', '(?<name>a)\\k<name>', 'a*?', '\\Q(\\E',
    'a++', '^*', '[[a](]', '[a--b]', '(?#()a']) {
    assert.equal(appFilterProblem(pattern), null, String(pattern));
  }
});

test('patterns the Mac refuses say why', () => {
  for (const pattern of ['(', 'a)', '[a', '*Safari', 'a**', 'Safari\\', '[z-a]']) {
    assert.equal(appFilterProblem(pattern), INVALID, pattern);
  }
  for (const pattern of ['(a+)+', '(a*)*', '(x?y){2}', '(?:Safari)?']) assert.equal(appFilterProblem(pattern), UNSAFE, pattern);
  assert.equal(appFilterProblem('a'.repeat(128)), null);
  assert.equal(appFilterProblem('a'.repeat(129)), TOO_LONG);
  // Swift counts what reads as one character once.
  assert.equal(appFilterProblem('👨‍👩‍👧'.repeat(128)), null);
});

test('Apply names the Dock filter, wherever the widget is', () => {
  const dock = filter => ({type: 'dock', filter});
  const workspace = (items, rest = {}) => ({profiles: {default: {items}, ...rest}});
  assert.equal(dockFilterError(workspace([dock('Safari'), {type: 'dock'}, {type: 'staticButton', filter: '('}])), null);
  assert.match(dockFilterError(workspace([dock('(')])), /^The Dock widget’s app filter can’t be used\./);
  assert.match(dockFilterError(workspace([{type: 'group', items: [dock('(a+)+')]}])), /Dock widget’s app filter/);
  assert.match(dockFilterError(workspace([], {one: {name: 'Xcode', items: [dock('(')]}})), /app filter in “Xcode”/);
  assert.match(dockFilterError(workspace([], {one: {items: [], legacyItems: [dock('(')]}})), /Dock widget’s app filter/);
});
