import { sessionError } from './launchSession.js';
import { parseJSON } from './jsonGenerator.js';
import { resolveNumericBindingError } from './resolveNumericDial.js';

export const validImage = value => typeof value === 'string' && /^data:image\/(?:png|jpeg|webp|gif);base64,[A-Za-z0-9+/]+={0,2}$/.test(value);
export const validColor = value => typeof value === 'string' && /^#(?:[a-f0-9]{3,4}|[a-f0-9]{6}|[a-f0-9]{8})$/i.test(value);
const validSymbol = value => typeof value === 'string' && /^[a-zA-Z0-9_-]+$/.test(value);
export const validBundleId = value => typeof value === 'string' && new TextEncoder().encode(value).length <= 255 && /^[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+)*$/.test(value);
const UNSAFE_TEXT_CHARS = /[\p{Cc}\n\r\u0085\u2028\u2029\u200E\u200F\u202A-\u202E\u2066-\u2069\uFEFF]/u;
const resolvePages = new Set(['media', 'photo', 'cut', 'edit', 'fusion', 'color', 'fairlight', 'deliver']);
const isRecord = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const MAX_GROUP_DEPTH = 8;
const MAX_LAYOUT_ITEMS = 256;
const MAX_WORKSPACE_ITEMS = 2048;
const LEGACY_ACTION_KEYS = ['action', 'longAction', 'url', 'longUrl', 'keycode', 'longKeycode', 'modifiers', 'longModifiers'];

