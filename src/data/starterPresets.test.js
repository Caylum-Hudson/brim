import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { STARTER_PRESETS, buildStarterPresetItems } from './starterPresets.js';
import { getControlInfo } from './controlCatalog.js';
import { generateJSON, parseJSON } from '../utils/jsonGenerator.js';
import { widgetContentWidth } from '../utils/widgetSizing.js';

const SWIFT_EXCLUDED_TOUCHBAR_WIDGETS = new Set([
  'notchProfile', 'notchPin', 'notchFileShelf', 'notchAirDrop',
  'notchScratchpad', 'notchMirror', 'notchClipboard', 'notchMiniMedia',
  'notchRecentTray', 'notchAppVolume', 'notchKeepAwake', 'notchRunawayAlert',
  'notchMeetingMode',
]);

function estimateItemWidth(item) {
  if (typeof item.width === 'number' && Number.isFinite(item.width)) return item.width;
  return widgetContentWidth(item) ?? 44;
}

describe('STARTER_PRESETS metadata', () => {
  it('exposes the 5 presets, Everyday first, with expected fields', () => {
    assert.deepEqual(
      STARTER_PRESETS.map((p) => p.id),
      ['everyday', 'minimalist', 'student', 'calls', 'creator'],
    );
    for (const preset of STARTER_PRESETS) {
      assert.equal(typeof preset.name, 'string');
      assert.ok(preset.name.length > 0);
      assert.equal(typeof preset.tagline, 'string');
      assert.ok(preset.tagline.length > 0);
      assert.equal(typeof preset.badge, 'string');
      assert.ok(preset.badge.length > 0);
      // Music alone makes macOS ask before Brim can control Spotify or Music.
      assert.doesNotMatch(`${preset.badge} ${preset.tagline} ${preset.touchBarTagline}`, /permission/i);
      assert.equal(preset.icons.length, 4);
      assert.equal(preset.touchBarIcons.length, 4);
    }
  });
});

