import test from 'node:test';
import assert from 'node:assert/strict';
import { parseDeviceModeState, selectDeviceMode } from './deviceMode.js';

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
