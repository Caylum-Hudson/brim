import {describe, it} from 'node:test';
import assert from 'node:assert/strict';
import {createElement} from '../data/elementDefinitions.js';
import {groupPlace, notchZones, placeNotchDrop} from './notchDrop.js';
import {snapInRow, snapTarget, sortByType, withDefaultSides, withoutDefaultSides} from './notchSnap.js';

const widget = (type, notchZone, extra) => ({...createElement(type, {notchZone, ...extra}), id: type});
const add = (root, type) => placeNotchDrop(root, widget(type), snapTarget(root, type));
const order = root => {
  const {beside, leftWing, bar, rightWing} = notchZones(root);
  const types = row => row.map(entry => entry.type);
  return {strip: [beside.left?.type, beside.right?.type], left: types(leftWing), middle: types(bar), right: types(rightWing)};
};

describe('snapping by type', () => {
  it('sorts new widgets into files, everyday tools and sound, whatever order they arrive in', () => {
    const root = ['battery', 'notchAirDrop', 'pomodoro', 'audioOutput', 'timeButton', 'notchFileShelf', 'notchKeepAwake', 'music']
      .reduce(add, []);
    assert.deepEqual(order(root), {
      strip: [undefined, 'timeButton'],
      left: ['music', 'audioOutput'],
      middle: ['pomodoro', 'notchKeepAwake', 'battery'],
      right: ['notchAirDrop', 'notchFileShelf'],
    });
  });
  it('follows its own kind when that was moved somewhere else', () => {
    const root = [widget('notchFileShelf', 'leftWing'), widget('notchScratchpad', 'leftWing'), widget('battery')];
    assert.deepEqual(order(add(root, 'notchAirDrop')).left, ['notchFileShelf', 'notchAirDrop', 'notchScratchpad']);
    assert.deepEqual(order(add([widget('notchKeepAwake', 'rightWing')], 'pomodoro')).right, ['notchKeepAwake', 'pomodoro']);
  });
  it('gives a second clock a tile, because the first one sits beside the camera', () => {
    const root = add([widget('timeButton', 'rightWing'), widget('dateButton')], 'timeButton');
    assert.equal(snapTarget([widget('timeButton', 'rightWing')], 'timeButton').zone, 'bar');
    assert.ok(root);
  });
  it('keeps the default sides when the first widget joins them', () => {
    const root = add(withDefaultSides([widget('battery')]), 'notchClipboard');
    assert.deepEqual(order(root), {strip: ['notchProfile', undefined], left: ['notchPin'], middle: ['battery'], right: ['notchFileShelf', 'notchAirDrop', 'notchClipboard']});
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
    assert.deepEqual(snapInRow(row, 'pomodoro'), {zone: 'bar', beforeId: 'battery'});
    assert.deepEqual(snapInRow(row, 'cpu'), {zone: 'bar', beforeId: null});
  });
});

describe('sorting a whole layout', () => {
  const messy = [widget('music'), widget('battery', undefined, {align: 'left'}), widget('notchFileShelf', 'leftWing'), widget('pomodoro', 'rightWing'),
    widget('notchAirDrop'), widget('timeButton'), widget('notchKeepAwake', undefined, {align: 'right'}), widget('notchProfile', 'leftWing')];
  const sorted = {strip: ['notchProfile', 'timeButton'], left: ['music'], middle: ['notchKeepAwake', 'pomodoro', 'battery'], right: ['notchFileShelf', 'notchAirDrop']};
  it('keeps every widget and puts it in its section', () => {
    const next = sortByType(messy);
    assert.deepEqual(order(next), sorted);
    assert.deepEqual(next.map(entry => entry.id).sort(), messy.map(entry => entry.id).sort());
    assert.deepEqual(order(sortByType(next)), sorted);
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
