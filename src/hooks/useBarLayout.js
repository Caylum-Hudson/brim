import {useEffect, useRef, useState} from 'react';
import {useApp} from '../context/AppContext';
import {useRuntimePermissions} from '../context/useRuntimePermissions';
import {
  BAR_WIDTH, contentFitWidth, distributeItemsEvenly, isPrecise, layoutContentScale, layoutFrames,
  nextSpacedPosition, overlappingItems, saveLayoutPositions, setConsistentSpacing, spacingGap,
} from '../utils/positionLayout';
import {
  RESTORED_ROW_OVERLAP_MESSAGE, freezePreciseMainRow, hasHiddenMainRowItems, isPhysicalTouchBarVisibleItem,
  mergePhysicalTouchBarItems, validateRestoredMainRow,
} from '../data/controlAvailability';
import {duplicateControl} from '../utils/jsonGenerator';
import {matchSystemMonitorRuntimePreviews} from '../utils/systemMonitorRuntimePreview.js';

const withoutPlacement = item => {
  const rest = {...item};
  delete rest.studioPosition;
  delete rest.studioGap;
  return rest;
};

/** Where the widgets on the main row sit, and the ways to rearrange them. */
export function useBarLayout({physicalTouchBar, dockPreview, onFeedback}) {
  const {items, reorderItems, profiles, profileId, resolvePageId, groupPath} = useApp();
  const {
    keepControlStrip, native, layoutCapacity, systemMonitorPreviews, activeStudioGroupPath,
    activeRuntimeProfile, activeRuntimeResolvePage, activeRuntimeEnabled,
  } = useRuntimePermissions();
  const [spacingError, setSpacingError] = useState('');
  const [placementError, setPlacementError] = useState('');
  const barItems = items.filter(item => physicalTouchBar ? isPhysicalTouchBarVisibleItem(item) : !item.notchZone);
  const feedbackKey = useRef(null);
  const currentKey = JSON.stringify([profileId, groupPath, barItems]);
  useEffect(() => {
    if (feedbackKey.current !== currentKey) {
      setPlacementError('');
      feedbackKey.current = null;
    }
  }, [currentKey]);

  const monitors = matchSystemMonitorRuntimePreviews({
    rows: systemMonitorPreviews, profiles, profileId, resolvePageId, groupPath, activeProfile: activeRuntimeProfile,
    activeResolvePage: activeRuntimeResolvePage, activeGroupPath: activeStudioGroupPath, runtimeEnabled: activeRuntimeEnabled,
  });
  const withReadings = item => item.type === 'systemMonitor' && item.autoFitContent && monitors.has(item.id)
    ? {...item, runtimePreview: monitors.get(item.id)} : item;
  const allItems = items.map(withReadings);
  const renderItems = barItems.map(withReadings);
  const contentScale = layoutContentScale(layoutCapacity, {submenu: groupPath.length > 0});
  const layoutOptions = {dockPreferredWidth: dockPreview.preferredWidth, visibleRightEdge: BAR_WIDTH, contentScale: contentScale || 1};
  const frames = layoutFrames(renderItems, layoutOptions);
  const precise = isPrecise(barItems);
  const gap = spacingGap(barItems);
  const hidden = physicalTouchBar && hasHiddenMainRowItems(items);
  const fits = candidate => validateRestoredMainRow(candidate, {...layoutOptions, capacity: layoutCapacity, keepControlStrip}).valid;

  const refuse = (message, key = currentKey) => {
    feedbackKey.current = key;
    setPlacementError(message);
    if (message === RESTORED_ROW_OVERLAP_MESSAGE) onFeedback?.(message);
    return false;
  };
  const save = nextBarItems => {
    if (!physicalTouchBar) {
      reorderItems([...nextBarItems, ...items.filter(item => item.notchZone)]);
      return true;
    }
    const merged = mergePhysicalTouchBarItems(items, nextBarItems);
    if (hasHiddenMainRowItems(items) && (isPrecise(nextBarItems) || isPrecise(items)) && !fits(merged)) return refuse(RESTORED_ROW_OVERLAP_MESSAGE);
    reorderItems(merged);
    return true;
  };

  return {
    barItems, allItems, renderItems, contentScale, layoutOptions, frames, precise, gap, spacingError, placementError,
    overlaps: overlappingItems(renderItems, layoutOptions),
    togglePlacement() {
      if (precise) {
        if (hidden) reorderItems(items.map(item => item.notchZone ? item : withoutPlacement(item)));
        else save(barItems.map(withoutPlacement));
        return;
      }
      if (hidden) {
        const next = freezePreciseMainRow(allItems, layoutOptions);
        if (!fits(next)) { refuse(RESTORED_ROW_OVERLAP_MESSAGE); return; }
        reorderItems(next);
        setPlacementError('');
        return;
      }
      save(barItems.map(item => ({...item, studioPosition: frames.get(item.id).x})));
    },
    applySpacing(value, repack = false) {
      try {
        const source = repack ? renderItems.map(item => { const next = {...item}; delete next.studioGap; return next; }) : renderItems;
        const arranged = setConsistentSpacing(source, value, layoutOptions);
        setSpacingError(save(saveLayoutPositions(barItems, arranged, {clearGaps: repack})) ? '' : RESTORED_ROW_OVERLAP_MESSAGE);
      } catch (error) { setSpacingError(error.message); }
    },
    disableSpacing() {
      setSpacingError('');
      save(barItems.map(item => { const next = {...item}; delete next.studioGap; return next; }));
    },
    autoPlace() {
      try {
        if (native && (!contentScale || layoutCapacity.keepControlStrip !== keepControlStrip)) {
          throw new Error('Turn Brim on and wait for its size to be available, then try again.');
        }
        if (native && barItems.some(item => item.type === 'dock' && item.autoResize !== false) && !Number.isFinite(dockPreview.preferredWidth)) {
          throw new Error('Wait for the Dock preview to load, then try again.');
        }
        const arranged = saveLayoutPositions(barItems, distributeItemsEvenly(renderItems, layoutOptions), {clearGaps: true});
        if (!save(arranged)) return;
        setPlacementError('');
        onFeedback?.({text: 'Widgets spread evenly', canUndo: true});
      } catch (error) { refuse(error.message); }
    },
    /** A copy of a main-row widget with a free place of its own, or null when there is none. */
    copyOf(item) {
      const copy = duplicateControl(item);
      if (!precise) return copy;
      const width = Math.ceil(contentFitWidth(copy) / (contentScale || 1));
      const x = nextSpacedPosition(hidden ? allItems.filter(entry => !entry.notchZone) : renderItems, width, gap ?? 4, layoutOptions);
      if (x === null) { refuse('Make space on the bar before duplicating this widget.'); return null; }
      copy.studioPosition = x;
      if (hidden && !fits([...items, {...copy, id: '__dup_check__'}])) { refuse(RESTORED_ROW_OVERLAP_MESSAGE); return null; }
      return copy;
    },
  };
}
