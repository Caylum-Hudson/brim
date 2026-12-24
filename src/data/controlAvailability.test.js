import test from 'node:test';
import assert from 'node:assert/strict';
import {
  getControlStatus,
  getPermissionLabel,
  resolveEffectiveNotchSelection,
  isPhysicalTouchBarVisibleItem,
  mergePhysicalTouchBarItems,
  freezePreciseMainRow,
  validateRestoredMainRow,
  hasHiddenMainRowItems,
} from './controlAvailability.js';
import {
  STARTER_PRESETS,
  buildStarterPresetItems,
} from './starterPresets.js';
import { layoutFrames, overlappingItems } from '../utils/positionLayout.js';
import {
  controlCatalog,
  TIER_1_KEYS,
  isControlSupportedForDevice,
  isPrimaryLibraryControl,
} from './controlCatalog.js';

const escapeControl = { key: 'escape', status: 'Accessibility required', benefit: 'Send Escape.' };
const brightnessControl = { key: 'brightnessUp', status: 'Accessibility required · Hardware dependent', benefit: 'Increase brightness.' };
const automationControl = { key: 'darkMode', status: 'Automation access', benefit: 'Toggle appearance.' };
const dockControl = { key: 'dock', status: 'Built in', benefit: 'Show Dock apps.' };

test('Accessibility status follows the live permission state', () => {
  assert.equal(getControlStatus(escapeControl, true), 'Accessibility granted');
  assert.equal(getControlStatus(escapeControl, false), 'Accessibility not granted');
  assert.equal(getControlStatus(escapeControl, null), 'Accessibility status unknown');
});

test('only everyday controls are offered, with live keyboard status', () => {
  const controls = controlCatalog.flatMap(group => group.controls);
  assert.equal(controls.length, 59);
  for (const control of controls) {
    assert.doesNotMatch(control.key, /resolve|lightroom|script/i);
    if (control.status.includes('Accessibility')) assert.match(getControlStatus(control, true), /^Accessibility granted/);
  }
});

test('hardware requirements remain separate from Accessibility status', () => {
  assert.equal(getControlStatus(brightnessControl, true), 'Accessibility granted · Hardware dependent');
  assert.equal(getControlStatus(brightnessControl, false), 'Accessibility not granted · Hardware dependent');
});

test('unknown Automation access is not reported as missing', () => {
  assert.equal(getControlStatus(automationControl, false), 'Automation status unknown');
});

test('built-in controls such as Dock retain their status', () => {
  assert.equal(getControlStatus(dockControl, false), 'Built in');
});

test('live permission diagnostics distinguish granted, not granted, and unchecked', () => {
  assert.equal(getPermissionLabel(true), 'Granted');
  assert.equal(getPermissionLabel(false), 'Not granted');
  assert.equal(getPermissionLabel(null), 'Not checked');
});

test('every catalog control has a valid tier and platform, with exactly 12 Tier 1 controls', () => {
  const controls = controlCatalog.flatMap(group => group.controls);
  const byKey = new Map(controls.map(control => [control.key, control]));

  for (const control of controls) {
    assert.ok([1, 2, 3].includes(control.tier), `invalid tier for ${control.key}: ${control.tier}`);
    assert.ok(['both', 'notch', 'touchbar'].includes(control.platform), `invalid platform for ${control.key}: ${control.platform}`);
  }

  const tier1 = controls.filter(control => control.tier === 1);
  assert.equal(tier1.length, 12);
  assert.equal(TIER_1_KEYS.size, 12);
  assert.deepEqual(new Set(tier1.map(control => control.key)), TIER_1_KEYS);

  const tier3 = controls.filter(control => control.tier === 3);
  assert.equal(tier3.length, 18);

  const notchPack = controlCatalog.find(group => group.id === 'notch');
  assert.equal(notchPack.controls.length, 9);
  for (const control of notchPack.controls) {
    assert.equal(control.platform, 'notch');
  }
  assert.equal(byKey.get('notchAppVolume').platform, 'notch');
  assert.equal(byKey.get('notchKeepAwake').platform, 'notch');
  assert.equal(byKey.get('notchRunawayAlert').platform, 'notch');
  assert.equal(byKey.get('escape').platform, 'touchbar');
  assert.equal(byKey.get('exitTouchbar').platform, 'touchbar');
  assert.equal(controls.filter(control => control.platform === 'both').length, 45);
});

