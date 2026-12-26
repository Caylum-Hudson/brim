import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createElement, elementTypes} from '../data/elementDefinitions.js';
import {controlCatalog} from '../data/controlCatalog.js';
import {sessionButton} from './launchSession.js';
import {groupPlace, notchZones, placeNotchDrop} from './notchDrop.js';
import {keepColumns, pairsIn} from './notchColumns.js';
import {besideKind, kindName, snapInRow, snapTarget, sortByType, withDefaultSides, withoutDefaultSides} from './notchSnap.js';

const widget = (type, notchZone, extra) => ({...createElement(type, {notchZone, ...extra}), id: type});
const add = (root, type) => placeNotchDrop(root, widget(type), snapTarget(root, widget(type)));
const order = root => {
  const {leftWing, bar, rightWing} = notchZones(root);
  const types = row => row.map(entry => entry.type);
  return {left: types(leftWing), middle: types(bar), right: types(rightWing)};
};

describe('snapping by type', () => {
  it('sorts new widgets into files, everyday tools and sound, whatever order they arrive in', () => {
    const root = ['battery', 'notchAirDrop', 'pomodoro', 'audioOutput', 'timeButton', 'notchFileShelf', 'notchKeepAwake', 'music']
      .reduce(add, []);
    assert.deepEqual(order(root), {
      left: ['music', 'audioOutput'],
      middle: ['notchKeepAwake', 'pomodoro', 'timeButton', 'battery'],
      right: ['notchFileShelf', 'notchAirDrop'],
    });
  });
  it('goes to its own section even when similar ones were moved somewhere else', () => {
    const root = [widget('notchFileShelf', 'leftWing'), widget('notchScratchpad', 'leftWing'), widget('battery')];
    const next = order(add(root, 'notchAirDrop'));
    assert.deepEqual([next.left, next.right], [['notchFileShelf', 'notchScratchpad'], ['notchAirDrop']]);
    assert.deepEqual(order(add([widget('notchKeepAwake', 'rightWing')], 'pomodoro')).middle, ['pomodoro']);
  });
  it('takes its place in the natural order of its kind', () => {
    const run = types => order(types.reduce(add, []));
    for (const types of [['next', 'previous', 'play'], ['play', 'next', 'previous']]) assert.deepEqual(run(types).left, ['previous', 'play', 'next']);
    assert.deepEqual(run(['volumeUp', 'mute', 'volumeDown']).left, ['volumeDown', 'mute', 'volumeUp']);
    assert.deepEqual(run(['notchClipboard', 'notchFileShelf', 'notchRecentTray', 'notchAirDrop']).right,
      ['notchFileShelf', 'notchAirDrop', 'notchClipboard', 'notchRecentTray']);
    assert.deepEqual(run(['audioOutput', 'music', 'notchPin', 'micMute', 'notchProfile']).left, ['notchProfile', 'notchPin', 'music', 'audioOutput', 'micMute']);
  });
  it('never changes the order the user chose', () => {
    const root = [widget('next', 'leftWing'), widget('previous', 'leftWing'), widget('battery'), widget('notchKeepAwake')];
    const next = add(add(root, 'play'), 'cpu');
    assert.deepEqual(order(next).left, ['play', 'next', 'previous']);
    assert.deepEqual(order(next).middle, ['cpu', 'battery', 'notchKeepAwake']);
    assert.ok(root.every(item => next.includes(item)));
  });
  it('ends in the same sections whatever order widgets are added in', () => {
    const types = ['notchProfile', 'notchPin', 'music', 'previous', 'play', 'next', 'audioOutput', 'notchAppVolume', 'volume', 'micMute',
      'notchKeepAwake', 'pomodoro', 'timeButton', 'weather', 'battery', 'cpu', 'notchFileShelf', 'notchAirDrop', 'notchClipboard', 'notchRecentTray'];
    const want = order(types.reduce(add, []));
    let seed = 11;
    const random = count => (seed = (seed * 48271) % 2147483647) % count;
    for (let turn = 0; turn < 40; turn += 1) {
      const mixed = [...types];
      for (let at = mixed.length - 1; at > 0; at -= 1) { const other = random(at + 1); [mixed[at], mixed[other]] = [mixed[other], mixed[at]]; }
      assert.deepEqual(order(mixed.reduce(add, [])), want, mixed.join(' '));
    }
    assert.deepEqual(want.left, types.slice(0, 10));
    assert.deepEqual(want.right, types.slice(-4));
  });
  it('gives every catalog control a deliberate kind', () => {
    const controls = controlCatalog.flatMap(group => group.controls);
    for (const control of controls) assert.ok(kindName(createElement(control.key)), control.key);
    for (const name of ['Study', 'Work']) assert.equal(kindName(createElement('staticButton', sessionButton(name))), 'open');
    assert.equal(kindName(createElement('captureArea')), 'tools');
    assert.equal(kindName(createElement('staticButton', {title: 'X', image: {studioSymbol: 'star.fill'}})), 'open');
    for (const type of Object.keys(elementTypes)) assert.ok(kindName(createElement(type)), type);
    const native = readFileSync(new URL('../../mtmr-src/MTMR/StudioStore.swift', import.meta.url), 'utf8');
    const supported = native.split('private static let controlTypes')[1].split(']')[0].match(/"\w+"/g).map(text => text.slice(1, -1));
    for (const type of supported) assert.ok(kindName({type}), type);
  });
  it('gives the layout name and the clock a tile with their own kind', () => {
    assert.deepEqual(snapTarget([widget('music', 'leftWing')], widget('notchProfile')), {zone: 'leftWing', beforeId: 'music'});
    assert.deepEqual(snapTarget([widget('dateButton'), widget('battery')], widget('timeButton')), {zone: 'bar', beforeId: 'battery'});
  });
  it('keeps the default sides when the first widget joins them', () => {
    const root = add(withDefaultSides([widget('battery')]), 'notchClipboard');
    assert.deepEqual(order(root), {left: ['notchProfile', 'notchPin'], middle: ['battery'], right: ['notchFileShelf', 'notchAirDrop', 'notchClipboard']});
    assert.equal(withDefaultSides(root), root);
  });
  it('saves the default sides only once something about them has changed', () => {
    const root = withDefaultSides([widget('battery')]);
    assert.deepEqual(withoutDefaultSides(root), [root[0]]);
    const fewer = root.filter(entry => entry.type !== 'notchPin');
    assert.equal(withoutDefaultSides(fewer), fewer);
    const moved = add(root, 'notchClipboard');
    assert.equal(withoutDefaultSides(moved), moved);
  });
  it('snaps within the one row of an open group', () => {
    const row = [widget('notchKeepAwake'), widget('battery')];
    assert.deepEqual(snapInRow(row, widget('pomodoro')), {zone: 'bar', beforeId: 'battery'});
    assert.deepEqual(snapInRow(row, widget('cpu')), {zone: 'bar', beforeId: 'battery'});
  });
});