describe('buildStarterPresetItems', () => {
  for (const preset of STARTER_PRESETS) {
    for (const deviceMode of ['notch', 'touchbar']) {
      const options = deviceMode === 'notch'
        ? { deviceMode: 'notch', showNotchFeatures: true }
        : { deviceMode: 'touchbar', showNotchFeatures: false };

      it(`${preset.id} (${deviceMode}) returns fresh unique IDs on every call`, () => {
        const first = buildStarterPresetItems(preset.id, options);
        const second = buildStarterPresetItems(preset.id, options);

        assert.ok(first.length > 0);
        assert.equal(first.length, second.length);

        const firstIds = first.map((item) => item.id);
        const secondIds = second.map((item) => item.id);
        assert.equal(new Set(firstIds).size, firstIds.length);
        assert.equal(new Set(secondIds).size, secondIds.length);
        for (const id of firstIds) {
          assert.equal(typeof id, 'string');
          assert.ok(id.length > 0);
          assert.ok(!secondIds.includes(id), `Expected fresh ID, found duplicate ${id}`);
        }
      });

      it(`${preset.id} (${deviceMode}) round-trips cleanly through generateJSON -> parseJSON`, () => {
        const items = buildStarterPresetItems(preset.id, options);
        const json = generateJSON(items);
        const parsed = parseJSON(json);

        assert.equal(parsed.error, null);
        assert.equal(parsed.items.length, items.length);
        assert.deepEqual(
          parsed.items.map((item) => item.type),
          items.map((item) => item.type),
        );
        assert.deepEqual(
          parsed.items.map((item) => item.notchZone),
          items.map((item) => item.notchZone),
        );
      });
    }

    it(`${preset.id} (touchbar) has no notchZone items, no notch-platform controls, and main-row width <= 685`, () => {
      const items = buildStarterPresetItems(preset.id, {
        deviceMode: 'touchbar',
        showNotchFeatures: false,
      });

      for (const item of items) {
        assert.equal(item.notchZone, undefined, `Unexpected notchZone on ${item.type}`);
        assert.equal(
          SWIFT_EXCLUDED_TOUCHBAR_WIDGETS.has(item.type),
          false,
          `Unexpected Swift-excluded notch widget ${item.type} in touchbar preset`,
        );
        const info = getControlInfo(item.type, item);
        assert.notEqual(
          info?.platform,
          'notch',
          `Unexpected notch-platform control ${item.type} in touchbar preset`,
        );
      }

      const totalWidth = items.reduce((sum, item) => sum + estimateItemWidth(item), 0);
      assert.ok(
        totalWidth <= 685,
        `${preset.id} touchbar total width ${totalWidth} exceeds 685`,
      );
    });

    it(`${preset.id} (notch) has <= 4 items per side and main-row width <= 900`, () => {
      const items = buildStarterPresetItems(preset.id, {
        deviceMode: 'notch',
        showNotchFeatures: true,
      });

      const leftWing = items.filter((item) => item.notchZone === 'leftWing');
      const rightWing = items.filter((item) => item.notchZone === 'rightWing');
      const mainRow = items.filter((item) => !item.notchZone);

      assert.ok(leftWing.length <= 4, `${preset.id} leftWing has ${leftWing.length} items`);
      assert.ok(rightWing.length <= 4, `${preset.id} rightWing has ${rightWing.length} items`);

      const mainWidth = mainRow.reduce((sum, item) => sum + estimateItemWidth(item), 0);
      assert.ok(
        mainWidth <= 900,
        `${preset.id} notch main-row width ${mainWidth} exceeds 900`,
      );
    });
  }

  it('Everyday has the widgets asked for, where the website shows them', () => {
    const places = items => items.map(item => `${item.notchZone ?? 'middle'}:${item.type}`);
    assert.deepEqual(places(buildStarterPresetItems('everyday')), [
      'leftWing:music', 'leftWing:upnext',
      'middle:pomodoro', 'middle:weather', 'middle:darkMode', 'middle:notchMirror',
      'rightWing:notchFileShelf', 'rightWing:notchKeepAwake', 'rightWing:notchClipboard',
    ]);
    assert.deepEqual(places(buildStarterPresetItems('everyday', {deviceMode: 'touchbar'})).map(place => place.split(':')[1]),
      ['escape', 'music', 'volume', 'darkMode', 'weather', 'pomodoro', 'battery']);
    // Nothing names a place or a key, so Weather asks for neither.
    const weather = buildStarterPresetItems('everyday').find(item => item.type === 'weather');
    assert.equal(weather.city ?? '', '');
    assert.equal(weather.api_key, '');
    // And it tells temperatures as the Mac does, on either kind of bar.
    for (const deviceMode of ['notch', 'touchbar']) {
      assert.equal(buildStarterPresetItems('everyday', {deviceMode}).find(item => item.type === 'weather').units, 'auto');
    }
  });

  it('the Mac starts someone new on exactly the Everyday pack', () => {
    const file = JSON.parse(readFileSync(new URL('../../public/everyday-layout.json', import.meta.url)));
    assert.deepEqual(file, JSON.parse(generateJSON(buildStarterPresetItems('everyday'))),
      'public/everyday-layout.json differs from the Everyday pack. Write the pack\'s generateJSON output into it.');
  });

  it('touchBarIcons omit Swift-excluded notch widgets and taglines match Touch Bar items', () => {
    for (const preset of STARTER_PRESETS) {
      for (const iconKey of preset.touchBarIcons) {
        assert.equal(
          SWIFT_EXCLUDED_TOUCHBAR_WIDGETS.has(iconKey),
          false,
          `Unexpected Swift-excluded icon ${iconKey} in ${preset.id}.touchBarIcons`,
        );
      }
      assert.equal(typeof preset.touchBarTagline, 'string');
      assert.ok(preset.touchBarTagline.length > 0);
    }
    const study = STARTER_PRESETS.find((p) => p.id === 'student');
    const calls = STARTER_PRESETS.find((p) => p.id === 'calls');
    assert.doesNotMatch(study.touchBarTagline, /scratchpad|convert/i);
    assert.doesNotMatch(calls.touchBarTagline, /app mixer/i);
  });

  it('defaults to minimalist when given an unknown presetId', () => {
    const unknown = buildStarterPresetItems('nonexistent');
    const minimalist = buildStarterPresetItems('minimalist');
    assert.deepEqual(
      unknown.map((item) => ({ type: item.type, notchZone: item.notchZone, align: item.align })),
      minimalist.map((item) => ({ type: item.type, notchZone: item.notchZone, align: item.align })),
    );
  });
});

import {normalizeSessionItems} from '../utils/launchSession.js';
import {workspaceImportError} from '../utils/workspaceValidation.js';

it('every starter saves without editing any session destination', () => {
  for (const deviceMode of ['notch', 'touchbar']) {
    for (const {id} of STARTER_PRESETS) {
      const preset = buildStarterPresetItems(id, {deviceMode, showNotchFeatures: deviceMode === 'notch'});
      const items = JSON.parse(generateJSON(normalizeSessionItems(preset)));
      assert.equal(workspaceImportError({version:1, profiles:{default:{items}}}), null, id + '/' + deviceMode);
    }
  }
});
