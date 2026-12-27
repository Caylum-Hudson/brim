// Someone new picks a notch look on first launch. Anyone updating keeps theirs and is never asked.
export const FIRST_LOOK_KEY = 'studio-first-look';
// The editor wrote these before it asked about looks, so either means Brim was already in use.
const EARLIER_KEYS = ['studio-welcome-seen', 'studio-settings'];

// 'new' until the Mac confirms it, then 'ask' until first launch ends and 'done' after. 'no' is never asked.
export function startFirstLook(read) {
  return read(FIRST_LOOK_KEY) ?? (EARLIER_KEYS.some(key => read(key) !== null) ? 'no' : 'new');
}

// The Mac may know of earlier use when the editor's own storage does not.
export function confirmFirstLook(state, mac) {
  if (state !== 'new') return state;
  return mac?.usedBefore === false ? 'ask' : 'no';
}

// The look is only worth picking where the notch is in use.
export function wantsLookStep(state, showNotchFeatures) {
  return state === 'ask' && showNotchFeatures;
}

// What the Mac shows someone new before anything is saved, as a workspace Studio can open.
export function startingWorkspace(items) {
  return {version: 1, profiles: {default: {id: 'default', name: 'Default', enabled: true, items}}};
}
