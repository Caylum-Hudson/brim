import test from 'node:test';
import assert from 'node:assert/strict';
import {LOOKS} from '../data/looks.js';
import {selectDeviceMode} from './deviceMode.js';
import {FIRST_LOOK_KEY, confirmFirstLook, startFirstLook, wantsLookStep} from './firstLook.js';

const stored = values => key => values[key] ?? null;
const newMac = {usedBefore: false, look: 'glass'};

test('someone new is asked once the Mac confirms it has not run Brim before', () => {
  assert.equal(startFirstLook(stored({})), 'new');
  assert.equal(confirmFirstLook('new', newMac), 'ask');
});

test('anyone updating is never asked, with or without a saved look', () => {
  for (const key of ['studio-welcome-seen', 'studio-settings']) {
    assert.equal(startFirstLook(stored({[key]: '1'})), 'no', key);
  }
  // Nothing in the editor's storage, but the Mac has a layout, a look or a notch choice.
  assert.equal(confirmFirstLook('new', {usedBefore: true, look: 'classic'}), 'no');
  // Unsure means updating.
  assert.equal(confirmFirstLook('new', undefined), 'no');
});

test('quitting halfway changes neither answer', () => {
  // By now the editor has saved its settings, and the Mac has the notch choice and the look.
  const later = {'studio-settings': '{}'};
  const used = {usedBefore: true, look: 'classic'};
  for (const state of ['ask', 'done', 'no']) {
    assert.equal(startFirstLook(stored({...later, [FIRST_LOOK_KEY]: state})), state);
    assert.equal(confirmFirstLook(state, used), state);
    assert.equal(confirmFirstLook(state, newMac), state);
  }
  // Quit before the Mac answered: it is asked again.
  assert.equal(startFirstLook(stored({...later, [FIRST_LOOK_KEY]: 'new'})), 'new');
});

test('only someone new who uses the notch sees the step', () => {
  assert.equal(wantsLookStep('ask', selectDeviceMode('notch').showNotchFeatures), true);
  assert.equal(wantsLookStep('ask', selectDeviceMode('touchbar').showNotchFeatures), false, 'Touch Bar only');
  assert.equal(wantsLookStep('ask', true), true, 'Touch Bar with notch widgets');
  for (const state of ['new', 'done', 'no']) assert.equal(wantsLookStep(state, true), false, state);
});

test('first launch offers the looks Settings does', () => {
  assert.deepEqual(LOOKS.map(([id, name]) => [id, name]),
    [['glass', 'Glass'], ['dials', 'Dials'], ['blocks', 'Color Blocks'], ['classic', 'Classic']]);
});
