import {createElement} from '../data/elementDefinitions.js';
import {beside} from './notchColumns.js';
import {barOrder, notchZones, placeInRow} from './notchDrop.js';
import {distributeItemsEvenly, isPrecise} from './positionLayout.js';

// Kinds of widget that belong together, in the order they sit within a section, and each kind's own
// natural order. A widget added with a click goes to its kind's section: the layout name, music and
// sound on the left, files on the right, everything else in the middle.
const KINDS = [
  ['notch', 'leftWing', ['notchProfile', 'notchPin']],
  ['music', 'leftWing', ['music', 'notchMiniMedia', 'previous', 'play', 'next']],
  ['sound', 'leftWing', ['audioOutput', 'notchAppVolume', 'volumeDown', 'volume', 'mute', 'volumeUp', 'micMute']],
  ['open', 'bar', ['escape', 'staticButton', 'appButton', 'appBlock', 'dock', 'quickShortcut', 'spotlight', 'missionControl', 'appWindows',
    'group', 'appleScriptTitledButton', 'shellScriptTitledButton', 'exitTouchbar', 'close']],
  ['focus', 'bar', ['notchKeepAwake', 'pomodoro', 'notchMeetingMode', 'dnd', 'sleep', 'displaySleep']],
  ['time', 'bar', ['timeButton', 'dateButton', 'upnext', 'weather', 'yandexWeather', 'currency']],
  ['tools', 'bar', ['notchScratchpad', 'notchConvert', 'notchColorPicker', 'windowSnap', 'captureArea', 'notchMirror', 'inputsource', 'delete',
    'swipe', 'resolveColorDial', 'resolveNumericDial', 'resolveTimelineJog']],
  ['display', 'bar', ['brightnessDown', 'brightness', 'brightnessUp', 'illuminationDown', 'illuminationUp', 'darkMode', 'nightShift']],
  ['readings', 'bar', ['systemMonitor', 'cpu', 'ramUsage', 'gpuUsage', 'cpuTemperature', 'boardTemperature', 'network', 'notchRunawayAlert', 'battery']],
  ['files', 'rightWing', ['notchFileShelf', 'notchAirDrop', 'notchClipboard', 'notchRecentTray']],
];
const OTHER = KINDS.findIndex(([name]) => name === 'tools');
const found = key => KINDS.findIndex(([, , types]) => types.includes(key));
// Many buttons are one type with a symbol of their own, such as Spotlight.
const keyOf = item => found(item.image?.studioSymbol) < 0 ? item.type : item.image.studioSymbol;
const kindOf = item => {
  const kind = found(keyOf(item));
  return kind < 0 ? OTHER : kind;
};
const rankOf = item => Math.max(0, KINDS[kindOf(item)][2].indexOf(keyOf(item)));
/** The kind a widget was given on purpose, or null when it only falls through to the tools. */
export const kindName = item => KINDS[found(keyOf(item))]?.[0] ?? null;
// Where each kind goes along Classic's bar.
const ALIGN = {notch: 'left', music: 'left', sound: 'left', open: 'left', focus: 'left', time: 'center', tools: 'center'};
export const SECTION_NAMES = {leftWing: 'left side', bar: 'middle', rightWing: 'right side'};

/**
 * Beside its own kind, before the first that comes later in that kind's order and otherwise after
 * the last. With none of its kind there, after the kinds that come before it.
 */
function slotIn(row, item) {
  const kind = kindOf(item);
  const kin = row.filter(entry => kindOf(entry) === kind);
  const later = kin.find(entry => rankOf(entry) > rankOf(item));
  if (later) return later.id;
  let after = kin.length ? row.indexOf(kin.at(-1)) : -1;
  if (!kin.length) row.forEach((entry, index) => { if (kindOf(entry) < kind) after = index; });
  return row[after + 1]?.id ?? null;
}

/** Where a new widget belongs: in the section its kind lives in, wherever similar ones were put. */
export function snapTarget(root, item, options) {
  const zone = KINDS[kindOf(item)][1];
  return {zone, beforeId: slotIn(notchZones(root.filter(Boolean), options)[zone], item)};
}

/**
 * A clicked-in widget in its slot, without splitting a pair. A short one shares a column only with
 * its own kind, so that nothing added later has to go between two that share.
 */
