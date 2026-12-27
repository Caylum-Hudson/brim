/**
 * Reads a brim://notch link from Brim's website. Any website can open such a link, so all of it is
 * untrusted: every layout and widget is built afresh from the lists here, never copied.
 */
import palettes from '../data/palettes.json' with {type: 'json'};
import {knownLook} from '../data/looks.js';
import {elementTypes} from '../data/elementDefinitions.js';
import {STARTER_SESSIONS} from '../data/starterPresets.js';
import {sessionButton} from './launchSession.js';
import {validBundleId, validColor, workspaceImportError} from './workspaceValidation.js';

export const WEBSITE_LINK_LIMIT = 64 * 1024;
export const BROKEN_LINK = 'This notch link doesn’t work. Go back to the website and choose Send to Brim again.';
export const NEWER_LINK = 'This notch was made for a newer version of Brim. Update Brim, then try again.';

// What StudioStore.swift accepts.
const TYPES = new Set(('volume mute volumeDown volumeUp previous play next brightness brightnessDown brightnessUp ' +
  'illuminationDown illuminationUp timeButton pomodoro battery systemMonitor inputsource dock appButton appBlock ' +
  'windowSnap micMute audioOutput quickShortcut staticButton group escape delete exitTouchbar cpu ramUsage gpuUsage ' +
  'cpuTemperature boardTemperature weather yandexWeather currency upnext music nightShift darkMode dnd network sleep ' +
  'displaySleep close notchProfile notchPin notchFileShelf notchAirDrop notchScratchpad notchMirror notchClipboard ' +
  'notchMiniMedia notchRecentTray notchAppVolume notchKeepAwake notchRunawayAlert notchMeetingMode notchColorPicker ' +
  'notchConvert').split(' '));
// A widget with any of these does something a website has no business choosing.
const CARRIES = ['action', 'longAction', 'url', 'longUrl', 'keycode', 'longKeycode', 'modifiers', 'longModifiers',
  'source', 'alternativeImages', 'sourceApple', 'sourceBash', 'executablePath', 'shellArguments', 'actionAppleScript', 'shortcut'];
// The library's own key press buttons. A link only says which one, and where it sits.
const SHORTCUTS = ['spotlight', 'captureArea', 'missionControl', 'appWindows'];
const PRESS_KEYS = ['action', 'longAction', 'keycode', 'longKeycode', 'modifiers', 'longModifiers'];
const UNSAFE = /[\p{Cc}\u061C\u200E\u200F\u2028\u2029\u202A-\u202E\u2066-\u2069\uFEFF]/gu;

const isRecord = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const filled = value => value !== undefined && value !== null && value !== '' && !(Array.isArray(value) && !value.length);
const text = max => value => typeof value === 'string'
  ? Array.from(value.replace(UNSAFE, '')).slice(0, max).join('').trim() || undefined : undefined;
const number = (min, max) => value => Number.isFinite(value) && value >= min && value <= max ? value : undefined;
const oneOf = (...list) => value => list.includes(value) ? value : undefined;
const flag = oneOf(true, false);
const seconds = number(1, 86400);
const hours = number(-8760, 8760);
const currency = value => typeof value === 'string' && /^[A-Z]{3}$/.test(value) ? value : undefined;

