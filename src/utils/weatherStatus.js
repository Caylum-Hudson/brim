/** Location access is turned off for the Mac or refused for Brim. */
export const locationOff = location => ['off', 'denied'].includes(location?.access);

/** The line under the weather City field. `location` is the Mac's answer, or null before there is one. */
export function weatherStatus({city, location, asking}) {
  const chosen = (city ?? '').trim();
  if (chosen) return `Weather for ${chosen}.`;
  if (asking) return location?.access === 'notAsked' ? 'Waiting for permission…' : 'Finding your location…';
  if (!location) return '';
  if (locationOff(location)) return 'Location access is off.';
  if (location.access === 'notAsked') return 'Location access not chosen yet.';
  return location.place ? `Current location: ${location.place}` : 'Using your current location.';
}

/** What the units control shows. "auto" follows the Mac; anything else the Mac reads as it always has. */
export function weatherUnitsChoice(item) {
  const units = String(item?.units ?? '').trim().toLowerCase();
  return units === 'auto' || units === 'imperial' ? units : 'metric';
}
