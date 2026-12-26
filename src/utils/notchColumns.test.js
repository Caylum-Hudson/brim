import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createElement} from '../data/elementDefinitions.js';
import {notchZones, placeNotchDrop} from './notchDrop.js';
import {beside, keepColumns, pairUp, pairsIn, standAlone, stepped, withMarks} from './notchColumns.js';

const cases = JSON.parse(readFileSync(new URL('./notchColumns.cases.json', import.meta.url)));
const key = (id, extra) => ({...createElement('staticButton', extra), id});
const short = (...ids) => ({tiles: Object.fromEntries(ids.map(id => [id, true])), pairs: []});
const rowsOf = list => Object.values(notchZones(list));
const columns = (list, tiles) => pairsIn(rowsOf(list), {tiles}).map(pair => pair.join(''));

// What App does for each kind of edit.
const put = (list, id, target, info) => {
  const source = list.find(item => item.id === id) || key(id);
  const next = placeNotchDrop(list, source, target);
  return keepColumns(rowsOf(list), rowsOf(next), next, info, {moved: id, partner: target.pairId});
};
const remove = (list, id, info) => {
  const next = list.filter(item => item.id !== id);
  return keepColumns(rowsOf(list), rowsOf(next), next, info, {moved: id});
};
const click = (list, id, beforeId, info) =>
  put(list, id, beside(notchZones(list).bar, {zone: 'bar', beforeId}, key(id), info), info);
const step = (list, id, direction, info) => {
  const target = stepped(notchZones(list).bar, list.find(item => item.id === id), direction, info);
  return target && put(list, id, {zone: 'bar', ...target}, info);
};
const ids = list => notchZones(list).bar.map(item => item.id).join('');

describe('shared columns cases', () => {
  for (const {name, rows, short: list, pairs, alone} of cases) {
    it(name, () => {
      const isShort = id => list.includes(id);
      assert.deepEqual(standAlone(rows, pairs, isShort), alone);
      // Marked that way, neighbors pair up exactly as asked.
      const kept = pairs.filter(([a, b]) => rows.some(row => row.indexOf(a) >= 0 && row[row.indexOf(a) + 1] === b));
      assert.deepEqual(rows.flatMap(row => pairUp(row, id => isShort(id) && !alone.includes(id))), kept);
    });
  }
});