function validateRawItemShape(items, label, budget, depth = 0) {
  if (depth > MAX_GROUP_DEPTH) return `${label}: Submenu nesting exceeds ${MAX_GROUP_DEPTH} levels.`;
  if (!Array.isArray(items)) return `${label} must be an array of controls.`;
  budget.layout += items.length;
  budget.workspace += items.length;
  if (budget.layout > MAX_LAYOUT_ITEMS) return 'Each layout supports up to 256 controls including nested groups.';
  if (budget.workspace > MAX_WORKSPACE_ITEMS) return 'A workspace supports up to 2048 controls including archived layouts.';
  for (const item of items) {
    if (!isRecord(item) || typeof item.type !== 'string' || !item.type.trim()) {
      return `${label}: Every control needs a type.`;
    }
    if (item.width != null && (!Number.isFinite(item.width) || item.width < 1 || item.width > 1085)) return 'Widget width must be between 1 and 1085.';
    if (item.studioPosition !== undefined && (!Number.isFinite(item.studioPosition) || item.studioPosition < 0 || item.studioPosition > 1085)) return 'Widget X position must be between 0 and 1085.';
    if (item.notchZone !== undefined && item.notchZone !== 'leftWing' && item.notchZone !== 'rightWing') {
      return `${label}: Unsupported notch zone.`;
    }
    if (item.notchZone !== undefined && depth > 0) {
      return `${label}: Notch wing placement is only supported on top-level widgets.`;
    }
    if ([item.notchTall, item.notchAlone].some(value => value !== undefined && typeof value !== 'boolean')) {
      return `${label}: Notch height settings must be true or false.`;
    }
    if (item.background !== undefined && !validColor(item.background)) return 'Expected a hexadecimal widget color.';
    if (item.title !== undefined && typeof item.title !== 'string') return `${label}: Control title must be text.`;
    if (item.type === 'staticButton' && typeof item.title !== 'string') return `${label}: Static buttons need a text title.`;
    if (item.formatTemplate !== undefined && typeof item.formatTemplate !== 'string') return `${label}: Clock format must be text.`;
    if (item.actions !== undefined) {
      if (!Array.isArray(item.actions)) return `${label}: Control actions must be a list.`;
      if (item.actions.some(action => !isRecord(action))) return `${label}: Every control action must be an object.`;
    }
    const launch = item.actions?.find(action => action.action === 'launchSession');
    if (launch) {
      if (
        item.type !== 'staticButton' ||
        item.actions.length !== 1 ||
        launch.trigger !== 'singleTap' ||
        Object.keys(launch).some(key => !['trigger', 'action', 'session'].includes(key)) ||
        LEGACY_ACTION_KEYS.some(key => item[key] !== undefined)
      ) {
        return `${label}: Invalid session button.`;
      }
      const problem = sessionError(launch.session);
      if (problem) return `${label}: ${problem}`;
    }
    if (item.type === 'appButton') {
      if (item.bundleId !== undefined && typeof item.bundleId !== 'string') return `${label}: App widget bundle identifier must be text.`;
      if (typeof item.bundleId === 'string' && item.bundleId.trim() && !validBundleId(item.bundleId.trim())) {
        return `${label}: Invalid app bundle identifier.`;
      }
      if (item.showLabel !== undefined && typeof item.showLabel !== 'boolean') return `${label}: App label setting must be true or false.`;
    }
    if (item.type === 'appBlock') {
      if (item.apps !== undefined) {
        if (!Array.isArray(item.apps) || item.apps.length > 12) return `${label}: App block supports up to 12 apps.`;
        const seen = new Set();
        for (const id of item.apps) {
          if (typeof id !== 'string' || !validBundleId(id.trim())) return `${label}: Invalid app bundle identifier in App block.`;
          const trimmed = id.trim();
          if (seen.has(trimmed)) return `${label}: Duplicate app in App block.`;
          seen.add(trimmed);
        }
      }
      if (item.autoResize !== undefined && typeof item.autoResize !== 'boolean') return `${label}: App block resize setting must be true or false.`;
    }
    if (item.type === 'windowSnap' && item.mode !== undefined) {
      if (!['strip', 'leftHalf', 'rightHalf', 'maximize', 'center'].includes(item.mode)) {
        return `${label}: Unsupported Window snap mode.`;
      }
    }
    if (item.type === 'quickShortcut' && item.shortcut !== undefined) {
      if (typeof item.shortcut !== 'string') return `${label}: Shortcut name must be text.`;
      const trimmed = item.shortcut.trim();
      if (trimmed) {
        if (trimmed.startsWith('-') || Array.from(trimmed).length > 100 || new TextEncoder().encode(trimmed).length > 400 || UNSAFE_TEXT_CHARS.test(trimmed)) {
          return `${label}: Invalid Shortcut name.`;
        }
      }
    }
    if (item.type === 'weather' && item.city !== undefined) {
      if (typeof item.city !== 'string' || item.city.trim().length > 80 || UNSAFE_TEXT_CHARS.test(item.city)) {
        return `${label}: Weather city must be 80 characters or fewer without control characters.`;
      }
    }
    if (item.type !== 'group' && item.items !== undefined) return `${label}: Only groups can contain nested items.`;
    if (item.image !== undefined) {
      if (!isRecord(item.image)) return `${label}: Control image must be an object.`;
      const keys = Object.keys(item.image);
      if (keys.some(key => !['base64', 'studioSymbol'].includes(key))) return `${label}: Unsupported control image source.`;
      if (item.image.studioSymbol !== undefined && !validSymbol(item.image.studioSymbol)) return `${label}: Invalid control symbol name.`;
      if (item.image.base64 !== undefined && typeof item.image.base64 !== 'string') return `${label}: Invalid control image data.`;
    }
    if (item.type === 'group') {
      if (!Array.isArray(item.items)) return `${label}: Group items must be an array.`;
      const nestedError = validateRawItemShape(item.items, label, budget, depth + 1);
      if (nestedError) return nestedError;
    }
  }
  return null;
}

function validateItems(items, label, budget) {
  budget.layout = 0;
  const shapeError = validateRawItemShape(items, label, budget);
  if (shapeError) return shapeError;
  const result = parseJSON(JSON.stringify(items));
  if (result.error) return `${label}: ${result.error}`;
  const validateNumeric = (controls, path) => {
    for (const item of controls) {
      if (item.type === 'resolveNumericDial') {
        if (item.step !== undefined && (!Number.isFinite(item.step) || item.step < 0.0001 || item.step > 1)) return `${path}: Resolve Adjustment Dial step must be between 0.0001 and 1.`;
        const bindingError = resolveNumericBindingError(item.binding);
        if (bindingError) return `${path}: ${bindingError}`;
      }
      if (item.type === 'group' && item.items) {
        const nestedError = validateNumeric(item.items, path);
        if (nestedError) return nestedError;
      }
    }
    return null;
  };
  return validateNumeric(result.items, label);
}

