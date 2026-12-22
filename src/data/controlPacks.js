import { controlCatalog } from './controlCatalog.js';

export const controlPacks = controlCatalog;
export const defaultControlPackPreferences = {
  installed: controlPacks.map(({ id }) => id),
  hidden: [],
  favorites: [],
};

export function normalizeControlPackPreferences(value) {
  const validIds = new Set(controlPacks.map(({ id }) => id));
  const validKeys = new Set(controlPacks.flatMap(({ controls }) => controls.map(({ key }) => key)));
  const list = (candidate, valid) => Array.isArray(candidate)
    ? [...new Set(candidate.filter((item) => valid.has(item)))]
    : [];
  // Older installations had one flat library. Treat missing preferences as that
  // complete library so an upgrade never hides controls from existing users.
  let installed = value && Array.isArray(value.installed)
    ? list(value.installed, validIds)
    : [...defaultControlPackPreferences.installed];
  const hidden = list(value?.hidden, validIds);
  // Existing users with the full previous 4-pack library automatically receive
  // the new Notch & Shelf pack unless they explicitly hid it.
  if (
    value
    && Array.isArray(value.installed)
    && value.notchMigrated !== true
    && !installed.includes('notch')
    && !hidden.includes('notch')
    && ['sound-media', 'display-keyboard', 'time-status', 'navigation'].every((id) => installed.includes(id))
  ) {
    installed = [...installed, 'notch'];
  }
  return {
    installed,
    ...(value?.notchMigrated || installed.includes('notch') ? {notchMigrated:true} : {}),
    hidden,
    favorites: list(value?.favorites, validKeys),
    addedAt: Object.fromEntries(Object.entries(value?.addedAt || {}).filter(([id, timestamp]) => validIds.has(id) && Number.isFinite(timestamp))),
  };
}

export function visibleControlPacks(preferences) {
  const normalized = normalizeControlPackPreferences(preferences);
  return controlPacks.filter((pack) => normalized.installed.includes(pack.id)
    && !normalized.hidden.includes(pack.id));
}

export function hiddenControlPacks(preferences) {
  const normalized = normalizeControlPackPreferences(preferences);
  return controlPacks.filter((pack) => normalized.installed.includes(pack.id)
    && normalized.hidden.includes(pack.id));
}