export function besideKind(row, target, item, columns) {
  const kin = entry => kindName(entry) === kindName(item);
  return beside(row, target, item, columns, sides => sides.filter(side => kin(side.entry)), kin);
}

/** The same rule inside an open group, which has a single row. */
export const snapInRow = (row, item, options) => ({zone: 'bar', beforeId: slotIn(barOrder(row, options), item)});

/**
 * Moves every widget to the section it belongs in, with similar ones side by side in their natural
 * order. Heights chosen by hand stay; the automatic marks go, so short neighbors share a column.
 */
export function sortByType(root, options) {
  // A floating bar has no sides, so nothing may move to one.
  const hasSides = options?.sides !== false;
  if (!hasSides) {
    const bar = root.filter(entry => !entry.notchZone);
    return [...sortZones(bar, () => 'bar', options), ...root.filter(entry => entry.notchZone)];
  }
  return sortZones(root, entry => KINDS[kindOf(entry)][1], options);
}

function sortZones(root, home, options) {
  const place = entry => kindOf(entry) * 100 + rankOf(entry);
  const zones = notchZones(root, options);
  const inOrder = [...zones.leftWing, ...zones.bar, ...zones.rightWing]
    .map((entry, index) => ({entry, index}))
    .sort((a, b) => place(a.entry) - place(b.entry) || a.index - b.index).map(({entry}) => {
      const copy = {...entry};
      delete copy.notchAlone;
      return copy;
    });
  const sides = inOrder.filter(entry => home(entry) !== 'bar').map(entry => {
    const moved = {...entry, notchZone: home(entry)};
    for (const key of ['position', 'studioPosition', 'studioGap']) delete moved[key];
    return moved;
  });
  const row = inOrder.filter(entry => home(entry) === 'bar').map(entry => {
    const moved = {...entry};
    for (const key of ['notchZone', 'studioPosition', 'studioGap']) delete moved[key];
    return {...moved, align: ALIGN[KINDS[kindOf(entry)][0]] || 'right'};
  });
  if (!row.length || !isPrecise(root.filter(entry => !entry.notchZone))) return [...row, ...sides];
  // Classic keeps exact positions when that is how the row was built.
  try { return [...distributeItemsEvenly(row.map((entry, index) => ({...entry, studioPosition: index})), options), ...sides]; }
  catch { return [...row.reduce((placed, entry) => placeInRow(placed, entry, null, options), []), ...sides]; }
}

// Brim fills both sides itself until a layout has a widget of its own there.
const DEFAULT_SIDES = [['notchProfile', 'leftWing'], ['notchPin', 'leftWing'], ['notchFileShelf', 'rightWing'], ['notchAirDrop', 'rightWing']];
export const usesDefaultSides = root => !root.some(entry => entry.notchZone);

/**
 * The layout as the Mac shows it, with those default sides as widgets of their own, so
 * they can be picked up like any other and stay put when a new one joins them.
 */
export function withDefaultSides(root) {
  if (!usesDefaultSides(root)) return root;
  // One of them may already be somewhere else in this layout, having been moved there.
  const taken = new Set();
  const collect = entries => entries.forEach(entry => { taken.add(entry.id); collect(entry.items || []); });
  collect(root);
  return [...root, ...DEFAULT_SIDES.map(([type, notchZone]) => {
    let id = 'side-' + type;
    for (let copy = 2; taken.has(id); copy += 1) id = `side-${type}-${copy}`;
    return {...createElement(type, {notchZone}), id};
  })];
}

const settingsOf = entry => JSON.stringify(Object.entries(entry).filter(([key, value]) => !['id', 'notchAlone'].includes(key) && value !== undefined).sort());
/** Leaves the default sides out again while they are all still as Brim makes them. */
export function withoutDefaultSides(root) {
  const sides = root.filter(entry => entry.notchZone);
  const untouched = sides.length === DEFAULT_SIDES.length &&
    DEFAULT_SIDES.every(([type, zone], index) => String(sides[index].id).startsWith('side-' + type) &&
      settingsOf(sides[index]) === settingsOf(createElement(type, {notchZone: zone})));
  return untouched ? root.filter(entry => !entry.notchZone) : root;
}