describe('sorting a whole layout', () => {
  const messy = [widget('music'), widget('battery', undefined, {align: 'left'}), widget('notchFileShelf', 'leftWing'), widget('pomodoro', 'rightWing'),
    widget('notchAirDrop'), widget('timeButton'), widget('notchKeepAwake', undefined, {align: 'right'}), widget('notchProfile', 'leftWing')];
  const sorted = {left: ['notchProfile', 'music'], middle: ['notchKeepAwake', 'pomodoro', 'timeButton', 'battery'], right: ['notchFileShelf', 'notchAirDrop']};
  it('keeps every widget and puts it in its section', () => {
    const next = sortByType(messy);
    assert.deepEqual(order(next), sorted);
    assert.deepEqual(next.map(entry => entry.id).sort(), messy.map(entry => entry.id).sort());
    assert.deepEqual(order(sortByType(next)), sorted);
  });
  it('clears the automatic marks and keeps the heights chosen by hand', () => {
    const next = sortByType(messy.map(item => ({...item, notchAlone: true, ...(item.type === 'battery' ? {notchTall: true} : {})})));
    assert.equal(next.some(item => item.notchAlone), false);
    assert.deepEqual(next.filter(item => item.notchTall).map(item => item.type), ['battery']);
  });
  it('leaves the sides alone where there are none', () => {
    const next = sortByType(messy, {sides: false});
    assert.deepEqual(next.filter(entry => entry.notchZone), messy.filter(entry => entry.notchZone));
    assert.deepEqual(order(next).middle, ['music', 'notchKeepAwake', 'timeButton', 'battery', 'notchAirDrop']);
  });
  it('works for rows with exact positions', () => {
    let x = 0;
    const placed = messy.map(entry => entry.notchZone ? entry : {...entry, studioPosition: (x += 140) - 140});
    const next = sortByType(placed);
    assert.deepEqual(order(next), sorted);
    assert.ok(next.filter(entry => !entry.notchZone).every(entry => Number.isFinite(entry.studioPosition)));
  });
});

