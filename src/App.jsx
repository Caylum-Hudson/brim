import {useEffect, useEffectEvent, useMemo, useRef, useState} from 'react';
import {
  DndContext, DragOverlay, KeyboardSensor, PointerSensor, pointerWithin, rectIntersection, useSensor, useSensors,
} from '@dnd-kit/core';
import {arrayMove, sortableKeyboardCoordinates} from '@dnd-kit/sortable';
import {TrialProvider, useApp} from './context/AppContext';
import {useRuntimePermissions} from './context/useRuntimePermissions';
import {useBarLayout} from './hooks/useBarLayout';
import {useDockPreview} from './hooks/useDockPreview';
import {useRealNotch} from './hooks/useRealNotch';
import NotchStrip from './components/Notch/NotchStrip';
import PropertiesPanel from './components/Properties/PropertiesPanel';
import Backdrop from './components/Studio/Backdrop';
import Bubble from './components/Studio/Bubble';
import FullBarBubble from './components/Studio/FullBarBubble';
import LayoutsList from './components/Studio/LayoutsList';
import NotchGuide from './components/Studio/NotchGuide';
import StudioTools from './components/Studio/StudioTools';
import WidgetDrawer from './components/Studio/WidgetDrawer';
import WidgetMenu from './components/Studio/WidgetMenu';
import TouchBar from './components/TouchBar/TouchBar';
import ControlIcon from './components/ControlIcon/ControlIcon';
import WidgetSymbol from './components/WidgetSymbol';
import {createElement} from './data/elementDefinitions';
import {
  RESTORED_ROW_OVERLAP_MESSAGE, hasHiddenMainRowItems, isPhysicalTouchBarVisibleItem, validateRestoredMainRow,
} from './data/controlAvailability';
import {isPointerWithinViewport} from './utils/dragViewport';
import {duplicateControl} from './utils/jsonGenerator';
import {beside, keepColumns, pairsIn, stepped, withMarks} from './utils/notchColumns.js';
import {groupLastWidgets, groupPlace, notchZones, placeNotchDrop, wingOverflowMessage} from './utils/notchDrop';
import {
  SECTION_NAMES, besideKind, snapInRow, snapTarget, sortByType, usesDefaultSides, withDefaultSides, withoutDefaultSides,
} from './utils/notchSnap.js';
import {
  BAR_WIDTH, contentMinimumWidth, isPrecise, itemWidth, layoutFrames, snapPosition, spacingGap,
} from './utils/positionLayout';
import {screenDeltaToLogical, screenXToLogical} from './utils/previewProjection.js';
import {needsSetup, widgetName} from './utils/widgetSetup.js';

const NOTCH_LEFT_WING_ID = 'notch-left-wing';
const NOTCH_RIGHT_WING_ID = 'notch-right-wing';
const ZONES = ['leftWing', 'bar', 'rightWing'];
const NO_ROOM = 'No room here. Move a widget, or spread them evenly from the Arrange menu.';
const wingZoneForDropId = id =>
  id === NOTCH_LEFT_WING_ID ? 'leftWing' : id === NOTCH_RIGHT_WING_ID ? 'rightWing' : null;
const paletteSource = data => createElement(data.elementType, data.template);