const LAYOUT_KEYS = {
  title: text(60), width: number(1, 1085), align: oneOf('left', 'center', 'right'), bordered: flag,
  background: value => validColor(value) ? value : undefined, studioPosition: number(0, 1085), studioGap: number(0, 1085),
  autoFitContent: flag, notchTall: flag, notchAlone: flag,
  image: value => typeof value?.studioSymbol === 'string' && /^[a-zA-Z0-9_-]{1,80}$/.test(value.studioSymbol)
    ? {studioSymbol: value.studioSymbol} : undefined,
};
const WIDGET_KEYS = {
  timeButton: {formatTemplate: text(40), locale: text(40), timeZone: text(60)},
  pomodoro: {workTime: seconds, restTime: seconds},
  systemMonitor: {metrics: value => Array.isArray(value)
    ? [...new Set(value.filter(metric => ['cpu', 'memory', 'gpu', 'temperature'].includes(metric)))] : undefined},
  cpu: {refreshInterval: seconds},
  brightness: {refreshInterval: seconds},
  dock: {autoResize: flag},
  appBlock: {autoResize: flag},
  appButton: {showLabel: flag},
  windowSnap: {mode: oneOf('strip', 'leftHalf', 'rightHalf', 'maximize', 'center')},
  weather: {refreshInterval: seconds, units: text(10), city: text(80), icon_type: oneOf('text', 'images')},
  yandexWeather: {refreshInterval: seconds},
  currency: {refreshInterval: seconds, from: currency, to: currency, full: flag},
  upnext: {refreshInterval: seconds, from: hours, to: hours, maxToShow: number(1, 20), autoResize: flag},
  music: {refreshInterval: seconds, disableMarquee: flag},
  network: {flip: flag, units: text(10)},
};

const pick = (from, keys) => Object.fromEntries(Object.entries(keys)
  .map(([key, check]) => [key, from[key] === undefined ? undefined : check(from[key])])
  .filter(([, value]) => value !== undefined));

/** Whether all such a button carries is key presses: a web address, script or session still leaves it out. */
const onlyPresses = item => {
  const actions = item.actions ?? [];
  return Array.isArray(actions) && actions.every(entry => isRecord(entry) && entry.action === 'keyPress' &&
      Object.keys(entry).every(key => ['trigger', 'action', 'keycode', 'modifiers'].includes(key))) &&
    [item.action, item.longAction].every(action => !filled(action) || action === 'keyPress') &&
    CARRIES.every(key => PRESS_KEYS.includes(key) || !filled(item[key]));
};

/** The widget built afresh, or null when a website can't add it. */
function cleanItem(item, count, depth) {
  if (!isRecord(item) || typeof item.type !== 'string' || depth > 8) throw new Error('shape');
  const session = item.type === 'staticButton' && item.actions?.length === 1 && item.actions[0]?.action === 'launchSession';
  const picture = isRecord(item.image) ? Object.keys(item.image).some(key => key !== 'studioSymbol') : filled(item.image);
  const shortcut = item.type === 'staticButton' && SHORTCUTS.includes(item.image?.studioSymbol)
    ? elementTypes[item.image.studioSymbol] : null;
  const carries = shortcut ? !onlyPresses(item)
    : CARRIES.some(key => filled(item[key])) || (!session && filled(item.actions));
  if (!TYPES.has(item.type) || picture || carries) {
    count.leftOut += 1;
    return null;
  }
  const clean = {type: item.type, ...pick(item, LAYOUT_KEYS), ...pick(item, WIDGET_KEYS[item.type] ?? {})};
  if (depth === 0 && (item.notchZone === 'leftWing' || item.notchZone === 'rightWing')) clean.notchZone = item.notchZone;
  if (shortcut) {
    delete clean.title;
    delete clean.image;
    return {...structuredClone(shortcut.defaultProps), ...clean};
  }
  if (session) {
    // Only the name of a session is taken. What it opens is Brim's own starter contents.
    if (!Object.hasOwn(STARTER_SESSIONS, clean.title)) {
      count.leftOut += 1;
      return null;
    }
    clean.actions = sessionButton(clean.title, STARTER_SESSIONS[clean.title]).actions;
  }
  if (item.type === 'staticButton') clean.title ??= '';
  // A link can't choose which apps open.
  if (item.type === 'appButton') clean.bundleId = elementTypes.appButton.defaultProps.bundleId;
  if (item.type === 'appBlock') clean.apps = [...elementTypes.appBlock.defaultProps.apps];
  if (item.type === 'group') {
    if (!Array.isArray(item.items)) throw new Error('shape');
    clean.items = cleanItems(item.items, count, depth + 1);
    if (!clean.items.length && item.items.length) return null;
  }
  return clean;
}