describe('default side widgets', () => {
  it('never repeat an id already used in the layout', () => {
    const moved = [{...withDefaultSides([])[1], notchZone: undefined}, widget('group', undefined, {items: [{type: 'notchAirDrop', id: 'side-notchAirDrop'}]})];
    const ids = withDefaultSides(moved).flatMap(entry => [entry.id, ...(entry.items || []).map(child => child.id)]);
    assert.equal(new Set(ids).size, ids.length);
    assert.deepEqual(withoutDefaultSides(withDefaultSides(moved)), moved);
  });
  it('still count as untouched when only an automatic mark was set', () => {
    const marked = withDefaultSides([]).map(entry => entry.type === 'notchAirDrop' ? {...entry, notchAlone: true} : entry);
    assert.deepEqual(withoutDefaultSides(marked), []);
  });
  it('are kept once their settings are changed', () => {
    const changed = withDefaultSides([]).map(entry => entry.type === 'notchFileShelf' ? {...entry, width: 240} : entry);
    assert.equal(withoutDefaultSides(changed), changed);
  });
});

describe('the place of an open group', () => {
  it('counts groups the way the Mac does', () => {
    const inner = {id: 'c', type: 'group', items: []};
    const root = [{id: 'l', type: 'group', notchZone: 'leftWing', items: [inner]}, {id: 'a', type: 'group'}, widget('battery'), {id: 'b', type: 'group', items: [{id: 'x', type: 'group'}, inner]}];
    assert.deepEqual(groupPlace(root, ['b', 'c']), [1, 1]);
    assert.deepEqual(groupPlace(root, ['l', 'c']), [2, 0]);
  });
});

describe('click-adding short widgets', () => {
  const ZONES = ['leftWing', 'bar', 'rightWing'];
  const names = ['mute', 'battery', 'notchKeepAwake', 'notchPin', 'music', 'notchAirDrop', 'micMute', 'dnd', 'notchAppVolume', 'captureArea'];
  const full = ['battery', 'music', 'notchAppVolume'];
  const tiles = Object.fromEntries([...names, 'notchProfile'].map(name => [name, !full.includes(name)]));
  const rows = list => { const zones = notchZones(list); return ZONES.map(zone => zones[zone]); };
  const add = (list, type) => {
    const item = {...createElement(type), id: type};
    const columns = {tiles, pairs: pairsIn(rows(list), {tiles})};
    const slot = snapTarget(list, item);
    const target = besideKind(rows(list)[ZONES.indexOf(slot.zone)], slot, item, columns);
    const next = placeNotchDrop(list, item, target, {});
    return keepColumns(rows(list), rows(next), next, columns, {moved: type, partner: target.pairId});
  };
  const addAll = types => types.reduce(add, [{type: 'notchProfile', id: 'notchProfile', notchZone: 'leftWing'}]);

  it('keeps the layout name, pin, music and sound in that order whatever order they are added in', () => {
    for (let turn = 0; turn < names.length; turn += 1) {
      const order = [...names.slice(turn), ...names.slice(0, turn)];
      for (const types of [order, [...order].reverse()]) {
        const list = addAll(types);
        assert.deepEqual(notchZones(list).leftWing.map(kindName), ['notch', 'notch', 'music', 'sound', 'sound', 'sound'], types.join());
        for (const [a, b] of pairsIn(rows(list), {tiles})) {
          const [first, second] = [a, b].map(id => kindName(list.find(item => item.id === id)));
          assert.equal(first, second, `${a} shares with ${b}: ${types.join()}`);
        }
      }
    }
  });

  it('fills the free half beside its own kind before the Mac has measured it', () => {
    const list = ['next', 'micMute'].map(type => ({type, id: type, notchZone: 'leftWing', ...(type === 'next' && {notchAlone: true})}));
    const item = {...createElement('previous'), id: 'previous'};
    const target = besideKind(list, {zone: 'leftWing', beforeId: 'next'}, item, {tiles: {next: true, micMute: true}, pairs: []});
    assert.deepEqual(target, {zone: 'leftWing', beforeId: 'next', pairId: 'next'});
  });

  it('goes behind a pair of an earlier kind rather than in front of it', () => {
    const list = [
      {type: 'notchProfile', id: 'notchProfile', notchZone: 'leftWing'},
      {type: 'mute', id: 'mute', notchZone: 'leftWing'},
    ];
    assert.deepEqual(notchZones(add(list, 'music')).leftWing.map(item => item.id), ['notchProfile', 'mute', 'music']);
  });
});
