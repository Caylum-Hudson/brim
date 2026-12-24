import { useState, useRef, useEffect, useCallback } from 'react';
import {
  SortableContext,
  horizontalListSortingStrategy,
} from '@dnd-kit/sortable';
import { useDroppable, useDndContext } from '@dnd-kit/core';
import { useApp } from '../../context/AppContext';
import { duplicateControl } from '../../utils/jsonGenerator';
import TouchBarItem from './TouchBarItem';
import './TouchBar.css';
import {nextSpacedPosition, BAR_WIDTH,isPrecise,layoutFrames,overlappingItems,spacingGap,setConsistentSpacing,contentFitWidth,distributeItemsEvenly,layoutContentScale,saveLayoutPositions} from '../../utils/positionLayout';
import ControlIcon from '../ControlIcon/ControlIcon';
import StudioIcon from '../StudioIcon';
import StripButton from './StripButton';
import ControlStripPreview from './ControlStripPreview';
import { useRuntimePermissions } from '../../context/useRuntimePermissions';
import {
  RESTORED_ROW_OVERLAP_MESSAGE,
  freezePreciseMainRow,
  hasHiddenMainRowItems,
  isPhysicalTouchBarVisibleItem,
  mergePhysicalTouchBarItems,
  validateRestoredMainRow,
} from '../../data/controlAvailability';
import { getControlInfo } from '../../data/controlCatalog';
import { getElementDefinition } from '../../data/elementDefinitions';
import {previewProjection, projectFrame} from '../../utils/previewProjection.js';
import {matchSystemMonitorRuntimePreviews} from '../../utils/systemMonitorRuntimePreview.js';

// The native capacity API reports horizontal bounds only; Touch Bar controls use a 30 pt content row.
const NATIVE_PREVIEW_HEIGHT = 30;

function NotchWingZone({
  id,
  side,
  label,
  emptyHint,
  items,
  dragging,
  selectedItemId,
  onSelectItem,
  onContextMenu,
}) {
  const { setNodeRef, isOver } = useDroppable({ id });
  return (
    <div
      ref={setNodeRef}
      className={`notch-wing-zone notch-wing-${side} ${dragging ? 'is-drop-ready' : ''} ${isOver ? 'is-over' : ''}`}
      data-notch-zone={side === 'left' ? 'leftWing' : 'rightWing'}
      aria-label={`${label} droppable zone`}
    >
      <SortableContext items={items.map(item => item.id)} strategy={horizontalListSortingStrategy}>
        {items.length > 0 ? (
          <div className="notch-wing-items">
            {items.map(item => (
              <TouchBarItem
                key={item.id}
                item={item}
                inNotchWing
                isSelected={selectedItemId === item.id}
                onSelect={() => onSelectItem(item)}
                onContextMenu={e => onContextMenu(e, item.id)}
              />
            ))}
          </div>
        ) : (
          <span className="notch-wing-empty">{emptyHint}</span>
        )}
      </SortableContext>
    </div>
  );
}