/** Validate all profile and Resolve layouts before they enter editor state. */
export function workspaceImportError(workspace) {
  if (!isRecord(workspace) || workspace.version !== 1 || !isRecord(workspace.profiles) || !isRecord(workspace.profiles.default)) {
    return 'Expected a version 1 workspace with a Default profile.';
  }

  if (workspace.settings !== undefined && !isRecord(workspace.settings)) return 'Invalid workspace settings.';
  if (workspace.settings) {
    const s = workspace.settings;
    if (s.image != null && !validImage(s.image)) return 'Expected an embedded background image.';
    if (s.accent !== undefined && !validColor(s.accent)) return 'Expected a hexadecimal accent color.';
    if (s.background !== undefined && !validColor(s.background)) return 'Expected a hexadecimal background color.';
    if (s.keepControlStrip !== undefined && typeof s.keepControlStrip !== 'boolean') return 'Invalid Control Strip setting.';
    if (s.motion !== undefined && !['off', 'subtle'].includes(s.motion)) return 'Invalid motion setting.';
    if (s.previewScalePercent !== undefined && (!Number.isFinite(s.previewScalePercent) || s.previewScalePercent < 50 || s.previewScalePercent > 100)) {
      return 'Invalid preview scale setting.';
    }
  }
  const budget = {workspace:0};
  const bundleIdentifiers = new Set();
  for (const [id, profile] of Object.entries(workspace.profiles)) {
    if (['__proto__','constructor','prototype'].includes(id)) return 'Reserved profile identifier.';
    if (!isRecord(profile)) return `Profile ${id} must be an object.`;
    if (profile.name !== undefined && typeof profile.name !== 'string') return `Profile ${id} name must be text.`;
    if (id !== 'default' && profile.enabled !== false && (typeof profile.bundleId !== 'string' || !profile.bundleId.trim())) {
      return `Enabled app profile ${id} needs a bundle identifier.`;
    }
    if (id !== 'default' && profile.enabled !== false) {
      if (bundleIdentifiers.has(profile.bundleId.trim())) return `Enabled app profiles cannot share bundle identifier ${profile.bundleId}.`;
      bundleIdentifiers.add(profile.bundleId.trim());
    }
    const itemError = validateItems(profile.items, `Profile ${id}`, budget);
    if (itemError) return itemError;

    if (profile.legacyItems !== undefined) {
      const legacyError = validateItems(profile.legacyItems, 'Archived layout', budget);
      if (legacyError) return legacyError;
    }
    if (profile.resolvePageLayouts !== undefined) {
      if (!isRecord(profile.resolvePageLayouts)) return `Resolve page layouts in profile ${id} must be an object.`;
      for (const [page, items] of Object.entries(profile.resolvePageLayouts)) {
        if (!resolvePages.has(page)) return `Resolve page ${page} is not recognized.`;
        const pageError = validateItems(items, `Resolve ${page} layout in profile ${id}`, budget);
        if (pageError) return pageError;
      }
    }
  }
  return null;
}

/** Convert only fully validated imported layouts to editor control state. */
export function restoreWorkspaceProfiles(workspace) {
  if (workspaceImportError(workspace)) return null;
  const markRetainedStudioIds = items => items.map(item => ({
    ...item,
    ...(item.studioId != null ? {preserveStudioId:true} : {}),
    ...(Array.isArray(item.items) ? {items:markRetainedStudioIds(item.items)} : {}),
  }));
  return Object.fromEntries(Object.entries(workspace.profiles).map(([id, profile]) => {
    const parsedItems = parseJSON(JSON.stringify(profile.items));
    const items = {...parsedItems, items:markRetainedStudioIds(parsedItems.items)};
    const resolvePageLayouts = profile.resolvePageLayouts
      ? Object.fromEntries(Object.entries(profile.resolvePageLayouts).map(([page, pageItems]) => {
          const parsedPageItems = parseJSON(JSON.stringify(pageItems));
          return [page, markRetainedStudioIds(parsedPageItems.items)];
        }))
      : undefined;
    return [id, {
      ...profile,
      ...(typeof profile.bundleId === "string" ? {bundleId:profile.bundleId.trim()} : {}),
      items: items.items,
      ...(resolvePageLayouts ? { resolvePageLayouts } : {}),
    }];
  }));
}
