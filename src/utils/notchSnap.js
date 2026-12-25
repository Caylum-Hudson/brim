import {createElement} from '../data/elementDefinitions.js';
import {barOrder, notchZones, placeInRow} from './notchDrop.js';
import {distributeItemsEvenly, isPrecise} from './positionLayout.js';

// Kinds of widget that belong together, in the order they sit within a section.
// Sound goes to the left of the camera, files to the right, everything else in the middle.
const KINDS = [
  ['notch', 'leftWing', ['notchProfile', 'notchPin']],
  ['music', 'leftWing', ['music', 'notchMiniMedia', 'previous', 'play', 'next']],
  ['sound', 'leftWing', ['audioOutput', 'notchAppVolume', 'volume', 'volumeDown', 'volumeUp', 'mute', 'micMute']],
  ['open', 'bar', ['escape', 'staticButton', 'appButton', 'appBlock', 'dock', 'quickShortcut', 'spotlight', 'missionControl', 'appWindows', 'group']],
  ['focus', 'bar', ['notchKeepAwake', 'pomodoro', 'notchMeetingMode', 'dnd', 'sleep']],
  ['time', 'bar', ['timeButton', 'dateButton', 'upnext', 'weather']],
  ['tools', 'bar', ['notchScratchpad', 'notchConvert', 'notchColorPicker', 'windowSnap', 'captureArea', 'notchMirror', 'inputsource', 'delete']],
  ['display', 'bar', ['brightness', 'brightnessDown', 'brightnessUp', 'illuminationDown', 'illuminationUp', 'darkMode', 'nightShift']],
  ['readings', 'bar', ['systemMonitor', 'cpu', 'ramUsage', 'gpuUsage', 'cpuTemperature', 'network', 'notchRunawayAlert', 'battery']],
  ['files', 'rightWing', ['notchFileShelf', 'notchAirDrop', 'notchClipboard', 'notchRecentTray']],
];
const OTHER = KINDS.findIndex(([name]) => name === 'tools');
const kindOf = type => {
  const found = KINDS.findIndex(([, , types]) => types.includes(type));
  return found < 0 ? OTHER : found;
};
// Where each kind goes along Classic's bar.
const ALIGN = {notch: 'left', music: 'left', sound: 'left', open: 'left', focus: 'left', time: 'center', tools: 'center'};
const ZONES = ['leftWing', 'bar', 'rightWing'];
export const SECTION_NAMES = {leftWing: 'left side', bar: 'middle', rightWing: 'right side'};

/** The next widget after the last one of the same kind, or after the kinds that come before it. */
function slotIn(row, kind) {
  let after = -1;
  row.forEach((entry, index) => { if (kindOf(entry.type) === kind) after = index; });
  if (after < 0) row.forEach((entry, index) => { if (kindOf(entry.type) < kind) after = index; });
  return row[after + 1]?.id ?? null;
}

/**
 * Where a new widget belongs: beside widgets of the same kind, wherever those already
 * are, otherwise in the section its kind lives in.
 */
export function snapTarget(root, type, options) {
  const zones = notchZones(root.filter(Boolean), options);
  // The layout's name and the clock have places of their own beside the camera.
  if (type === 'notchProfile' && !zones.beside.left) return {zone: 'leftWing', beforeId: zones.leftWing[0]?.id ?? null};
  if (type === 'timeButton' && !zones.beside.right) return {zone: 'rightWing', beforeId: zones.rightWing[0]?.id ?? null};
  const kind = kindOf(type);
  const home = KINDS[kind][1];
  const kin = zone => zones[zone].filter(entry => kindOf(entry.type) === kind).length;
  const zone = kin(home) ? home : ZONES.reduce((best, next) => kin(next) > kin(best) ? next : best, home);
  return {zone, beforeId: slotIn(zones[zone], kind)};
}

/** The same rule inside an open group, which has a single row. */
export const snapInRow = (row, type, options) => ({zone: 'bar', beforeId: slotIn(barOrder(row, options), kindOf(type))});

/** Moves every widget to the section it belongs in, with similar ones side by side. */
export function sortByType(root, options) {
  // A floating bar has no sides, so nothing may move to one.
  const hasSides = options?.sides !== false;
  if (!hasSides) {
    const bar = root.filter(entry => !entry.notchZone);
    return [...sortZones(bar, () => 'bar', options), ...root.filter(entry => entry.notchZone)];
  }
  const clock = root.find(entry => entry.type === 'timeButton' && entry.notchZone === 'rightWing') || root.find(entry => entry.type === 'timeButton');
  return sortZones(root, entry => entry === clock ? 'rightWing' : KINDS[kindOf(entry.type)][1], options);
}

function sortZones(root, home, options) {
  const place = entry => kindOf(entry.type) * 100 + Math.max(0, KINDS[kindOf(entry.type)][2].indexOf(entry.type));
  const zones = notchZones(root, options);
  const inOrder = [zones.beside.left, ...zones.leftWing, ...zones.bar, zones.beside.right, ...zones.rightWing].filter(Boolean)
    .map((entry, index) => ({entry, index}))
    .sort((a, b) => place(a.entry) - place(b.entry) || a.index - b.index).map(({entry}) => entry);
  const sides = inOrder.filter(entry => home(entry) !== 'bar').map(entry => {
    const moved = {...entry, notchZone: home(entry)};
    for (const key of ['position', 'studioPosition', 'studioGap']) delete moved[key];
    return moved;
  });
  const row = inOrder.filter(entry => home(entry) === 'bar').map(entry => {
    const moved = {...entry};
    for (const key of ['notchZone', 'studioPosition', 'studioGap']) delete moved[key];
    return {...moved, align: ALIGN[KINDS[kindOf(entry.type)][0]] || 'right'};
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

const settingsOf = entry => JSON.stringify(Object.entries(entry).filter(([key, value]) => key !== 'id' && value !== undefined).sort());
/** Leaves the default sides out again while they are all still as Brim makes them. */
export function withoutDefaultSides(root) {
  const sides = root.filter(entry => entry.notchZone);
  const untouched = sides.length === DEFAULT_SIDES.length &&
    DEFAULT_SIDES.every(([type, zone], index) => String(sides[index].id).startsWith('side-' + type) &&
      settingsOf(sides[index]) === settingsOf(createElement(type, {notchZone: zone})));
  return untouched ? root.filter(entry => !entry.notchZone) : root;
}