function cleanItems(items, count, depth = 0) {
  if (!Array.isArray(items) || items.length > 256) throw new Error('shape');
  return items.map(item => cleanItem(item, count, depth)).filter(Boolean);
}

function cleanProfiles(profiles, count) {
  if (!isRecord(profiles) || !isRecord(profiles.default) || Object.keys(profiles).length > 40) throw new Error('shape');
  return Object.fromEntries(Object.entries(profiles).flatMap(([key, profile], index) => {
    if (!isRecord(profile)) throw new Error('shape');
    const bundleId = typeof profile.bundleId === 'string' && validBundleId(profile.bundleId) ? profile.bundleId : null;
    // A layout for an app that doesn't say which app has nowhere to go.
    if (key !== 'default' && !bundleId) return [];
    const id = /^[A-Za-z0-9_.-]{1,64}$/.test(key) && !['__proto__', 'constructor', 'prototype'].includes(key) ? key : `website-${index}`;
    return [[id, {
      id, name: text(60)(profile.name) ?? (id === 'default' ? 'Default' : 'App'), enabled: profile.enabled !== false,
      ...(id === 'default' ? {} : {bundleId}), items: cleanItems(profile.items, count),
    }]];
  }));
}

/** `{error}`, or `{profiles, palette, look, leftOut}`. A palette or look the link doesn't name is left out. */
export function readWebsiteNotch(link) {
  const broken = {error: BROKEN_LINK};
  if (typeof link !== 'string' || link.length > WEBSITE_LINK_LIMIT) return broken;
  const query = /^brim:\/\/notch\/?\?([^#]*)$/i.exec(link)?.[1];
  const params = new URLSearchParams(query ?? '');
  const [versions, layouts] = [params.getAll('v'), params.getAll('layout')];
  if (versions.length !== 1 || layouts.length !== 1 || [...params.keys()].length !== 2) return broken;
  if (versions[0] !== '1') return Number(versions[0]) > 1 ? {error: NEWER_LINK} : broken;
  try {
    if (!/^[A-Za-z0-9_-]+$/.test(layouts[0])) return broken;
    const bytes = Uint8Array.from(atob(layouts[0].replaceAll('-', '+').replaceAll('_', '/')), char => char.charCodeAt(0));
    const data = JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(bytes));
    if (!isRecord(data)) return broken;
    if (data.version !== 1) return Number(data.version) > 1 ? {error: NEWER_LINK} : broken;
    const count = {leftOut: 0};
    const profiles = cleanProfiles(data.profiles, count);
    if (workspaceImportError({version: 1, profiles})) return broken;
    const {palette, notchLook} = isRecord(data.settings) ? data.settings : {};
    return {
      profiles,
      ...(palettes.some(entry => entry.id === palette) ? {palette} : {}),
      ...(knownLook(notchLook) ? {look: notchLook} : {}),
      leftOut: count.leftOut,
    };
  } catch {
    return broken;
  }
}

/**
 * The website's layouts added to what is already there: its Default replaces the Default widgets,
 * a layout for an app replaces that app's widgets, and every other layout stays.
 */
export function mergeWebsiteNotch(current, incoming) {
  const next = {...current};
  for (const [id, profile] of Object.entries(incoming)) {
    const sameApp = Object.entries(next).filter(([key, entry]) => key !== 'default' && entry.bundleId?.trim() === profile.bundleId);
    const match = id === 'default' ? 'default' : (sameApp.find(([, entry]) => entry.enabled !== false) ?? sameApp[0])?.[0];
    if (match && next[match]) {
      next[match] = {...next[match], items: profile.items};
      continue;
    }
    let free = id;
    for (let index = 2; Object.hasOwn(next, free); index += 1) free = `${id}-${index}`;
    next[free] = {...profile, id: free};
  }
  return next;
}

export function leftOutNote(count) {
  if (!count) return '';
  return count === 1 ? '1 button was left out because a website can’t add it.'
    : `${count} buttons were left out because a website can’t add them.`;
}