test('isControlSupportedForDevice gates Touch Bar-only and notch-pack controls', () => {
  const controls = controlCatalog.flatMap(group => group.controls);
  const byKey = new Map(controls.map(control => [control.key, control]));
  const escape = byKey.get('escape');
  const exitTouchbar = byKey.get('exitTouchbar');
  const fileShelf = byKey.get('notchFileShelf');
  const music = byKey.get('music');

  assert.equal(isControlSupportedForDevice(escape, { deviceMode: 'notch' }), false);
  assert.equal(isControlSupportedForDevice(exitTouchbar, { deviceMode: 'notch' }), false);
  assert.equal(isControlSupportedForDevice(escape, { deviceMode: 'touchbar' }), true);
  assert.equal(isControlSupportedForDevice(exitTouchbar, { deviceMode: 'touchbar' }), true);

  assert.equal(isControlSupportedForDevice(fileShelf, { showNotchFeatures: false }), false);
  assert.equal(isControlSupportedForDevice(fileShelf, { showNotchFeatures: true }), true);
  assert.equal(isControlSupportedForDevice(music, { deviceMode: 'notch', showNotchFeatures: false }), true);
});

test('isPrimaryLibraryControl hides Tier 3 in Notch mode unless developerMode is enabled', () => {
  const controls = controlCatalog.flatMap(group => group.controls);
  const byKey = new Map(controls.map(control => [control.key, control]));
  const tier3Control = byKey.get('cpu');
  const exitTouchbar = byKey.get('exitTouchbar');
  const escape = byKey.get('escape');
  const music = byKey.get('music');

  assert.equal(isPrimaryLibraryControl(tier3Control, { deviceMode: 'notch', developerMode: false }), false);
  assert.equal(isPrimaryLibraryControl(tier3Control, { deviceMode: 'notch', developerMode: true }), true);
  assert.equal(isPrimaryLibraryControl(exitTouchbar, { deviceMode: 'notch', developerMode: false }), false);
  assert.equal(isPrimaryLibraryControl(exitTouchbar, { deviceMode: 'touchbar', developerMode: false }), true);
  assert.equal(isPrimaryLibraryControl(escape, { deviceMode: 'touchbar', developerMode: false }), true);
  assert.equal(isPrimaryLibraryControl(music, { deviceMode: 'notch', developerMode: false }), true);
});

test('getControlStatus reports live Accessibility status for window and system action controls', () => {
  for (const key of ['windowSnap', 'spotlight', 'captureArea', 'missionControl', 'appWindows']) {
    const control = { key, status: 'Built in' };
    assert.equal(getControlStatus({ key, status: 'Accessibility required' }, true), 'Accessibility granted');
    assert.equal(getControlStatus({ key, status: 'Accessibility required' }, false), 'Accessibility not granted');
    assert.equal(getControlStatus({ key, status: 'Accessibility required' }, null), 'Accessibility status unknown');
    assert.equal(getControlStatus({ ...control, status: 'Needs checking' }, true), 'Accessibility granted · Needs checking');
  }
});

test('resolveEffectiveNotchSelection clears hidden notch selection when liveNotch is false', () => {
  const items = [
    { id: 'w1', type: 'notchFileShelf', notchZone: 'leftWing' },
    { id: 'm1', type: 'music' },
  ];
  assert.equal(
    resolveEffectiveNotchSelection({ liveNotch: true, notchSelectedId: 'w1', selectedItemId: null, items }),
    'w1',
  );

  // Turning Brim off hides .notch-selection-bar; effective selection must become null so Delete/Backspace cannot target w1.
  const afterBrimOff = resolveEffectiveNotchSelection({ liveNotch: false, notchSelectedId: 'w1', selectedItemId: null, items });
  assert.equal(afterBrimOff, null);
  const workspaceAfterKey = afterBrimOff ? items.filter(item => item.id !== afterBrimOff) : items;
  assert.deepEqual(workspaceAfterKey, items);

  assert.equal(
    resolveEffectiveNotchSelection({ liveNotch: true, notchSelectedId: 'w1', selectedItemId: 'm1', items }),
    null,
  );
  assert.equal(
    resolveEffectiveNotchSelection({ liveNotch: true, notchSelectedId: 'missing', selectedItemId: null, items }),
    null,
  );
});