export default function TouchBar({liveNotch, surface, physicalTouchBar = false, showNotchFeatures = true, modalOpen = false, notchSelectedId = null, onClearNotchSelection, onFeedback, previewing, onPreview, dockPreview = {apps: [], preferredWidth: null}}) {
  const { undo, redo, canUndo, canRedo, items, rootItems, selectItem, selectedItemId, removeItem, addItem, reorderItems, clearNotchWings, profiles, profileId, resolvePageId, groupPath } = useApp();
  const { keepControlStrip, updateKeepControlStrip, native, layoutCapacity, systemMonitorPreviews, activeStudioGroupPath, activeRuntimeProfile, activeRuntimeResolvePage, activeRuntimeEnabled, previewScalePercent = 100, updatePreviewScalePercent } = useRuntimePermissions();
  const { active: draggedThing } = useDndContext();
  const draggingControlStrip = draggedThing?.data.current?.type === 'native-control-strip';
  const draggingWidget = Boolean(draggedThing) && !draggingControlStrip;
  const barItems = items.filter(item => (physicalTouchBar ? isPhysicalTouchBarVisibleItem(item) : !item.notchZone));
  const leftWingItems = rootItems.filter(item => item.notchZone === 'leftWing');
  const rightWingItems = rootItems.filter(item => item.notchZone === 'rightWing');
  const wingItemCount = leftWingItems.length + rightWingItems.length;
  const hasCustomWings = wingItemCount > 0;
  const [notchWingsOpen, setNotchWingsOpen] = useState(() => hasCustomWings);
  const [layoutMenuOpen, setLayoutMenuOpen] = useState(false);
  const layoutMenuRef = useRef(null);
  const layoutTriggerRef = useRef(null);
  const stripScrollerRef = useRef(null);
  const [stripOverflow, setStripOverflow] = useState({ left: false, right: false });
  const selectedWing = rootItems.find(item => item.id === selectedItemId)?.notchZone;
  useEffect(() => {
    if (selectedWing) setNotchWingsOpen(true);
  }, [selectedWing]);
  useEffect(() => {
    if (!layoutMenuOpen) return undefined;
    const onPointerDown = event => {
      if (!layoutMenuRef.current?.contains(event.target)) setLayoutMenuOpen(false);
    };
    const onKey = event => {
      if (event.key === 'Escape' && !modalOpen && !document.querySelector('dialog[open]')) {
        event.preventDefault();
        setLayoutMenuOpen(false);
        layoutTriggerRef.current?.focus();
      }
    };
    document.addEventListener('pointerdown', onPointerDown);
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('pointerdown', onPointerDown);
      document.removeEventListener('keydown', onKey);
    };
  }, [layoutMenuOpen, modalOpen]);
  const stripItemsSignature = [...leftWingItems, ...barItems, ...rightWingItems]
    .map(item => `${item.id}:${item.notchZone || 'main'}:${item.title?.trim() || item.type}`)
    .join('|');
  const getScrollBehavior = () => (
    document.querySelector('.studio-shell')?.dataset.motion === 'subtle' &&
    !window.matchMedia?.('(prefers-reduced-motion: reduce)').matches
      ? 'smooth'
      : 'auto'
  );
  const updateStripOverflow = useCallback(() => {
    const el = stripScrollerRef.current;
    if (!el) return;
    const left = el.scrollLeft > 2;
    const right = el.scrollLeft + el.clientWidth < el.scrollWidth - 2;
    setStripOverflow(prev => (prev.left === left && prev.right === right ? prev : { left, right }));
  }, []);
  useEffect(() => {
    const el = stripScrollerRef.current;
    if (!el) return undefined;
    const raf = window.requestAnimationFrame(updateStripOverflow);
    window.addEventListener('resize', updateStripOverflow);
    let observer;
    if (typeof ResizeObserver !== 'undefined') {
      observer = new ResizeObserver(updateStripOverflow);
      observer.observe(el);
    }
    return () => {
      window.cancelAnimationFrame(raf);
      window.removeEventListener('resize', updateStripOverflow);
      observer?.disconnect();
    };
  }, [updateStripOverflow, stripItemsSignature, liveNotch, showNotchFeatures]);
  useEffect(() => {
    const activeId = notchSelectedId || selectedItemId;
    if (!activeId || !stripScrollerRef.current) return;
    const chip = stripScrollerRef.current.querySelector(`[data-chip-id="${CSS?.escape ? CSS.escape(String(activeId)) : activeId}"]`);
    if (chip && typeof chip.scrollIntoView === 'function') {
      chip.scrollIntoView({ behavior: getScrollBehavior(), block: 'nearest', inline: 'nearest' });
    }
  }, [notchSelectedId, selectedItemId]);
  const scrollStripBy = direction => {
    const el = stripScrollerRef.current;
    if (!el) return;
    const delta = Math.max(120, Math.round(el.clientWidth * 0.6)) * direction;
    if (typeof el.scrollBy === 'function') el.scrollBy({ left: delta, behavior: getScrollBehavior() });
    else el.scrollLeft += delta;
  };
  const precise = isPrecise(barItems);
  const visibleRightEdge = BAR_WIDTH;
  const [containerWidth, setContainerWidth] = useState(BAR_WIDTH);
  const [contextMenu, setContextMenu] = useState(null);
  const [spacingError, setSpacingError] = useState('');
  const [placementError, setPlacementError] = useState('');
  const [placementStatus, setPlacementStatus] = useState('');
  const placementFeedbackKey = useRef(null);
  const placementContextKey = JSON.stringify([profileId, groupPath]);
  const currentPlacementKey = JSON.stringify([placementContextKey, barItems]);
  useEffect(() => {
    if (placementFeedbackKey.current !== currentPlacementKey) {
      setPlacementError('');
      setPlacementStatus('');
      placementFeedbackKey.current = null;
    }
  }, [currentPlacementKey]);
  const [previewId, setPreviewId] = useState(null);
  const [previewValue, setPreviewValue] = useState(50);
  const [controlStripExpanded, setControlStripExpanded] = useState(false);
  const gap = spacingGap(barItems);
  const expanded = barItems.find(item => item.id === previewId && ['volume','brightness'].includes(item.type));
  const showControlStrip = keepControlStrip && !expanded;
  useEffect(() => {
    if (!keepControlStrip) setControlStripExpanded(false);
  }, [keepControlStrip]);
  const saveBarItems = nextBarItems => {
    if (!physicalTouchBar) {
      reorderItems([...nextBarItems, ...items.filter(item => item.notchZone)]);
      return true;
    }
    const merged = mergePhysicalTouchBarItems(items, nextBarItems);
    if (hasHiddenMainRowItems(items) && (isPrecise(nextBarItems) || isPrecise(items))) {
      const check = validateRestoredMainRow(merged, {
        ...layoutOptions,
        capacity: layoutCapacity,
        keepControlStrip,
      });
      if (!check.valid) {
        placementFeedbackKey.current = currentPlacementKey;
        setPlacementError(RESTORED_ROW_OVERLAP_MESSAGE);
        setPlacementStatus('');
        onFeedback?.(RESTORED_ROW_OVERLAP_MESSAGE);
        return false;
      }
    }
    reorderItems(merged);
    return true;
  };
  const togglePlacement = () => {
    if (precise) {
      if (physicalTouchBar && hasHiddenMainRowItems(items)) {
        const nextAll = items.map(item => {
          if (item.notchZone) return item;
          const rest = { ...item };
          delete rest.studioPosition;
          delete rest.studioGap;
          return rest;
        });
        reorderItems(nextAll);
        return;
      }
      saveBarItems(barItems.map(item => {
        const rest = { ...item };
        delete rest.studioPosition;
        delete rest.studioGap;
        return rest;
      }));
      return;
    }
    if (physicalTouchBar && hasHiddenMainRowItems(items)) {
      const nextAll = freezePreciseMainRow(allItemsForLayout, layoutOptions);
      const check = validateRestoredMainRow(nextAll, {
        ...layoutOptions,
        capacity: layoutCapacity,
        keepControlStrip,
      });
      if (!check.valid) {
        placementFeedbackKey.current = currentPlacementKey;
        setPlacementError(RESTORED_ROW_OVERLAP_MESSAGE);
        setPlacementStatus('');
        onFeedback?.(RESTORED_ROW_OVERLAP_MESSAGE);
        return;
      }
      reorderItems(nextAll);
      setPlacementError('');
      return;
    }
    saveBarItems(barItems.map(item => ({ ...item, studioPosition: frames.get(item.id).x })));
  };
  const chooseControl = item => {
    selectItem(item.id);
    if (['volume','brightness'].includes(item.type)) { setPreviewId(item.id); setPreviewValue(50); }
  };
  const applySpacing = (value, repack = false) => {
    try {
      const source = repack ? renderItems.map(item => { const next={...item}; delete next.studioGap; return next; }) : renderItems;
      const arranged = setConsistentSpacing(source, value, layoutOptions);
      if (saveBarItems(saveLayoutPositions(barItems,arranged,{clearGaps:repack}))) {
        setSpacingError('');
      } else {
        setSpacingError(RESTORED_ROW_OVERLAP_MESSAGE);
      }
    } catch (error) { setSpacingError(error.message); }
  };
  const contentScale = layoutContentScale(layoutCapacity, {
    submenu: groupPath.length > 0,
  });
  const placementUnavailable = native && (!contentScale || layoutCapacity.keepControlStrip !== keepControlStrip);
  const autoPlaceItems = () => {
    try {
      if (placementUnavailable) throw new Error('Turn Brim on and wait for its size to be available, then try again.');
      if (native && barItems.some(item => item.type === 'dock' && item.autoResize !== false) && !Number.isFinite(dockPreview.preferredWidth)) throw new Error('Wait for the Dock preview to load, then try again.');
      const arranged = distributeItemsEvenly(renderItems, {dockPreferredWidth: dockPreview.preferredWidth, contentScale: contentScale || 1});
      const savedArranged = saveLayoutPositions(barItems,arranged,{clearGaps:true});
      if (!saveBarItems(savedArranged)) return;
      placementFeedbackKey.current = JSON.stringify([placementContextKey, savedArranged]);
      setPlacementError('');
      setPlacementStatus('Items placed evenly.');
    } catch (error) {
      placementFeedbackKey.current = currentPlacementKey;
      setPlacementError(error.message);
      setPlacementStatus('');
    }
  };
  const disableSpacing = () => {
    setSpacingError('');
    saveBarItems(barItems.map(item => { const next={...item}; delete next.studioGap; return next; }));
  };
  const containerRef = useRef(null);

  // Make the touchbar a droppable area
  const { setNodeRef, isOver } = useDroppable({
    id: 'touchbar-drop-zone',
  });
  const attachViewport = useCallback(node => {
    setNodeRef(node);
  }, [setNodeRef]);
  useEffect(() => {
    const node = containerRef.current;
    if (!node) return undefined;
    const measure = () => {
      const style = getComputedStyle(node);
      const horizontalPadding = parseFloat(style.paddingLeft || '0') + parseFloat(style.paddingRight || '0');
      const horizontalBorder = parseFloat(style.borderLeftWidth || '0') + parseFloat(style.borderRightWidth || '0');
      setContainerWidth(Math.max(1, node.clientWidth - horizontalPadding - horizontalBorder) || BAR_WIDTH);
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(node);
    return () => observer.disconnect();
  }, []);
  const matchedMonitorPreviews = matchSystemMonitorRuntimePreviews({rows:systemMonitorPreviews,profiles,profileId,resolvePageId,groupPath,activeProfile:activeRuntimeProfile,activeResolvePage:activeRuntimeResolvePage,activeGroupPath:activeStudioGroupPath,runtimeEnabled:activeRuntimeEnabled});
  const allItemsForLayout = items.map(item => item.type === 'systemMonitor' && item.autoFitContent && matchedMonitorPreviews.has(item.id)
    ? {...item,runtimePreview:matchedMonitorPreviews.get(item.id)} : item);
  const renderItems = barItems.map(item => item.type === 'systemMonitor' && item.autoFitContent && matchedMonitorPreviews.has(item.id)
    ? {...item,runtimePreview:matchedMonitorPreviews.get(item.id)} : item);
  const layoutOptions={dockPreferredWidth:dockPreview.preferredWidth,visibleRightEdge,contentScale:contentScale || 1};
  const frames=layoutFrames(renderItems,layoutOptions);
  const reservedWidth = groupPath.length ? 62 : 0;
  const physicalWidth = contentScale ? layoutCapacity.physicalWidth : BAR_WIDTH;
  const projection = previewProjection(physicalWidth, {reserved:reservedWidth, availableWidth:containerWidth, extraWidth:(showControlStrip?176:0)+2, calibration:previewScalePercent/100});
  const projectedFrames = new Map([...frames].map(([id, frame]) => [id, projectFrame(frame, projection)]));
  const previewWidth = physicalWidth + (showControlStrip ? 176 : 0);
  const hasPreviewRuler = false;
  const previewContentHeight = hasPreviewRuler ? NATIVE_PREVIEW_HEIGHT + 31 : NATIVE_PREVIEW_HEIGHT;
  const previewOuterWidth = previewWidth + 2;
  const previewOuterHeight = previewContentHeight + 2;
  const previewScaleStyle = {width:previewWidth,transform:`scale(${projection.fitScale})`,transformOrigin:'top left',marginRight:(projection.fitScale-1)*previewOuterWidth,marginBottom:(projection.fitScale-1)*previewOuterHeight};
  const previewItem = item => ({
    ...item,
    width: projectedFrames.get(item.id)?.width ?? contentFitWidth(item),
    ...(item.type==='dock'?{dockApps:dockPreview.apps,dockIconSize:dockPreview.iconSize,dockItemSpacing:dockPreview.itemSpacing}:{}),
  });
  const projectedItems = renderItems.map(item => {
    const frame=projectedFrames.get(item.id);
    return <div className="positioned-control" key={item.id} style={{left:frame.x,width:frame.width}}><TouchBarItem item={previewItem(item)} dragScale={projection.fitScale} isSelected={selectedItemId===item.id} onSelect={()=>chooseControl(item)} onContextMenu={e=>handleContextMenu(e,item.id)}/></div>;
  });
  const { setNodeRef: setControlStripSlotRef, isOver: isOverControlStripSlot } = useDroppable({
    id: 'control-strip-slot',
    disabled: keepControlStrip,
  });
  const controlStripDropTarget = !keepControlStrip && (
    <div className={`control-strip-drop-target ${draggingControlStrip ? 'is-active' : ''} ${isOverControlStripSlot ? 'is-over' : ''}`} ref={setControlStripSlotRef} aria-label="Drop to add macOS Control Strip at the right edge">
      <span>{isOverControlStripSlot ? 'Release to add Control Strip' : 'Drop Control Strip here'}</span>
    </div>
  );

  // Handle context menu
  const handleContextMenu = (e, itemId) => {
    e.preventDefault();
    e.stopPropagation();
    
    setContextMenu({
      x: e.clientX,
      y: e.clientY,
      itemId,
    });
  };

  // Close context menu on click outside
  useEffect(() => {
    const handleClickOutside = () => setContextMenu(null);
    document.addEventListener('click', handleClickOutside);
    return () => document.removeEventListener('click', handleClickOutside);
  }, []);

  // Handle keyboard shortcuts
  useEffect(() => {
    const handleKeyDown = (e) => {
      if (modalOpen || document.querySelector('dialog[open]')) return;
      if (e.defaultPrevented || e.target.isContentEditable || e.target.closest?.('input,textarea,select,[contenteditable]')) return;
      if (e.key === 'Delete' || e.key === 'Backspace') {
        const hasSelected = selectedItemId && (barItems.some(item => item.id === selectedItemId) || rootItems.some(item => item.id === selectedItemId && item.notchZone));
        if (hasSelected && document.activeElement.tagName !== 'INPUT' && document.activeElement.tagName !== 'TEXTAREA') {
          removeItem(selectedItemId);
        }
      }
      if (e.key === 'Escape') {
        if (layoutMenuOpen) return;
        selectItem(null);
        setPreviewId(null);
        setControlStripExpanded(false);
        setContextMenu(null);
        setLayoutMenuOpen(false);
      }
    };

    document.addEventListener('keydown', handleKeyDown);
    return () => document.removeEventListener('keydown', handleKeyDown);
  }, [modalOpen, layoutMenuOpen, selectedItemId, barItems, rootItems, removeItem, selectItem]);

  const itemChipLabel = item => item.title?.trim() || getControlInfo(item.type, item)?.label || getElementDefinition(item.type)?.label || item.type.replace(/^notch/, '');
  const notchSelectedItem = liveNotch && notchSelectedId ? rootItems.find(item => item.id === notchSelectedId) : null;
  const activeChipId = (liveNotch && notchSelectedId) || selectedItemId;
  return (
    <div className={`touchbar-container ${liveNotch ? 'is-live-notch-toolbar' : ''}`} ref={containerRef}>
      <div className="layout-heading">
        <strong>{liveNotch ? 'Notch layout' : surface === 'floating' ? 'Floating bar preview' : surface === 'notch' ? 'Notch preview' : 'Touch Bar preview'}</strong>
        {onPreview && (
          <button type="button" className="live-button" onClick={onPreview} disabled={!rootItems.length} title="Show the current layout on your Mac for three seconds">
            <span aria-live="polite">{previewing ? 'Previewing…' : 'Preview on Mac'}</span>
          </button>
        )}
        <div className="history-tools" role="group" aria-label="Edit history">
          <button type="button" disabled={!canUndo} onClick={undo} title="Undo" aria-label="Undo"><StudioIcon name="undo"/></button>
          <button type="button" disabled={!canRedo} onClick={redo} title="Redo" aria-label="Redo"><StudioIcon name="redo"/></button>
        </div>
        <div className="layout-menu-wrap" ref={layoutMenuRef}>
          <button
            type="button"
            ref={layoutTriggerRef}
            className="layout-menu-trigger"
            aria-haspopup="dialog"
            aria-expanded={layoutMenuOpen}
            onClick={() => setLayoutMenuOpen(open => !open)}
          >
            Layout
            <svg className="profile-chevron" width="12" height="12" viewBox="0 0 12 12" fill="none" aria-hidden="true">
              <path d="M2.75 4.5 6 7.75 9.25 4.5" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round"/>
            </svg>
          </button>
          {layoutMenuOpen && (
            <div className="layout-menu-popover" role="dialog" aria-label="Layout options">
              <div className="layout-menu-actions">
                <button
                  type="button"
                  disabled={!barItems.length}
                  onClick={() => { autoPlaceItems(); setLayoutMenuOpen(false); }}
                >
                  Auto-place evenly
                </button>
                {showNotchFeatures && (
                  <button
                    type="button"
                    disabled={!hasCustomWings}
                    onClick={() => { clearNotchWings(); setLayoutMenuOpen(false); }}
                  >
                    Reset wings
                  </button>
                )}
                {!liveNotch && showNotchFeatures && (
                  <button
                    type="button"
                    aria-pressed={notchWingsOpen}
                    onClick={() => { setNotchWingsOpen(open => !open); setLayoutMenuOpen(false); }}
                  >
                    {notchWingsOpen ? 'Hide Notch wings' : 'Show Notch wings'}
                  </button>
                )}
              </div>
              {!liveNotch && <div className="layout-menu-section"><StripButton/></div>}
              <div className="layout-menu-section">
                <div className="layout-toolbar">
                  <div><strong>Placement</strong><span>{precise ? 'Free X position' : 'Auto alignment'}</span></div>
                  <button type="button" aria-pressed={precise} onClick={togglePlacement}>{precise ? 'Use auto' : 'Precise'}</button>
                </div>
                <div className="spacing-toolbar">
                  <label><input type="checkbox" checked={gap !== null} disabled={!barItems.length} onChange={event => event.target.checked ? applySpacing(12) : disableSpacing()}/>Consistent spacing</label>
                  {gap !== null && <><label>Gap <input aria-label="Consistent spacing gap" type="number" min="0" max="64" step="1" value={gap} onChange={event => applySpacing(event.target.value)}/> units</label><button type="button" onClick={() => applySpacing(gap, true)}>Space evenly</button></>}
                </div>
                {!liveNotch && (
                  <label className="preview-calibration-control">
                    Preview width <span>{Math.min(100, previewScalePercent)}%</span>
                    <input aria-label="Preview width" type="range" min="50" max="100" step="5" value={Math.min(100, previewScalePercent)} onChange={event => updatePreviewScalePercent?.(+event.target.value)}/>
                  </label>
                )}
                {spacingError && <p className="layout-warning" role="alert">{spacingError}</p>}
              </div>
            </div>
          )}
        </div>
      </div>
      {liveNotch && showNotchFeatures && (
        <div className="notch-zones-strip" aria-label="Placed notch widgets">
          {stripOverflow.left && (
            <button type="button" className="notch-strip-nav notch-strip-nav-left" aria-label="Scroll notch widgets left" onClick={() => scrollStripBy(-1)}>
              <svg width="12" height="12" viewBox="0 0 12 12" fill="none" aria-hidden="true"><path d="M7.5 2.5 4 6l3.5 3.5" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round"/></svg>
            </button>
          )}
          <div className={`notch-strip-fade-left${stripOverflow.left ? ' is-visible' : ''}`} aria-hidden="true" />
          <div className="notch-strip-scroller" ref={stripScrollerRef} onScroll={updateStripOverflow}>
            {(leftWingItems.length > 0 || rightWingItems.length > 0 || barItems.length > 0) ? (
              <>
                {leftWingItems.length > 0 && (
                  <div className="notch-zone-group" role="group" aria-label="Left wing">
                    <span className="notch-zone-label">Left wing</span>
                    {leftWingItems.map(item => (
                      <button type="button" key={item.id} data-chip-id={item.id}
                        className={`notch-item-chip ${activeChipId === item.id ? 'selected' : ''}`}
                        onClick={() => selectItem(item.id)} onContextMenu={e => handleContextMenu(e, item.id)}>
                        <span>{itemChipLabel(item)}</span>
                      </button>
                    ))}
                  </div>
                )}
                {barItems.length > 0 && (
                  <div className="notch-zone-group" role="group" aria-label="Main bar">
                    <span className="notch-zone-label">Main bar</span>
                    {barItems.map(item => (
                      <button type="button" key={item.id} data-chip-id={item.id}
                        className={`notch-item-chip ${activeChipId === item.id ? 'selected' : ''}`}
                        onClick={() => chooseControl(item)} onContextMenu={e => handleContextMenu(e, item.id)}>
                        <span>{itemChipLabel(item)}</span>
                      </button>
                    ))}
                  </div>
                )}
                {rightWingItems.length > 0 && (
                  <div className="notch-zone-group" role="group" aria-label="Right wing">
                    <span className="notch-zone-label">Right wing</span>
                    {rightWingItems.map(item => (
                      <button type="button" key={item.id} data-chip-id={item.id}
                        className={`notch-item-chip ${activeChipId === item.id ? 'selected' : ''}`}
                        onClick={() => selectItem(item.id)} onContextMenu={e => handleContextMenu(e, item.id)}>
                        <span>{itemChipLabel(item)}</span>
                      </button>
                    ))}
                  </div>
                )}
              </>
            ) : (
              <span className="notch-zone-empty-note">No widgets placed yet</span>
            )}
          </div>
          <div className={`notch-strip-fade-right${stripOverflow.right ? ' is-visible' : ''}`} aria-hidden="true" />
          {stripOverflow.right && (
            <button type="button" className="notch-strip-nav notch-strip-nav-right" aria-label="Scroll notch widgets right" onClick={() => scrollStripBy(1)}>
              <svg width="12" height="12" viewBox="0 0 12 12" fill="none" aria-hidden="true"><path d="M4.5 2.5 8 6l-3.5 3.5" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round"/></svg>
            </button>
          )}
        </div>
      )}
      {notchSelectedItem && (
        <div className="notch-selection-bar" role="region" aria-label="Selected notch widget">
          <span className="notch-selection-label">
            <strong title={itemChipLabel(notchSelectedItem)}>{itemChipLabel(notchSelectedItem)}</strong>
          </span>
          <div className="notch-selection-btns">
            <button type="button" onClick={() => selectItem(notchSelectedItem.id)}>Edit</button>
            <button type="button" className="danger" onClick={() => { removeItem(notchSelectedItem.id); onClearNotchSelection?.(); }}>Remove</button>
          </div>
        </div>
      )}
      {!liveNotch && showNotchFeatures && notchWingsOpen && (
        <div className="notch-preview-container" aria-label="Notch wings preview">
          <div className="notch-preview-header">
            <span className="notch-preview-caption">
              {hasCustomWings
                ? 'Drag to reorder, switch wings or move a widget to the main row.'
                : 'Notch wings · drag a widget here to replace the defaults'}
            </span>
            {hasCustomWings && (
              <button
                type="button"
                className="notch-reset-button"
                onClick={clearNotchWings}
                title="Clear custom wing items and revert to default Notch wings (undoable)"
              >
                Reset wings
              </button>
            )}
          </div>
          <div className="notch-preview-shell">
            <NotchWingZone
              id="notch-left-wing"
              side="left"
              label="Left Wing"
              emptyHint={hasCustomWings?'Left wing · Drop here':'Profile + Pin · Drop here'}
              items={leftWingItems}
              dragging={draggingWidget}
              selectedItemId={selectedItemId}
              onSelectItem={item => selectItem(item.id)}
              onContextMenu={handleContextMenu}
            />
            <div className="notch-camera-cutout" aria-label="Camera notch">
              <span className="notch-camera-lens" aria-hidden="true" />
            </div>
            <NotchWingZone
              id="notch-right-wing"
              side="right"
              label="Right Wing"
              emptyHint={hasCustomWings?'Right wing · Drop here':'File shelf + AirDrop · Drop here'}
              items={rightWingItems}
              dragging={draggingWidget}
              selectedItemId={selectedItemId}
              onSelectItem={item => selectItem(item.id)}
              onContextMenu={handleContextMenu}
            />
          </div>
        </div>
      )}
      {!precise && overlappingItems(renderItems,layoutOptions) && <p role="alert" className="layout-warning">Widgets overlap. Use Auto-place evenly or remove a widget.</p>}
      {placementError && <p className="layout-warning auto-place-feedback" role="alert">{placementError}</p>}
      {placementStatus && <p className="auto-place-feedback" role="status">{placementStatus}</p>}
      {!liveNotch && expanded && <div className="expanded-slider-preview">
        <div className="expanded-slider-caption"><strong>{expanded.type === 'volume' ? 'Volume' : 'Brightness'} · expanded preview</strong><span>Preview only · adjust your Mac on the physical Touch Bar</span></div>
        <div className="preview-scale-stage" style={{...previewScaleStyle,width:previewOuterWidth}}><div className="touchbar-frame preview-projected" style={{width:previewWidth}}><div className="touchbar-screen preview-projected expanded-slider-bar" style={{width:previewWidth,height:NATIVE_PREVIEW_HEIGHT}}><button onClick={()=>setPreviewId(null)} aria-label="Close expanded slider preview">‹ Back</button><div className="expanded-slider-center"><ControlIcon type={expanded.type === 'volume' ? 'mute' : 'brightnessDown'}/><input aria-label={`${expanded.type} slider preview`} type="range" min="0" max="100" value={previewValue} onChange={event=>setPreviewValue(+event.target.value)}/><ControlIcon type={expanded.type === 'volume' ? 'volumeUp' : 'brightnessUp'}/></div></div></div></div>
      </div>}
      {!liveNotch && !expanded && <>
      {showControlStrip && controlStripExpanded ? (
        <div className="control-strip-expanded-stage">
          <div className="expanded-slider-caption control-strip-stage-header"><strong>macOS Control Strip · expanded</strong><span>Apple-style layout preview only · controls do not change your Mac</span><button type="button" onClick={()=>updateKeepControlStrip?.(false)} aria-label="Remove macOS Control Strip">Remove</button></div>
          <div className="preview-scale-stage" style={{...previewScaleStyle,width:previewOuterWidth}}><div className="touchbar-frame preview-projected" style={{width:previewWidth}}><div className="touchbar-screen preview-projected control-strip-full-screen" style={{width:previewWidth,height:NATIVE_PREVIEW_HEIGHT}}><ControlStripPreview expanded onCollapse={()=>setControlStripExpanded(false)}/></div></div></div>
        </div>
      ) : precise ? (
        <>
          <div className="preview-scale-stage precise-scale-stage" style={{...previewScaleStyle,width:previewOuterWidth}}>
            <div className={`touchbar-frame preview-projected ${showControlStrip?'with-control-strip':''} ${isOver?'drag-over':''}`} style={{width:previewWidth}}>
              <div className={`touchbar-screen preview-projected precise-preview ${showControlStrip?'with-control-strip':''}`} style={{width:previewWidth,height:NATIVE_PREVIEW_HEIGHT}}>
                <div className="precise-scroll" ref={attachViewport} style={{width:physicalWidth,flex:`0 0 ${physicalWidth}px`}}><div id="precise-touchbar-canvas" className="precise-canvas" data-base-scale={projection.baseScale} data-child-scale={projection.childScale} data-fit-scale={projection.fitScale} data-reserved={reservedWidth} style={{width:physicalWidth,height:NATIVE_PREVIEW_HEIGHT}}>{reservedWidth>0&&<div className="preview-native-navigation" style={{width:reservedWidth*projection.baseScale}} aria-label="Back to parent group"><span style={{width:54*projection.baseScale}}>‹ Back</span></div>}<SortableContext items={barItems.map(i=>i.id)} strategy={horizontalListSortingStrategy}>{projectedItems}</SortableContext></div></div>
              {showControlStrip&&<div className="control-strip-widget-slot" ref={setControlStripSlotRef}><button type="button" className="control-strip-remove" onClick={()=>updateKeepControlStrip?.(false)} aria-label="Remove macOS Control Strip" title="Remove Control Strip">×</button><ControlStripPreview expanded={false} onExpand={()=>setControlStripExpanded(true)}/></div>}
              {controlStripDropTarget}
            </div>
            </div>
          </div>
          {overlappingItems(renderItems,layoutOptions)&&<p className="layout-warning" role="status">Some controls overlap or need more room. Move them apart or adjust their widths so all content stays visible.</p>}
        </>
      ) : <div className={`touchbar-frame preview-projected ${showControlStrip?'with-control-strip':''} ${isOver ? 'drag-over' : ''}`} style={previewScaleStyle}>
        <div className={`touchbar-screen preview-projected ${showControlStrip?'with-control-strip':''}`} style={{width:previewWidth,height:previewContentHeight}}>
          <div className="touchbar-custom-region" ref={attachViewport} id="precise-touchbar-canvas" data-base-scale={projection.baseScale} data-child-scale={projection.childScale} data-fit-scale={projection.fitScale} data-reserved={reservedWidth} style={{width:physicalWidth,flex:`0 0 ${physicalWidth}px`,height:NATIVE_PREVIEW_HEIGHT,position:'relative',overflow:'hidden'}}>
          {reservedWidth>0&&<div className="preview-native-navigation" style={{width:reservedWidth*projection.baseScale}} aria-label="Back to parent group"><span style={{width:54*projection.baseScale}}>‹ Back</span></div>}
          <SortableContext items={barItems.map((i) => i.id)} strategy={horizontalListSortingStrategy}>{projectedItems}</SortableContext>
          {barItems.length===0&&<div className="touchbar-empty" style={{width:physicalWidth}}>Drop a widget here or click one {liveNotch?'below':'above'}</div>}
          </div>
          {showControlStrip&&<div className="control-strip-widget-slot" ref={setControlStripSlotRef}><button type="button" className="control-strip-remove" onClick={()=>updateKeepControlStrip?.(false)} aria-label="Remove macOS Control Strip" title="Remove Control Strip">×</button><ControlStripPreview expanded={false} onExpand={()=>setControlStripExpanded(true)}/></div>}
          {controlStripDropTarget}
        </div>
      </div>

      }
      </>}
      {/* Context Menu */}
      {contextMenu && (
        <div
          className="context-menu" role="menu" aria-label="Widget actions"
          onKeyDown={event => {
            if (event.key === 'Escape') setContextMenu(null);
            if (!['ArrowUp','ArrowDown'].includes(event.key)) return;
            event.preventDefault();
            const buttons = [...event.currentTarget.querySelectorAll('button')];
            buttons[(buttons.indexOf(event.target) + (event.key === 'ArrowUp' ? -1 : 1) + buttons.length) % buttons.length].focus();
          }}
          style={{
            position: 'fixed',
            left: Math.max(8,Math.min(contextMenu.x,window.innerWidth-170)),
            top: Math.max(8,Math.min(contextMenu.y,window.innerHeight-145)),
            zIndex: 1000,
          }}
          onClick={(e) => e.stopPropagation()}
        >
          <button
            autoFocus role="menuitem" className="context-menu-item"
            onClick={() => {
              selectItem(contextMenu.itemId);
              setContextMenu(null);
            }}
          >
            Edit
          </button>
          <button
            role="menuitem" className="context-menu-item"
            onClick={() => {
              duplicateItem(contextMenu.itemId);
              setContextMenu(null);
            }}
          >
            Duplicate
          </button>
          <div className="context-menu-divider" />
          <button
            role="menuitem" className="context-menu-item danger"
            onClick={() => {
              removeItem(contextMenu.itemId);
              setContextMenu(null);
            }}
          >
            Delete
          </button>
        </div>
      )}
    </div>
  );

  function duplicateItem(itemId) {
    const item = items.find((i) => i.id === itemId) || rootItems.find((i) => i.id === itemId && i.notchZone);
    if (item) {
      const copy = duplicateControl(item);
      if (item.notchZone) {
        copy.notchZone = item.notchZone;
        delete copy.position;
        delete copy.studioPosition;
        delete copy.studioGap;
        addItem(item.type, copy, null);
        return;
      }
      if (precise) {
        const scaledWidth = Math.ceil(contentFitWidth(copy) / (contentScale || 1));
        const collisionItems = physicalTouchBar && hasHiddenMainRowItems(items)
          ? allItemsForLayout.filter(i => !i.notchZone)
          : renderItems;
        const x = nextSpacedPosition(collisionItems, scaledWidth, spacingGap(barItems) ?? 4, layoutOptions);
        if (x === null) { setPlacementError('Make space on the bar before duplicating this widget.'); return; }
        copy.studioPosition = x;
        if (physicalTouchBar && hasHiddenMainRowItems(items)) {
          const candidate = [...items, { ...copy, id: '__dup_check__' }];
          if (!validateRestoredMainRow(candidate, { ...layoutOptions, capacity: layoutCapacity, keepControlStrip }).valid) {
            placementFeedbackKey.current = currentPlacementKey;
            setPlacementError(RESTORED_ROW_OVERLAP_MESSAGE);
            onFeedback?.(RESTORED_ROW_OVERLAP_MESSAGE);
            return;
          }
        }
      }
      addItem(item.type, copy);
    }
  }
}
