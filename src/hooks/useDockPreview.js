import {useEffect, useState} from 'react';

const EMPTY_SNAPSHOT = {revision: null, filter: undefined, apps: [], preferredWidth: null, iconSize: 32, itemSpacing: 1};

export function useDockPreview(filter, enabled = true) {
  const [snapshot, setSnapshot] = useState(EMPTY_SNAPSHOT);
  useEffect(() => {
    if (!enabled) return undefined;
    const controller = new AbortController();
    let revision = null;
    let stopped = false;
    let timer;
    const refresh = async () => {
      if (typeof document !== 'undefined' && document.visibilityState === 'hidden') {
        if (!stopped) timer = setTimeout(refresh, 2000);
        return;
      }
      try {
        const params = new URLSearchParams();
        if (revision !== null) params.set('sinceRevision', revision);
        if (filter !== undefined) params.set('filter', filter);
        const query = params.size ? `?${params}` : '';
        const response = await fetch(`/api/dock-preview${query}`, {signal:controller.signal});
        if (response.ok) {
          const next = await response.json();
          if (!stopped && next.success && !next.unchanged && Array.isArray(next.apps)) {
            revision = next.revision;
            setSnapshot({
              revision: next.revision,
              filter,
              apps: next.apps,
              preferredWidth: Number.isFinite(next.preferredWidth) ? next.preferredWidth : null,
              iconSize: Number(next.iconSize) || 32,
              itemSpacing: Number.isFinite(Number(next.itemSpacing)) ? Number(next.itemSpacing) : 1,
            });
          }
        }
      } catch { /* The preview remains empty when MTMR is unavailable. */ }
      if (!stopped) timer = setTimeout(refresh, 2000);
    };
    const onVisibility = () => {
      if (document.visibilityState === 'visible') {
        clearTimeout(timer);
        refresh();
      }
    };
    refresh();
    document.addEventListener('visibilitychange', onVisibility);
    return () => { stopped = true; controller.abort(); clearTimeout(timer); document.removeEventListener('visibilitychange', onVisibility); };
  }, [enabled, filter]);
  return enabled && snapshot.filter === filter ? snapshot : EMPTY_SNAPSHOT;
}