test('physical Touch Bar filtering matches Swift exclusions and preserves hidden notch-only items on reorder', () => {
  const mixed = [
    { id: 'shelf', type: 'notchFileShelf', notchZone: 'leftWing' },
    { id: 'music', type: 'music', align: 'left' },
    { id: 'awake', type: 'notchKeepAwake', align: 'center' },
    { id: 'mixer', type: 'notchAppVolume', align: 'center' },
    { id: 'guard', type: 'notchRunawayAlert', align: 'right' },
    { id: 'recent', type: 'notchRecentTray', align: 'right' },
    { id: 'color', type: 'notchColorPicker', align: 'center' },
    { id: 'convert', type: 'notchConvert', align: 'right' },
    { id: 'output', type: 'audioOutput', align: 'right' },
  ];

  const visible = mixed.filter(isPhysicalTouchBarVisibleItem);
  assert.deepEqual(visible.map(item => item.id), ['music', 'color', 'convert', 'output']);

  for (const control of controlCatalog.flatMap(group => group.controls)) {
    if (control.platform === 'notch') {
      assert.equal(
        isPhysicalTouchBarVisibleItem({ id: `test-${control.key}`, type: control.key }),
        false,
        `Expected notch-only control ${control.key} to be hidden on physical Touch Bar`,
      );
    }
  }

  // Reordering visible physical items must preserve every hidden winged and notch-only widget in its exact original slot.
  const reorderedVisible = [visible[3], visible[1], visible[2], visible[0]];
  const merged = mergePhysicalTouchBarItems(mixed, reorderedVisible);
  assert.deepEqual(
    merged.map(item => item.id),
    ['shelf', 'output', 'awake', 'mixer', 'guard', 'recent', 'color', 'convert', 'music'],
  );

  // Deleting a visible item skips only that visible slot while keeping hidden items in original relative order.
  const deletedVisible = [visible[0], visible[2]];
  const mergedAfterDelete = mergePhysicalTouchBarItems(mixed, deletedVisible);
  assert.deepEqual(
    mergedAfterDelete.map(item => item.id),
    ['shelf', 'music', 'awake', 'mixer', 'guard', 'recent', 'convert'],
  );

  // Newly added visible items are appended after all original slots without disturbing hidden items.
  const addedItem = { id: 'battery', type: 'battery', align: 'right' };
  const mergedAfterAdd = mergePhysicalTouchBarItems(mixed, [...visible, addedItem]);
  assert.deepEqual(
    mergedAfterAdd.map(item => item.id),
    ['shelf', 'music', 'awake', 'mixer', 'guard', 'recent', 'color', 'convert', 'output', 'battery'],
  );
});

test('hasHiddenMainRowItems detects only hidden main-row widgets and ignores wings', () => {
  assert.equal(hasHiddenMainRowItems([]), false);
  assert.equal(hasHiddenMainRowItems([{ id: 'w1', type: 'notchFileShelf', notchZone: 'leftWing' }]), false);
  assert.equal(hasHiddenMainRowItems([{ id: 'm1', type: 'music' }]), false);
  assert.equal(hasHiddenMainRowItems([
    { id: 'w1', type: 'notchFileShelf', notchZone: 'leftWing' },
    { id: 'm1', type: 'music' },
    { id: 'h1', type: 'notchKeepAwake' },
  ]), true);
});

