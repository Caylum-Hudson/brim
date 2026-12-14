// Keep old page layouts and a snapshot of any affected general bar for recovery.
// Neither is a source of draggable or runnable widgets in this version.
export function everydayProfiles(profiles) {
  function filter(items) {
    return items.flatMap(item => {
      if (/^(resolve|lightroom)/i.test(item.type) || /davinciresolve|lightroom/i.test(item.matchAppId)) return [];
      if (!Array.isArray(item.items)) return [item];
      return [{...item, items: filter(item.items)}];
    });
  }
  return Object.fromEntries(Object.entries(profiles).map(([id, profile]) => {
    const items = filter(profile.items);
    const changed = JSON.stringify(items) !== JSON.stringify(profile.items);
    return [id, changed ? {...profile, items, legacyItems: profile.legacyItems ?? profile.items} : profile];
  }));
}