export function AppContent({
  tab, tabs, onTab, header, headerProps, notchOff, layouts, children, trial = null, look = 'dials',
  liveNotch, surface, physicalTouchBar = false, deviceMode = 'notch', showNotchFeatures = true, onFeedback,
}) {
  const {native, updateKeepControlStrip} = useRuntimePermissions();
  const {
    addItem, selectItem, deselectItem, removeItem, items, rootItems, reorderItems, reorderRootItems, moveItem, updateItem,
    selectedItemId, profileId, groupPath, groupNames, enterGroup, leaveGroup,
  } = useApp();
  const editing = tab === 'Studio';
  // The Mac's own notch is the only place a notch layout is shown and arranged.
  const onNotch = surface === 'notch';
  // Classic is still a bar with widths and positions.
  const isClassic = onNotch && look === 'classic';
  // The bar above the Dock has no sides.
  const showsSides = showNotchFeatures && surface !== 'floating';
  const inGroup = groupPath.length > 0;
  const isVisibleBarItem = item => (physicalTouchBar ? isPhysicalTouchBarVisibleItem(item) : !item.notchZone);
  const barItems = items.filter(isVisibleBarItem);
  const dockForPreview = barItems.find(item => item.type === 'dock');
  const dockPreview = useDockPreview(dockForPreview ? (dockForPreview.filter ?? '') : undefined, native && Boolean(dockForPreview) && (tab === 'Studio' || tab === 'Browse'));
  const bar = useBarLayout({physicalTouchBar, dockPreview, onFeedback});
  const layoutItems = bar.renderItems;
  const contentScale = bar.contentScale || 1;
  const placeOptions = {dockPreferredWidth: dockPreview.preferredWidth, contentScale};
  const getDropWingZone = overId => {
    const direct = wingZoneForDropId(overId);
    if (direct) return direct;
    const overItem = rootItems.find(item => item.id === overId);
    return overItem?.notchZone === 'leftWing' || overItem?.notchZone === 'rightWing' ? overItem.notchZone : null;
  };

  // What the real notch shows: the layout being edited, an open group, or a setup being tried.
  const wholeLayout = useMemo(() => onNotch ? withDefaultSides(rootItems) : rootItems, [onNotch, rootItems]);
  const showsGroup = inGroup && !trial;
  const shown = trial ? trial.items : showsGroup ? items : wholeLayout;
  const row = showsGroup ? items : wholeLayout;
  const zones = showsGroup ? {leftWing: [], bar: notchZones(items, bar.layoutOptions).bar, rightWing: []} : notchZones(wholeLayout, bar.layoutOptions);

  const [activeId, setActiveId] = useState(null);
  const [activeType, setActiveType] = useState(null);
  const [activeData, setActiveData] = useState(null);
  const clearDrag = () => {
    setActiveId(null);
    setActiveType(null);
    setActiveData(null);
  };
  const sensors = useSensors(
    useSensor(PointerSensor, {activationConstraint: {distance: 5}}),
    useSensor(KeyboardSensor, {coordinateGetter: sortableKeyboardCoordinates}),
  );

  const collisionDetection = (args) => {
    // Nothing in the window takes a drop while the Mac's own notch is the one being edited.
    if (onNotch) return [];
    const isControlStripWidget = args.active.data.current?.type === 'native-control-strip';
    const pointerCollisions = args.pointerCoordinates ? pointerWithin(args) : [];
    const rectCollisions = rectIntersection(args);

    if (isControlStripWidget) {
      const ptr = pointerCollisions.filter(c => c.id === 'control-strip-slot');
      return ptr.length > 0 ? ptr : rectCollisions.filter(c => c.id === 'control-strip-slot');
    }

    // Never allow normal widgets to drop directly on top of the reserved Control Strip lane
    if (pointerCollisions.some(c => c.id === 'control-strip-slot')) {
      return [];
    }

    const pickMatches = (collisions) => {
      const withoutControlStrip = collisions.filter(c => c.id !== 'control-strip-slot');
      const wingZoneCollisions = withoutControlStrip.filter(collision => {
        if (collision.id === NOTCH_LEFT_WING_ID || collision.id === NOTCH_RIGHT_WING_ID) return true;
        const item = rootItems.find(entry => entry.id === collision.id);
        return item?.notchZone === 'leftWing' || item?.notchZone === 'rightWing';
      });
      if (wingZoneCollisions.length > 0) {
        const wingItemCollisions = wingZoneCollisions.filter(
          collision => collision.id !== NOTCH_LEFT_WING_ID && collision.id !== NOTCH_RIGHT_WING_ID
        );
        return wingItemCollisions.length > 0 ? wingItemCollisions : wingZoneCollisions;
      }
      return withoutControlStrip.filter(collision => {
        if (collision.id === NOTCH_LEFT_WING_ID || collision.id === NOTCH_RIGHT_WING_ID) return false;
        const item = rootItems.find(entry => entry.id === collision.id);
        return item ? isVisibleBarItem(item) : true;
      });
    };

    // Accept either pointer-within OR widget-rect-overlap so placing into wings or the bar always works
    const fromPointer = pickMatches(pointerCollisions);
    if (fromPointer.length > 0) return fromPointer;
    const fromRect = pickMatches(rectCollisions);
    if (fromRect.length > 0) return fromRect;

    const pointer = args.pointerCoordinates;
    const viewport = args.droppableRects.get('touchbar-drop-zone');
    if (!isPointerWithinViewport(pointer, viewport)) return [];
    return [];
  };

  // Picked on the notch, or with the keyboard, without its settings being open.
  const [pickedId, setPickedId] = useState(null);
  const findWidget = id => row.find(item => item.id === id) || rootItems.find(item => item.id === id);
  // With the notch off nothing shows which one is picked, so Delete must not reach it.
  const highlighted = editing && !trial ? findWidget(selectedItemId || (notchOff ? null : pickedId)) : null;
  const highlightedId = highlighted?.id ?? null;
  const pick = id => { deselectItem(); setPickedId(id); };
  // Brim's own default widgets have nothing to set until the layout has made them its own.
  const isDefault = item => usesDefaultSides(rootItems) && !rootItems.includes(item) && !showsGroup;
  const openSettings = item => {
    if (selectedItemId === item.id || isDefault(item)) pick(item.id);
    else { setPickedId(null); selectItem(item.id); }
  };

  const announceAdded = (item, zone) => {
    if (needsSetup(item)) return;
    onFeedback?.({text: zone && !inGroup ? `Added ${widgetName(item)} to the ${SECTION_NAMES[zone]}` : `Added ${widgetName(item)}`, canUndo: true});
  };
  const saveLayout = next => reorderRootItems(withoutDefaultSides(next));
  // The rows the Mac shows, left to right. An open group, and a floating bar, have only one.
  const rowsOf = list => {
    const found = notchZones(list, bar.layoutOptions);
    return inGroup || !notch.fit.sides ? [found.bar] : [found.leftWing, found.bar, found.rightWing];
  };
  const rowFor = (list, zone) => rowsOf(list).length === 1 ? rowsOf(list)[0] : notchZones(list, bar.layoutOptions)[zone];
  /** `next` with its automatic height marks, so the columns an edit did not touch stay as they were. */
  const keep = (previous, next, change) => keepColumns(rowsOf(previous), rowsOf(next), next, notch.fit.columns, change);
  const snapFor = item => {
    let target;
    if (inGroup) target = snapInRow(items, item, bar.layoutOptions);
    // Classic as a floating bar has no sides to snap to.
    else if (!notch.fit.sides) target = snapInRow(wholeLayout.filter(entry => !entry.notchZone), item, bar.layoutOptions);
    else target = snapTarget(wholeLayout, item, bar.layoutOptions);
    return besideKind(rowFor(row, target.zone), target, item, notch.fit.columns);
  };
  /** Put a widget where it snapped, was dropped, or was moved to with the keyboard. */
  const placeOnNotch = (source, target, isNew = false) => {
    if (target.groupId) {
      const group = row.find(item => item.id === target.groupId && item.type === 'group');
      // An undo can take the group away while a widget is on its way to it.
      if (!group) { notch.resync(); onFeedback?.('That group is no longer there.'); return false; }
      if (isNew) addItem(source.type, source, target.groupId, {select: false});
      else {
        const previous = inGroup ? items : wholeLayout;
        const inside = {...source, notchZone: undefined, notchTall: undefined, notchAlone: undefined, studioPosition: undefined, studioGap: undefined};
        const next = previous.filter(item => item.id !== source.id).map(item =>
          item.id === target.groupId ? {...item, items: [...(item.items || []), inside]} : item);
        const marked = target.alone ? withMarks(next, rowsOf(next), target.alone) : keep(previous, next, {moved: source.id});
        if (inGroup) reorderItems(marked); else saveLayout(marked);
      }
      // Something to fill in first: open the group, so its settings can be shown.
      if (isNew && needsSetup(source)) { enterGroup(group.id); selectItem(source.id); }
      onFeedback?.({text: `${isNew ? 'Added' : 'Moved'} ${widgetName(source)} ${isNew ? 'to' : 'into'} ${widgetName(group)}`, canUndo: true});
      return true;
    }
    const previous = inGroup ? items : wholeLayout;
    // A group has one row, whichever piece it came from.
    const next = placeNotchDrop(previous, source, inGroup ? {...target, zone: 'bar'} : target, placeOptions);
    if (!next) { onFeedback?.(NO_ROOM); return false; }
    // A drag says which widgets keep a whole place, so the drop is what was shown.
    const marked = target.alone ? withMarks(next, rowsOf(next), target.alone) : keep(previous, next, {moved: source.id, partner: target.pairId});
    if (inGroup) reorderItems(marked); else saveLayout(marked);
    return true;
  };
  const addToNotch = (source, target = snapFor(source)) => {
    if (!placeOnNotch(source, target, true) || target.groupId) return;
    if (needsSetup(source)) { setPickedId(null); selectItem(source.id); }
    announceAdded(source, target.zone);
  };
  const addWidget = control => {
    const type = control.template ? 'staticButton' : control.key;
    if (onNotch) { addToNotch(createElement(type, control.template)); return; }
    const added = addItem(type, control.template);
    if (added) announceAdded(added);
  };
  const removeWidget = id => {
    const removed = findWidget(id);
    if (!removed) return;
    if (!onNotch) removeItem(id);
    else {
      const previous = inGroup ? items : wholeLayout;
      const next = keep(previous, previous.filter(item => item.id !== id), {moved: id});
      if (inGroup) reorderItems(next); else saveLayout(next);
      if (selectedItemId === id) deselectItem();
    }
    setPickedId(null);
    const lastSide = onNotch && !inGroup && removed.notchZone && !wholeLayout.some(item => item.notchZone && item.id !== id);
    onFeedback?.({text: `Removed ${widgetName(removed)}${lastSide ? '. With nothing on either side, Brim shows its own widgets there' : ''}`, canUndo: true});
  };
  const zoneOf = item => ZONES.find(zone => zones[zone].includes(item)) || item.notchZone;
  const duplicateWidget = id => {
    const source = findWidget(id);
    if (!source) return;
    let copy;
    if (onNotch) {
      copy = createElement(source.type, duplicateControl(source));
      const zone = zoneOf(source);
      // Right after it, or after the one it shares a place with.
      const list = zones[zone];
      let columns = notch.fit.columns;
      // The copy is as tall as what it was made from.
      if (columns && columns.tiles[source.id] !== undefined) columns = {...columns, tiles: {...columns.tiles, [copy.id]: columns.tiles[source.id]}};
      const after = list[list.indexOf(source) + 1];
      const pair = pairsIn([list], columns || undefined).find(([a]) => a === source.id);
      const beforeId = columns && pair?.[1] === after?.id ? list[list.indexOf(source) + 2]?.id ?? null : after?.id ?? null;
      if (!placeOnNotch(copy, beside(list, {zone, beforeId}, copy, columns), true)) return;
    } else if (source.notchZone) {
      copy = addItem(source.type, {...duplicateControl(source), notchZone: source.notchZone}, null, {select: false});
    } else {
      const placed = bar.copyOf(source);
      if (!placed) return;
      copy = addItem(source.type, placed, undefined, {select: false});
    }
    pick(onNotch ? copy.id : null);
    onFeedback?.({text: `Duplicated ${widgetName(source)}`, canUndo: true});
  };
  // Onto the end of a section, sharing with a lone short widget there.
  const atEdge = (item, zone, fromLeft) => beside(zones[zone], {zone, beforeId: fromLeft ? zones[zone][0]?.id ?? null : null}, item, notch.fit.columns);
  const moveByKey = (item, step) => {
    const zone = zoneOf(item);
    const within = stepped(zones[zone], item, step, notch.fit.columns);
    let target = within && {...within, zone};
    if (!target) {
      const next = inGroup || !notch.fit.sides ? null : ZONES[ZONES.indexOf(zone) + step];
      if (!next) return;
      target = atEdge(item, next, step > 0);
    }
    if (!placeOnNotch(item, target)) return;
    if (target.zone !== zone) onFeedback?.({text: `Moved ${widgetName(item)} to the ${SECTION_NAMES[target.zone]}`, canUndo: true});
  };
  const sortWidgets = () => {
    saveLayout(sortByType(wholeLayout, {...placeOptions, sides: notch.fit.sides}));
    pick(null);
    onFeedback?.({text: 'Sorted your widgets by type', canUndo: true});
  };

  const handleNotchEvent = ({type, studioId, target, zone}) => {
    if (trial) return;
    if (type === 'select' && !studioId) { pick(null); return; }
    const item = row.find(entry => entry.id === studioId);
    if (!item) return;
    // Its settings are in Studio.
    if (!editing && ['pick', 'select', 'edit'].includes(type)) onTab('Studio');
    if (type === 'pick') pick(studioId);
    else if (type === 'select') openSettings(item);
    else if (type === 'edit' && item.type === 'group' && item.items?.length) { setPickedId(null); enterGroup(item.id); }
    else if (type === 'edit') { if (selectedItemId !== studioId) openSettings(item); }
    else if (type === 'move' && target) {
      if (placeOnNotch(item, target)) pick(target.groupId ? null : studioId);
    } else if (type === 'moveZone' && ZONES.includes(zone) && zoneOf(item) !== zone) {
      if (!placeOnNotch(item, atEdge(item, zone, false))) return;
      pick(studioId);
      onFeedback?.({text: `Moved ${widgetName(item)} to the ${SECTION_NAMES[zone]}`, canUndo: true});
    } else if (type === 'remove') removeWidget(studioId);
    else if (type === 'duplicate') duplicateWidget(studioId);
  };
  const notch = useRealNotch({
    live: liveNotch, lookOnly: Boolean(trial), stills: Boolean(trial?.stills), items: shown, isGroup: showsGroup, groupPlace: showsGroup ? groupPlace(rootItems, groupPath) : [],
    defaults: shown === wholeLayout && usesDefaultSides(rootItems) ? shown.filter(item => item.notchZone).map(item => String(item.id)) : [], layoutId: `${profileId}/${groupPath.join('/')}`,
    highlightedId, onEvent: handleNotchEvent,
  });
  const warning = editing && isClassic && liveNotch && notch.fit.overflow.length
    ? wingOverflowMessage(notch.fit.overflow) + ' Move a widget to the middle, or remove one.' : null;

  const [menu, setMenu] = useState(null);
  const [previewSliderId, setPreviewSliderId] = useState(null);
  const openMenu = (event, itemId) => {
    event.preventDefault();
    event.stopPropagation();
    setMenu({x: event.clientX, y: event.clientY, itemId});
  };
  useEffect(() => {
    if (!menu) return undefined;
    const close = () => setMenu(null);
    document.addEventListener('click', close);
    return () => document.removeEventListener('click', close);
  }, [menu]);
  const onKeyDown = useEffectEvent(event => {
    // Escape puts down whatever is being dragged, and nothing more.
    if (!editing || activeId || event.defaultPrevented || document.querySelector('dialog[open]')) return;
    if (event.target.isContentEditable || event.target.closest?.('input,textarea,select,[contenteditable]')) return;
    // Inside its settings, keys only count while no control there has the focus.
    const bubble = event.target.closest?.('.bubble');
    const isFree = !bubble || bubble === event.target;
    const step = event.altKey && {ArrowLeft: -1, ArrowRight: 1}[event.key];
    if ((event.key === 'Delete' || event.key === 'Backspace') && highlighted && isFree) {
      event.preventDefault();
      removeWidget(highlightedId);
    } else if (step && highlighted && onNotch && isFree) {
      event.preventDefault();
      moveByKey(highlighted, step);
    } else if (event.key === 'Enter' && highlighted && !selectedItemId && event.target === document.body) {
      event.preventDefault();
      openSettings(highlighted);
    } else if (event.key === 'Escape') {
      if (highlighted) pick(null);
      else if (inGroup) leaveGroup();
      setPreviewSliderId(null);
      setMenu(null);
    }
  });
  useEffect(() => {
    document.addEventListener('keydown', onKeyDown);
    return () => document.removeEventListener('keydown', onKeyDown);
  }, []);

  const dragged = useRef(null);
  const [carrying, setCarrying] = useState(null);
  const handleDragStart = event => {
    const {active} = event;
    const data = active.data.current;
    setMenu(null);
    pick(null);
    setActiveId(active.id);
    setActiveData(data || null);
    setActiveType(data?.type === 'palette-item' || data?.type === 'native-control-strip' ? 'palette' : 'touchbar');
    if (!onNotch || data?.type !== 'palette-item') return;
    const source = paletteSource(data);
    const home = snapFor(source);
    dragged.current = {source, home};
    setCarrying({name: data.label, place: inGroup ? 'group' : SECTION_NAMES[home.zone]});
    notch.pickUp({
      token: String(event.activatorEvent.timeStamp), item: source, name: data.label, symbol: data.icon, home,
      groups: shown.filter(item => item.type === 'group').map(item => item.id),
    });
  };
  const endDrag = () => {
    dragged.current = null;
    setCarrying(null);
    clearDrag();
  };
  // Another app came forward mid-drag. The drag library has no way to be told, but it lets go on a resize.
  useEffect(() => {
    if (!activeId) return undefined;
    const letGo = () => window.dispatchEvent(new Event('resize'));
    window.addEventListener('blur', letGo);
    return () => window.removeEventListener('blur', letGo);
  }, [activeId]);
  const finishDrag = async event => {
    if (!onNotch) { dropOnBar(event); return; }
    const carried = dragged.current;
    if (!carried) { clearDrag(); return; }
    // Let go: the Mac flies the widget into its place, or lets it fade when that was not the notch.
    const target = await notch.putDown();
    endDrag();
    if (!target) {
      if (!liveNotch) onFeedback?.('Turn on the notch to drag widgets to it, or click a widget to add it.');
      return;
    }
    // Classic only says that it was dropped, so it goes to its own section there.
    addToNotch(carried.source, target.groupId || target.alone ? target : carried.home);
  };

  const dropOnBar = (event) => {
    const { active, over } = event;
    const positioned = isPrecise(barItems);
    const previewCanvas=document.getElementById('precise-touchbar-canvas');
    const projection=previewCanvas?{
      baseScale:Number(previewCanvas.dataset.baseScale)||1,
      childScale:Number(previewCanvas.dataset.childScale)||1,
      fitScale:Number(previewCanvas.dataset.fitScale)||1,
      reserved:Number(previewCanvas.dataset.reserved)||0,
    }:null;
    const contentScale=projection?projection.baseScale*projection.childScale:1;
    const layoutOptions={dockPreferredWidth:dockPreview.preferredWidth,visibleRightEdge:BAR_WIDTH,contentScale};
    const overWingZone = over ? getDropWingZone(over.id) : null;
    const draggedRoot = rootItems.find(item => item.id === active.id);
    const dragged = items.find(item => item.id === active.id) || (draggedRoot?.notchZone ? draggedRoot : null);
    const draggedWingZone = dragged?.notchZone === 'leftWing' || dragged?.notchZone === 'rightWing' ? dragged.notchZone : null;
    if (active.data.current?.type === 'native-control-strip') {
      if (over?.id === 'control-strip-slot') updateKeepControlStrip?.(true);
      clearDrag();return;
    }
    if (active.data.current?.type === 'palette-item') {
      if (over && overWingZone) {
        const elementType = active.data.current.elementType;
        const template = active.data.current.template;
        const newItem = addItem(elementType, {
          ...template,
          notchZone: overWingZone,
          position: undefined,
          studioPosition: undefined,
          studioGap: undefined,
        }, null);
        if (newItem) announceAdded(newItem);
        clearDrag();return;
      }
      if (over) {
        const elementType = active.data.current.elementType;
        const target = barItems.find(i=>i.id===over.id && i.type==='group');
        const translated=active.rect.current.translated;
        const screenX=previewCanvas&&translated?translated.left-previewCanvas.getBoundingClientRect().left:0;
        const x=projection?screenXToLogical(screenX,projection):screenX;
        const template=active.data.current.template;
        const createdElement=createElement(elementType,template);
        const width=Math.max(itemWidth(createdElement),Math.ceil(contentMinimumWidth(createdElement)/contentScale));
        const placement=snapPosition(layoutItems,null,x,width,undefined,layoutOptions);
        const overrides=positioned?{studioPosition:placement.x,...(spacingGap(barItems)!==null?{studioGap:spacingGap(barItems)}:{})}:{};
        if (positioned && physicalTouchBar && hasHiddenMainRowItems(items)) {
          const candidate = [...items, { ...createdElement, ...overrides }];
          if (!validateRestoredMainRow(candidate, layoutOptions).valid) {
            onFeedback?.(RESTORED_ROW_OVERLAP_MESSAGE);
            clearDrag();
            return;
          }
        }
        const newItem = addItem(elementType, {...template,...overrides}, positioned?undefined:target?.id);
        if (newItem) announceAdded(newItem);
      }
      clearDrag();return;
    }
    if (dragged && over && overWingZone) {
      if (draggedWingZone === overWingZone) {
        if (active.id !== over.id && over.id !== NOTCH_LEFT_WING_ID && over.id !== NOTCH_RIGHT_WING_ID) {
          const wingItems = rootItems.filter(item => item.notchZone === overWingZone);
          const oldIndex = wingItems.findIndex(item => item.id === active.id);
          const newIndex = wingItems.findIndex(item => item.id === over.id);
          if (oldIndex !== -1 && newIndex !== -1) {
            const reorderedWing = arrayMove(wingItems, oldIndex, newIndex);
            let cursor = 0;
            const nextRoot = rootItems.map(item =>
              item.notchZone === overWingZone ? reorderedWing[cursor++] : item
            );
            reorderRootItems(nextRoot);
          }
        }
      } else {
        const isRootItem = rootItems.some(item => item.id === dragged.id);
        if (!isRootItem) {
          clearDrag();return;
        }
        const moved = { ...dragged, notchZone: overWingZone };
        delete moved.position;
        delete moved.studioPosition;
        delete moved.studioGap;
        if (over.id !== NOTCH_LEFT_WING_ID && over.id !== NOTCH_RIGHT_WING_ID) {
          const withoutDragged = rootItems.filter(item => item.id !== dragged.id);
          const insertIndex = withoutDragged.findIndex(item => item.id === over.id);
          if (insertIndex !== -1) {
            const nextRoot = [...withoutDragged];
            nextRoot.splice(insertIndex, 0, moved);
            reorderRootItems(nextRoot);
            clearDrag();return;
          }
        }
        updateItem(dragged.id, {
          notchZone: overWingZone,
          position: undefined,
          studioPosition: undefined,
          studioGap: undefined,
        });
      }
      clearDrag();return;
    }
    if (dragged && draggedWingZone && over && !overWingZone) {
      const updates = { notchZone: undefined };
      if (positioned) {
        const translated = active.rect.current.translated;
        const screenX = previewCanvas && translated ? translated.left - previewCanvas.getBoundingClientRect().left : 0;
        const x = projection ? screenXToLogical(screenX, projection) : screenX;
        const width = Math.max(itemWidth(dragged), Math.ceil(contentMinimumWidth(dragged) / contentScale));
        const placement = snapPosition(layoutItems, null, x, width, undefined, layoutOptions);
        updates.studioPosition = placement.x;
        const gap = spacingGap(barItems);
        if (gap !== null) updates.studioGap = gap;
        if (physicalTouchBar && hasHiddenMainRowItems(items)) {
          const candidate = items.map(item => item.id === dragged.id ? { ...item, ...updates } : item);
          if (!validateRestoredMainRow(candidate, layoutOptions).valid) {
            onFeedback?.(RESTORED_ROW_OVERLAP_MESSAGE);
            clearDrag();
            return;
          }
        }
      }
      updateItem(dragged.id, updates);
      clearDrag();return;
    }
    if(positioned && dragged) {
      if (!over) { clearDrag(); return; }
      const frame=layoutFrames(layoutItems,layoutOptions).get(dragged.id);
      if (!frame) { clearDrag(); return; }
      const delta=projection?screenDeltaToLogical(event.delta.x,projection):event.delta.x;
      const placement=snapPosition(layoutItems,dragged.id,frame.x+delta,frame.width,undefined,layoutOptions);
      if (physicalTouchBar && hasHiddenMainRowItems(items)) {
        const candidate = items.map(item => item.id === dragged.id ? { ...item, studioPosition: placement.x } : item);
        if (!validateRestoredMainRow(candidate, layoutOptions).valid) {
          onFeedback?.(RESTORED_ROW_OVERLAP_MESSAGE);
          clearDrag();
          return;
        }
      }
      updateItem(dragged.id,{studioPosition:placement.x});
      clearDrag();return;
    }
    if (over && active.id !== over.id) {
      const target = barItems.find(i=>i.id===over.id && i.type==='group');
      if(target){moveItem(active.id,target.id);clearDrag();return;}
      const oldIndex = barItems.findIndex((item) => item.id === active.id);
      const newIndex = barItems.findIndex((item) => item.id === over.id);
      if (oldIndex !== -1 && newIndex !== -1) {
        const reorderedBar = arrayMove(barItems, oldIndex, newIndex);
        let cursor = 0;
        reorderItems(items.map(item => isVisibleBarItem(item) ? reorderedBar[cursor++] : item));
      }
    }
    clearDrag();
  };

  const activeItem = activeType === 'touchbar' ? findWidget(activeId) : null;
  const selected = editing && selectedItemId ? findWidget(selectedItemId) : null;
  const sideCount = rootItems.filter(item => item.notchZone).length;
  const hiddenSides = surface === 'floating' && sideCount > 0;

  // More than the screen can show: the notch scrolls, so offer to tidy up once per layout.
  const [dismissedFull, setDismissedFull] = useState(null);
  const isFull = editing && onNotch && !isClassic && !showsGroup && !selected && !activeId && !menu && notch.fit.excess > 0 && dismissedFull !== profileId;
  const tucked = isFull ? groupLastWidgets(wholeLayout.filter(item => !item.notchZone), Math.max(3, Math.ceil(notch.fit.excess / 62) + 1),
    inside => createElement('group', {items: inside, align: 'right'}), placeOptions) : null;
  const makeGroup = () => {
    saveLayout(keep(wholeLayout, [...tucked.row, ...wholeLayout.filter(item => item.notchZone)]));
    onFeedback?.({text: `Moved ${tucked.group.items.length} widgets into a group`, canUndo: true});
  };
  const pointer = onNotch ? {x: notch.anchorX} : undefined;

  return <DndContext sensors={sensors} collisionDetection={collisionDetection} autoScroll={false}
    onDragStart={handleDragStart} onDragEnd={finishDrag} onDragCancel={() => { notch.cancel(); endDrag(); }}>
    <Backdrop width={onNotch ? 460 : 620} height={84}/>
    <header className="studio-header" data-surface={surface} {...headerProps}>
      <div className="header-side"><span className="brand"><WidgetSymbol name="notchProfile" size={30}/>Brim</span></div>
      <NotchStrip tabs={tabs} tab={tab} onTab={onTab}/>
      <div className="header-side header-actions">{header}</div>
    </header>
    {children}
    {trial && !onNotch && <div className="trial-bar"><TrialProvider items={trial.items}>
      <TrialBar key={trial.id} physicalTouchBar={physicalTouchBar} surface={surface} dockPreview={dockPreview} showWings={showsSides}/>
    </TrialProvider></div>}
    {editing && <main className="studio-page" data-surface={surface}>
      <div className="studio-row">
        <LayoutsList {...layouts}/>
        <StudioTools bar={bar} onNotch={onNotch} showsPlacement={!onNotch || isClassic} onSort={onNotch && !inGroup ? sortWidgets : null}
          wings={{count: hiddenSides ? 0 : sideCount, ...layouts.wings, available: showsSides}}/>
      </div>
      {onNotch && <NotchGuide off={notchOff} rows={showsGroup || !notch.fit.sides ? {bar: zones.bar} : {
        leftWing: zones.leftWing, bar: zones.bar, rightWing: zones.rightWing,
      }} highlighted={selected ? null : highlighted} litId={highlightedId} isDefault={highlighted && isDefault(highlighted)} carrying={carrying}
        groupName={showsGroup ? groupNames.at(-1) : null} onLeaveGroup={leaveGroup} onFocus={id => { if (id !== selectedItemId) pick(id); }} onOpen={openSettings}/>}
      {warning && <p className="layout-warning studio-warning" role="alert">{warning}</p>}
      {onNotch && bar.placementError && <p className="layout-warning studio-warning" role="alert">{bar.placementError}</p>}
      {!onNotch && <TouchBar bar={bar} surface={surface} showWings={showsSides && layouts.wings.open} dockPreview={dockPreview}
        previewSliderId={previewSliderId} onCloseSlider={() => setPreviewSliderId(null)} onOpen={openSettings} onMenu={openMenu}/>}
      {hiddenSides && <p className="bar-caption">{sideCount === 1 ? '1 widget sits' : `${sideCount} widgets sit`} beside the camera, so {sideCount === 1 ? 'it only shows' : 'they only show'} on the notch.</p>}
    </main>}
    {editing && <WidgetDrawer fills={onNotch} deviceMode={deviceMode} showNotchFeatures={showNotchFeatures} onAdd={addWidget}/>}
    {selected && !activeId && <Bubble key={selected.id} anchor={`[data-tile-id="${CSS.escape(selected.id)}"]`} at={pointer} label={`${widgetName(selected)} settings`}
      width={selected.actions?.[0]?.action === 'launchSession' || ['appButton', 'appBlock'].includes(selected.type) ? 380 : 330} onClose={deselectItem}>
      <PropertiesPanel dockPreferredWidth={dockPreview.preferredWidth} warning={warning} onNotch={onNotch} look={look}
        onRemove={removeWidget} onDuplicate={duplicateWidget}
        onPreviewSlider={onNotch ? null : id => { deselectItem(); setPreviewSliderId(id); }}/>
    </Bubble>}
    {isFull && <FullBarBubble count={ZONES.reduce((sum, zone) => sum + zones[zone].length, 0)} canGroup={Boolean(tucked)}
      onGroup={makeGroup} onClose={() => setDismissedFull(profileId)}/>}
    {menu && <WidgetMenu at={menu} onClose={() => setMenu(null)} onEdit={selectItem} onDuplicate={duplicateWidget} onRemove={removeWidget}/>}
    <DragOverlay dropAnimation={null}>
      {activeItem && <div className="touchbar-item-overlay"><span className="touchbar-item-title">{widgetName(activeItem)}</span></div>}
      {activeType === 'palette' && !notch.isCarrying && (activeId === 'palette-native-control-strip'
        ? <div className="touchbar-item-overlay"><span className="touchbar-item-title"><ControlIcon type="brightness" className="touchbar-icon"/> macOS Control Strip</span></div>
        : <div className="widget dragged-widget" data-pack={activeData?.pack}><span className="widget-icon"><WidgetSymbol name={activeData?.icon} size={34}/></span></div>)}
    </DragOverlay>
  </DndContext>;
}

/** The bar with a starter setup on it, for looking at only. */
function TrialBar({physicalTouchBar, surface, dockPreview, showWings}) {
  const bar = useBarLayout({physicalTouchBar, dockPreview});
  return <TouchBar bar={bar} surface={surface} showWings={showWings} dockPreview={dockPreview} locked/>;
}