test('physical Precise freeze round-trips all 4 starter presets back to Notch with zero overlap', () => {
  const presetIds = STARTER_PRESETS.map(preset => preset.id);
  assert.deepEqual(presetIds, ['minimalist', 'student', 'calls', 'creator']);

  for (const presetId of presetIds) {
    const notchItems = buildStarterPresetItems(presetId, { deviceMode: 'notch', showNotchFeatures: true });
    const hiddenBefore = notchItems.filter(item => !isPhysicalTouchBarVisibleItem(item));
    const visibleBefore = notchItems.filter(isPhysicalTouchBarVisibleItem);

    // Guard check: naive visible-only Precise freeze would corrupt the restored Notch main row.
    const visFrames = layoutFrames(visibleBefore);
    const naiveMerged = mergePhysicalTouchBarItems(
      notchItems,
      visibleBefore.map(item => ({ ...item, studioPosition: visFrames.get(item.id).x })),
    );
    assert.equal(
      validateRestoredMainRow(naiveMerged).valid,
      false,
      `Expected naive visible-only Precise freeze on "${presetId}" to collide with hidden Notch widgets`,
    );

    // Production fix: freezePreciseMainRow computes positions on the complete main row.
    const frozenAll = freezePreciseMainRow(notchItems);
    const restored = mergePhysicalTouchBarItems(frozenAll, frozenAll.filter(isPhysicalTouchBarVisibleItem));
    const validation = validateRestoredMainRow(restored);

    assert.equal(validation.valid, true, `Expected zero overlap restoring "${presetId}", got ${JSON.stringify(validation.overlaps)}`);
    assert.equal(validation.hasOverlap, false);
    assert.equal(validation.overlaps.length, 0);
    assert.equal(validation.outOfBounds.length, 0);
    assert.equal(overlappingItems(restored.filter(item => !item.notchZone)), false);
    assert.equal(restored.length, notchItems.length);
    assert.deepEqual(
      restored.filter(item => !isPhysicalTouchBarVisibleItem(item)).map(item => item.id),
      hiddenBefore.map(item => item.id),
    );
    assert.deepEqual(
      restored.map(item => item.id),
      notchItems.map(item => item.id),
    );
    for (const item of restored.filter(entry => !entry.notchZone)) {
      assert.ok(Number.isFinite(item.studioPosition), `Expected finite studioPosition on ${presetId}/${item.type}`);
    }
  }
});

test('validateRestoredMainRow rejects a physical coordinate edit overlapping a hidden Notch widget', () => {
  const notchItems = buildStarterPresetItems('minimalist', { deviceMode: 'notch', showNotchFeatures: true });
  const frozenAll = freezePreciseMainRow(notchItems);
  const hiddenWidget = frozenAll.find(item => !item.notchZone && !isPhysicalTouchBarVisibleItem(item));
  assert.ok(hiddenWidget, 'minimalist Notch preset should include a hidden main-row widget');

  // Deliberately move a visible physical item directly on top of the hidden Notch widget.
  const conflicting = frozenAll.map(item => (
    item.type === 'audioOutput' ? { ...item, studioPosition: hiddenWidget.studioPosition } : item
  ));
  const check = validateRestoredMainRow(conflicting);
  assert.equal(check.valid, false);
  assert.equal(check.hasOverlap, true);
  assert.ok(check.overlaps.length > 0);
  assert.ok(check.overlaps.some(entry => entry.a === hiddenWidget.id || entry.b === hiddenWidget.id));

  // Also reject out-of-bounds physical coordinates.
  const outOfBounds = frozenAll.map(item => (
    item.type === 'audioOutput' ? { ...item, studioPosition: 1050 } : item
  ));
  const boundsCheck = validateRestoredMainRow(outOfBounds);
  assert.equal(boundsCheck.valid, false);
  assert.ok(boundsCheck.outOfBounds.length > 0);
});

import {appReducer, initialState} from '../context/appReducer.js';
import {previewSurface} from '../utils/deviceMode.js';

test('Properties cannot move or widen a precise control into a hidden widget', () => {
  for (const {id} of STARTER_PRESETS) {
    const items = freezePreciseMainRow(buildStarterPresetItems(id, {deviceMode:'notch', showNotchFeatures:true}));
    const hidden = items.find(it => !it.notchZone && !isPhysicalTouchBarVisibleItem(it));
    const visible = items.find(it => isPhysicalTouchBarVisibleItem(it) && it.studioPosition < hidden.studioPosition);
    const state = {...initialState, items};
    const edit = updates => appReducer(state, {type:'UPDATE_ITEM', payload:{id:visible.id, updates}});
    assert.equal(edit({studioPosition:hidden.studioPosition}), state, id);
    assert.equal(edit({width:hidden.studioPosition - visible.studioPosition + 5}), state, id);
    assert.notEqual(edit({title:'New title'}), state);
  }
});

test('preview follows active output even when preferred editor mode differs', () => {
  const prefs = {native:true, deviceMode:'notch', simulator:false, mode:'notch'};
  assert.equal(previewSurface(prefs), 'touchbar');
  assert.equal(previewSurface({...prefs, simulator:true, mode:'bottom'}), 'floating');
  assert.equal(previewSurface({...prefs, simulator:true}), 'notch');
  assert.equal(previewSurface({...prefs, native:false}), 'notch');
});
