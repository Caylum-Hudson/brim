import {useEffect, useState} from 'react';
import {normalizeControlPackPreferences} from '../data/controlPacks';

const KEY = 'mtmr-control-packs';

/** Which widget packs show in the drawer, and the starred widgets. Kept on this Mac. */
export function usePackPreferences() {
  const [preferences, setPreferences] = useState(() => {
    try { return normalizeControlPackPreferences(JSON.parse(localStorage.getItem(KEY))); }
    catch { return normalizeControlPackPreferences(null); }
  });
  useEffect(() => {
    try { localStorage.setItem(KEY, JSON.stringify(preferences)); }
    catch { console.warn('Could not save widget pack preferences.'); }
  }, [preferences]);
  return [preferences, setPreferences];
}
