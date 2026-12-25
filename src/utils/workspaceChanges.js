import {generateJSON} from './jsonGenerator.js';
import {normalizeSessionItems} from './launchSession.js';

const serialize = items => JSON.parse(generateJSON(normalizeSessionItems(items)));

export function serializeProfiles(profiles) {
  return Object.fromEntries(Object.entries(profiles).map(([id, profile]) => {
    const {legacyItems, resolvePageLayouts, ...rest} = profile;
    return [id, {
      ...rest,
      items: serialize(profile.items),
      ...(Array.isArray(legacyItems) ? {legacyItems: serialize(legacyItems)} : {}),
      ...(resolvePageLayouts ? {resolvePageLayouts: Object.fromEntries(
        Object.entries(resolvePageLayouts).map(([page, items]) => [page, serialize(items)]),
      )} : {}),
    }];
  }));
}

/** Identifies what Apply would write. Control Strip is left out: it applies on its own. */
export function workspaceFingerprint(serializedProfiles, settings) {
  const pending = Object.entries(settings).filter(([key]) => key !== 'keepControlStrip').sort(([a], [b]) => a.localeCompare(b));
  return JSON.stringify([serializedProfiles, pending]);
}
