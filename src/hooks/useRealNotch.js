import {useCallback, useEffect, useEffectEvent, useMemo, useRef, useState} from 'react';
import {generateJSON} from '../utils/jsonGenerator.js';
import {notchPreviewItems} from '../utils/notchDrop.js';

// `columns` says which widgets the Mac draws half height and which of them share a place.
const NOTHING = {overflow: [], excess: 0, sides: true, columns: null};

/** Widgets in the form the Mac reads, each carrying its id so a click there finds it here. */
function forMac(items) {
  const cleaned = notchPreviewItems(items);
  return JSON.parse(generateJSON(cleaned)).map((entry, index) =>
    cleaned[index]?.id ? {...entry, studioId: String(cleaned[index].id)} : entry);
}

/**
 * Brim's window has no notch of its own. This keeps the one at the top of the screen showing the
 * layout being edited, and carries drags, clicks and highlights between the two.
 */
export function useRealNotch({live, lookOnly, stills, items, isGroup, groupPlace, defaults, layoutId, highlightedId, onEvent}) {
  const bridge = useMemo(() => live ? window.webkit?.messageHandlers?.brimNotch : null, [live]);
  const [fit, setFit] = useState(NOTHING);
  // Where the highlighted widget is, in window coordinates, so its settings can point at it.
  const [anchorX, setAnchorX] = useState(null);
  const [revision, setRevision] = useState(0);
  const lastSync = useRef(0);
  const dragToken = useRef(null);
  const [isCarrying, setIsCarrying] = useState(false);

  const sync = useEffectEvent(async () => {
    try {
      const result = await bridge.postMessage({action: 'preview', items: forMac(items), persistent: true, lookOnly, stills, isGroup, groupPlace, defaults, selectedId: highlightedId || null});
      if (!result?.shown) return;
      setFit({overflow: result.overflow || [], excess: result.excess || 0, sides: result.sides !== false,
        columns: result.tiles ? {tiles: result.tiles, pairs: result.pairs || []} : null});
      if (Number.isFinite(result.x)) setAnchorX(result.x);
    } catch { /* The notch catches up with the next change. */ }
  });
  useEffect(() => {
    if (!bridge) return undefined;
    // A single change shows at once. A burst of them, such as typing a title, waits for a pause.
    const wait = performance.now() - lastSync.current > 90 ? 0 : 90;
    lastSync.current = performance.now();
    const timer = setTimeout(() => sync(), wait);
    return () => clearTimeout(timer);
  }, [bridge, lookOnly, layoutId, isGroup, items, revision]);
  useEffect(() => {
    if (!bridge) return;
    bridge.postMessage({action: 'selectHighlight', studioId: highlightedId || null})
      .then(result => { if (Number.isFinite(result?.x)) setAnchorX(result.x); }, () => {});
  }, [bridge, highlightedId]);

  const receive = useEffectEvent(event => {
    if (!event || typeof event !== 'object') return;
    if (Number.isFinite(event.x)) setAnchorX(event.x);
    onEvent(event);
  });
  useEffect(() => {
    if (!bridge) return undefined;
    window.__brimNotchEvent = event => receive(event);
    // The Mac forgets the draft whenever another app comes forward.
    window.__brimNotchResync = () => setRevision(value => value + 1);
    return () => { delete window.__brimNotchEvent; delete window.__brimNotchResync; };
  }, [bridge]);

  const cancel = useCallback(() => {
    if (dragToken.current) bridge?.postMessage({action: 'cancel', id: dragToken.current}).catch(() => {});
    dragToken.current = null;
    setIsCarrying(false);
  }, [bridge]);
  useEffect(() => {
    window.addEventListener('blur', cancel);
    return () => { window.removeEventListener('blur', cancel); cancel(); };
  }, [cancel, layoutId]);

  return {
    fit, anchorX, isCarrying,
    /** The Mac takes over drawing a widget as soon as it is picked up here. */
    async pickUp({token, item, name, symbol, home, groups}) {
      if (!bridge) return;
      dragToken.current = token;
      const taken = await bridge.postMessage({action: 'begin', id: token, item: forMac([item])[0], name, symbol, home, groups}).catch(() => false);
      if (taken && dragToken.current === token) setIsCarrying(true);
    },
    /** Resolves to where it was dropped, or null when it was let go somewhere else. */
    async putDown() {
      const token = dragToken.current;
      if (!token || !bridge) return null;
      const target = await bridge.postMessage({action: 'finish', id: token}).catch(() => null);
      if (dragToken.current !== token) return null;
      dragToken.current = null;
      setIsCarrying(false);
      return target?.dropped ? target : null;
    },
    cancel,
    /** Shows the layout again when the notch asked for something that cannot be done. */
    resync: () => setRevision(value => value + 1),
  };
}
