// A weather city can be chosen on the notch while the editor holds its own copy of the layout.
// This brings that copy up to date, matching what StudioStore.keepingWeatherCities does on the Mac.

/** One change applied to one layout. `index` counts weather widgets in reading order. */
export function applySavedCity(items, {index, previous, city}) {
  let seen = 0;
  const walk = list => {
    let changed = false;
    const next = list.map(item => {
      if (item.type === 'weather') {
        if (seen++ !== index || (item.city ?? '').trim() !== previous) return item;
        changed = true;
        if (city) return {...item, city};
        const rest = {...item};
        delete rest.city;
        return rest;
      }
      if (!Array.isArray(item.items)) return item;
      const children = walk(item.items);
      if (children === item.items) return item;
      changed = true;
      return {...item, items: children};
    });
    return changed ? next : list;
  };
  return walk(items);
}

/** Applies each change, oldest first, to the profile it was made in. */
export function applySavedCities(items, profileId, changes) {
  return changes.filter(change => change.profile === profileId).reduce(applySavedCity, items);
}
