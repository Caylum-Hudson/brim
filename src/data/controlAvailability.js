import { controlCatalog } from './controlCatalog.js';
import { BAR_WIDTH, layoutContentScale, layoutFrames } from '../utils/positionLayout.js';

const ACCESSIBILITY_CONTROLS = new Set([
  'volumeUp', 'volumeDown', 'mute', 'previous', 'play', 'next',
  'brightnessUp', 'brightnessDown', 'illuminationUp', 'illuminationDown',
  'windowSnap', 'spotlight', 'captureArea', 'missionControl', 'appWindows',
  'escape', 'delete',
]);

// Matches TouchBarController.swift BarItemTypeDefinition.isNotchWidget.
const SWIFT_NOTCH_WIDGET_TYPES = new Set([
  'notchProfile', 'notchPin', 'notchFileShelf', 'notchAirDrop',
  'notchScratchpad', 'notchMirror', 'notchClipboard', 'notchMiniMedia',
  'notchRecentTray', 'notchAppVolume', 'notchKeepAwake', 'notchRunawayAlert',
  'notchMeetingMode',
]);

const CATALOG_PLATFORM_BY_KEY = new Map(
  controlCatalog.flatMap(group => group.controls.map(control => [control.key, control.platform])),
);

/** Resolve the active native-notch selection; returns null when notch UI is inactive or stale. */
export function resolveEffectiveNotchSelection({ liveNotch, notchSelectedId, selectedItemId, items } = {}) {
  if (!liveNotch || Boolean(selectedItemId) || !notchSelectedId) return null;
  return Array.isArray(items) && items.some(item => item.id === notchSelectedId)
    ? notchSelectedId
    : null;
}

/** Return true only for items shown on the physical Touch Bar (matching Swift isolation). */
export function isPhysicalTouchBarVisibleItem(item) {
  if (!item || Boolean(item.notchZone)) return false;
  if (SWIFT_NOTCH_WIDGET_TYPES.has(item.type)) return false;
  return CATALOG_PLATFORM_BY_KEY.get(item.type) !== 'notch';
}

export const RESTORED_ROW_OVERLAP_MESSAGE =
  'Would overlap hidden Notch widgets. Switch to Notch layout or adjust spacing first.';

/** Return true when main-row items exist that are hidden on the physical Touch Bar. */
export function hasHiddenMainRowItems(allItems) {
  return Array.isArray(allItems) && allItems.some(item => item && !item.notchZone && !isPhysicalTouchBarVisibleItem(item));
}

/** Combine updated physical Touch Bar items while preserving hidden winged and notch-only items in their original slots. */
export function mergePhysicalTouchBarItems(allItems, nextVisibleItems) {
  const source = Array.isArray(allItems) ? allItems : [];
  const next = Array.isArray(nextVisibleItems) ? nextVisibleItems : [];
  const merged = [];
  let cursor = 0;
  for (const item of source) {
    if (!isPhysicalTouchBarVisibleItem(item)) {
      merged.push(item);
    } else if (cursor < next.length) {
      merged.push(next[cursor++]);
    }
  }
  while (cursor < next.length) {
    merged.push(next[cursor++]);
  }
  return merged;
}

/** Validate the complete main row (including hidden Notch-only widgets) for overlaps or out-of-bounds frames. */
export function validateRestoredMainRow(
  mergedItems,
  { capacity, keepControlStrip, dockPreferredWidth, visibleRightEdge = BAR_WIDTH, contentScale } = {},
) {
  const mainRow = (Array.isArray(mergedItems) ? mergedItems : []).filter(item => item && !item.notchZone);
  const resolvedScale = Number.isFinite(contentScale) && contentScale > 0
    ? contentScale
    : (capacity && (!('keepControlStrip' in capacity) || keepControlStrip === undefined || capacity.keepControlStrip === keepControlStrip)
        ? layoutContentScale(capacity)
        : null) || 1;
  const layoutOpts = {
    dockPreferredWidth,
    visibleRightEdge: Number.isFinite(visibleRightEdge) ? visibleRightEdge : BAR_WIDTH,
    contentScale: resolvedScale,
  };
  const frames = layoutFrames(mainRow, layoutOpts);
  const ordered = mainRow
    .map(item => ({ id: item.id, type: item.type, ...frames.get(item.id) }))
    .sort((a, b) => a.x - b.x);
  const outOfBounds = ordered.filter(frame => frame.x < 0 || frame.x + frame.width > BAR_WIDTH);
  const overlaps = [];
  for (let i = 0; i < ordered.length; i += 1) {
    const a = ordered[i];
    for (let j = i + 1; j < ordered.length; j += 1) {
      const b = ordered[j];
      if (b.x < a.x + a.width) {
        overlaps.push({ a: a.id, b: b.id, overlap: a.x + a.width - b.x });
      }
    }
  }
  const hasOverlap = overlaps.length > 0 || outOfBounds.length > 0;
  return { valid: !hasOverlap, hasOverlap, overlaps, outOfBounds, frames };
}

// Properties can change width indirectly (format, auto-fit, title). Check the
// whole main row and leave unrelated edits and existing legacy issues alone.
export function conflictsWithRestoredRow(items, id, updates, options) {
  const item = items.find(entry => entry.id === id);
  if (!item || item.notchZone || !hasHiddenMainRowItems(items)) return false;
  const candidate = items.map(entry => entry === item ? {...item, ...updates} : entry);
  if (!candidate.some(entry => !entry.notchZone && Number.isFinite(entry.studioPosition))) return false;
  const after = validateRestoredMainRow(candidate, options);
  if (after.valid) return false;
  const before = validateRestoredMainRow(items, options);
  return after.overlaps.some(pair => !before.overlaps.some(old =>
    old.a === pair.a && old.b === pair.b && old.overlap >= pair.overlap)) ||
    after.outOfBounds.some(frame => !before.outOfBounds.some(old =>
      old.id === frame.id && old.x <= frame.x && old.x + old.width >= frame.x + frame.width));
}

/** Freeze Precise X positions across the complete main row so hidden Notch widgets do not overlap on restore. */
export function freezePreciseMainRow(allItems, layoutOptions = {}) {
  const source = Array.isArray(allItems) ? allItems : [];
  const mainRow = source.filter(item => item && !item.notchZone);
  const frames = layoutFrames(mainRow, layoutOptions);
  return source.map(item => {
    if (!item || item.notchZone) return item;
    const frame = frames.get(item.id);
    if (!frame) return item;
    const next = { ...item, studioPosition: frame.x };
    delete next.runtimePreview;
    return next;
  });
}


/** Return a live permission label without implying that unknown access is denied. */
export function getControlStatus(control, accessibilityAccess = null) {
  if (control.status.startsWith('Unavailable') || control.status === 'Built in') return control.status;

  const requirements = [];
  if (ACCESSIBILITY_CONTROLS.has(control.key) || control.status.includes('Accessibility required')) {
    requirements.push(accessibilityAccess === true
      ? 'Accessibility granted'
      : accessibilityAccess === false
        ? 'Accessibility not granted'
        : 'Accessibility status unknown');
  }

  if (/Automation|Calendar access/.test(control.status)) {
    requirements.push('Automation status unknown');
  }

  if (control.status.includes('Hardware')) requirements.push('Hardware dependent');
  if (control.status === 'Setup needed' || control.status === 'Needs checking' || control.status === 'Needs an action') {
    requirements.push(control.status);
  }

  return requirements.length ? requirements.join(' · ') : control.status;
}

export function getPermissionLabel(value) {
  if (value === true) return 'Granted';
  if (value === false) return 'Not granted';
  return 'Not checked';
}