describe('pairs that stay put', () => {
  const all = short('a', 'b', 'c', 'd', 'x', 'm');
  const two = ['a', 'b', 'c', 'd'].map(id => key(id));

  it('leaves an old layout as it looks until it is edited', () => {
    assert.deepEqual(columns(two, all.tiles), ['ab', 'cd']);
    assert.equal(two.some(item => item.notchAlone), false);
  });
  it('keeps every pair when a widget is added first, between or last', () => {
    for (const beforeId of ['a', 'c', null]) {
      const next = put(two, 'x', {zone: 'bar', beforeId}, all);
      assert.deepEqual(columns(next, all.tiles), ['ab', 'cd'], String(beforeId));
    }
  });
  it('leaves the other one of a pair in place when one goes', () => {
    for (const gone of ['a', 'b']) assert.deepEqual(columns(remove(two, gone, all), all.tiles), ['cd']);
    const next = remove(remove(two, 'b', all), 'c', all);
    assert.deepEqual(columns(next, all.tiles), [], 'and they do not join on their own');
  });
  it('does not let the marks build up', () => {
    let next = put(two, 'x', {zone: 'bar', beforeId: 'a'}, all);
    assert.deepEqual(next.filter(item => item.notchAlone).map(item => item.id), ['x']);
    next = remove(next, 'x', all);
    assert.equal(next.some(item => item.notchAlone), false);
  });
  it('takes a half of a pair it is dropped onto, and the one there moves out beside it', () => {
    const top = put(two, 'x', {zone: 'bar', beforeId: 'b', tall: false, pairId: 'b', outId: 'a'}, all);
    assert.equal(ids(top), 'xbacd');
    assert.deepEqual(columns(top, all.tiles), ['xb', 'cd']);
    const bottom = put(two, 'x', {zone: 'bar', beforeId: 'b', tall: false, pairId: 'a'}, all);
    assert.equal(ids(bottom), 'axbcd');
    assert.deepEqual(columns(bottom, all.tiles), ['ax', 'cd']);
    const side = put(two.map(item => ({...item, notchZone: 'rightWing'})), 'x', {zone: 'rightWing', beforeId: 'b', tall: false, pairId: 'b', outId: 'a'}, all);
    assert.deepEqual(notchZones(side).rightWing.map(item => item.id), ['x', 'b', 'a', 'c', 'd']);
  });
  it('uses the marks a drag brought with it, for the widgets on screen only', () => {
    const list = [...two, key('w', {notchZone: 'rightWing'})].map(item => item.id === 'w' || item.id === 'c' ? {...item, notchAlone: true} : item);
    const next = withMarks(list, [notchZones(list).bar], ['b']);
    assert.deepEqual(next.filter(item => item.notchAlone).map(item => item.id), ['b', 'w']);
  });
  it('fills a free half beside it on a click, otherwise stands alone', () => {
    const lone = [key('a'), key('m', {notchTall: true}), key('c')];
    assert.deepEqual(columns(click(lone, 'x', 'm', all), all.tiles), ['ax']);
    assert.deepEqual(columns(click(lone, 'x', 'c', all), all.tiles), ['xc']);
    assert.deepEqual(columns(click(two, 'x', 'c', all), all.tiles), ['ab', 'cd']);
  });
  it('never splits a pair to reach its slot', () => {
    const next = click(two, 'x', 'b', all);
    assert.equal(ids(next), 'xabcd');
    assert.deepEqual(columns(next, all.tiles), ['ab', 'cd']);
  });
  it('does not count on a new widget being short when that could move another', () => {
    // Nothing has measured x yet. Should it turn out whole, the ones after a must stay as they are.
    const info = short('a', 'b', 'c');
    const lone = [key('a', {notchAlone: true}), key('b')];
    assert.deepEqual(columns(click(lone, 'x', 'a', info), {...info.tiles, x: false}), []);
    assert.deepEqual(columns(click(lone, 'x', 'a', info), {...info.tiles, x: true}), ['xa']);
    const paired = [key('a', {notchAlone: true}), key('b'), key('c')];
    assert.equal(beside(notchZones(paired).bar, {zone: 'bar', beforeId: 'a'}, key('x'), info).pairId, undefined);
    assert.equal(beside(notchZones(paired).bar, {zone: 'bar', beforeId: 'b'}, key('x'), info).pairId, 'a');
  });
  it('walks a widget along with the keyboard without breaking other pairs', () => {
    let next = put(two, 'x', {zone: 'bar', beforeId: null}, all);
    const seen = [];
    while (next) {
      seen.push(ids(next) + ' ' + columns(next, all.tiles).join(','));
      assert.ok(columns(next, all.tiles).includes('ab') && columns(next, all.tiles).includes('cd'), seen.at(-1));
      next = step(next, 'x', -1, all);
    }
    assert.deepEqual(seen, ['abcdx ab,cd', 'abxcd ab,cd', 'xabcd ab,cd']);
  });
  it('swaps within a pair, then steps out of it', () => {
    let next = step(two, 'b', -1, all);
    assert.deepEqual([ids(next), columns(next, all.tiles)], ['bacd', ['ba', 'cd']]);
    next = step(two, 'a', -1, all);
    assert.deepEqual([ids(next), columns(next, all.tiles)], ['abcd', ['cd']]);
    next = step(two, 'b', 1, all);
    assert.deepEqual([ids(next), columns(next, all.tiles)], ['abcd', ['cd']]);
  });
  it('changes nothing when the Mac has not said what is short', () => {
    const next = remove(two, 'a', null);
    assert.equal(next.some(item => item.notchAlone), false);
  });
  it('keeps pairs through hundreds of random edits, losing and repeating nothing', () => {
    let seed = 7;
    const random = count => (seed = (seed * 48271) % 2147483647) % count;
    const zones = ['leftWing', 'bar', 'rightWing'];
    let list = [];
    let made = 0;
    const tiles = {};
    for (let turn = 0; turn < 600; turn += 1) {
      const info = {tiles, pairs: []};
      const before = pairsIn(rowsOf(list), info);
      const action = list.length < 3 ? 0 : list.length > 16 ? 2 : random(3);
      const zone = zones[random(3)];
      let moved;
      let partner;
      if (action === 2) {
        moved = list[random(list.length)].id;
        list = remove(list, moved, info);
      } else {
        moved = action === 0 ? 'w' + (made += 1) : list[random(list.length)].id;
        tiles[moved] ??= random(4) > 0;
        const row = notchZones(list)[zone];
        const others = row.filter(item => item.id !== moved);
        const source = list.find(item => item.id === moved) || key(moved);
        const beforeId = others[random(others.length + 1)]?.id ?? null;
        const target = beside(row, {zone, beforeId}, source, info);
        partner = target.pairId;
        list = put(list, moved, target, info);
      }
      const after = pairsIn(rowsOf(list), info).map(String);
      const untouched = before.filter(pair => !pair.includes(moved) && !pair.includes(partner));
      for (const pair of untouched) assert.ok(after.includes(String(pair)), `turn ${turn}: ${pair} came apart`);
      assert.equal(new Set(list.map(item => item.id)).size, list.length);
      assert.equal(list.length, made - Object.keys(tiles).filter(id => !list.some(item => item.id === id)).length);
      // Nothing new shares unless the widget that was put down is one of the two.
      for (const pair of after) assert.ok(untouched.map(String).includes(pair) || pair.split(',').includes(moved), `turn ${turn}: ${pair} is new`);
    }
    assert.ok(made > 100);
  });
});
