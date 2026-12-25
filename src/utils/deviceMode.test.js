import test from 'node:test';
import assert from 'node:assert/strict';
import { parseDeviceModeState, previewSurface, selectDeviceMode } from './deviceMode.js';

test('fresh device defaults to notch features visible until Touch Bar is selected', () => {
  assert.deepEqual(parseDeviceModeState(null, null), {
    deviceMode: 'notch',
    showNotchFeatures: true,
    hasChosenDevice: false,
  });
});

test('choosing Touch Bar hides notch features by default while Settings override can reveal them', () => {
  assert.deepEqual(selectDeviceMode('touchbar'), {
    deviceMode: 'touchbar',
    showNotchFeatures: false,
    hasChosenDevice: true,
  });
  assert.deepEqual(parseDeviceModeState('touchbar', null), {
    deviceMode: 'touchbar',
    showNotchFeatures: false,
    hasChosenDevice: true,
  });
  assert.deepEqual(parseDeviceModeState('touchbar', 'on'), {
    deviceMode: 'touchbar',
    showNotchFeatures: true,
    hasChosenDevice: true,
  });
});

test('choosing Notch enables notch features and allows explicit hiding in Settings', () => {
  assert.deepEqual(selectDeviceMode('notch'), {
    deviceMode: 'notch',
    showNotchFeatures: true,
    hasChosenDevice: true,
  });
  assert.deepEqual(parseDeviceModeState('notch', 'off'), {
    deviceMode: 'notch',
    showNotchFeatures: false,
    hasChosenDevice: true,
  });
});

test('the editor follows what is on screen, and the chosen Mac while nothing is', () => {
  const at = options => previewSurface({native: true, simulator: true, mode: 'notch', deviceMode: 'notch', ...options});
  assert.equal(at({}), 'notch');
  assert.equal(at({mode: 'bottom'}), 'floating');
  assert.equal(at({simulator: false}), 'notch');
  assert.equal(at({simulator: false, deviceMode: 'touchbar'}), 'touchbar');
  assert.equal(at({native: false, deviceMode: 'touchbar'}), 'touchbar');
});
