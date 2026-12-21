import { useState } from 'react';
import {
  DndContext,
  DragOverlay,
  pointerWithin,
  rectIntersection,
  useSensor,
  useSensors,
  PointerSensor,
  KeyboardSensor,
} from '@dnd-kit/core';
import {
  arrayMove,
  sortableKeyboardCoordinates,
} from '@dnd-kit/sortable';
import { AppProvider, useApp } from './context/AppContext';
import TouchBar from './components/TouchBar/TouchBar';
import Palette from './components/Palette/Palette';
import ControlIcon from './components/ControlIcon/ControlIcon';
import PropertiesPanel from './components/Properties/PropertiesPanel';
import { getElementDefinition, createElement } from './data/elementDefinitions';
import './App.css';
import {BAR_WIDTH, isPrecise, layoutFrames, snapPosition, spacingGap, contentMinimumWidth, itemWidth} from './utils/positionLayout';
import { isPointerWithinViewport } from './utils/dragViewport';
import { useRuntimePermissions } from './context/useRuntimePermissions';
import { useDockPreview } from './hooks/useDockPreview';
import {screenDeltaToLogical, screenXToLogical} from './utils/previewProjection.js';
import {matchSystemMonitorRuntimePreviews} from './utils/systemMonitorRuntimePreview.js';

const NOTCH_LEFT_WING_ID = 'notch-left-wing';
const NOTCH_RIGHT_WING_ID = 'notch-right-wing';
const NOTCH_WING_LABELS = {
  notchProfile: 'Profile',
  notchPin: 'Pin',
  notchFileShelf: 'Drop files',
  notchAirDrop: 'AirDrop',
  notchScratchpad: 'Note',
  notchMirror: 'Mirror',
  notchClipboard: 'Clips',
  notchMiniMedia: 'Mini media',
};
const wingZoneForDropId = (id) =>
  id === NOTCH_LEFT_WING_ID ? 'leftWing' : id === NOTCH_RIGHT_WING_ID ? 'rightWing' : null;

export function AppContent({dockPreviewOverride = null} = {}) {
  const { native, updateKeepControlStrip, systemMonitorPreviews, activeStudioGroupPath, activeRuntimeProfile, activeRuntimeResolvePage, activeRuntimeEnabled } = useRuntimePermissions();
  const {
    addItem, selectItem, items, rootItems, reorderItems, reorderRootItems, moveItem, updateItem, selectedItemId,
    profiles, profileId, resolvePageId, groupPath
  } = useApp();
  const barItems = items.filter(item => !item.notchZone);
  const getDropWingZone = (overId) => {
    const direct = wingZoneForDropId(overId);
    if (direct) return direct;
    const overItem = rootItems.find(item => item.id === overId);
    return overItem?.notchZone === 'leftWing' || overItem?.notchZone === 'rightWing'
      ? overItem.notchZone
      : null;
  };
  const matchedMonitorPreviews = matchSystemMonitorRuntimePreviews({rows:systemMonitorPreviews,profiles,profileId,resolvePageId,groupPath,activeProfile:activeRuntimeProfile,activeResolvePage:activeRuntimeResolvePage,activeGroupPath:activeStudioGroupPath,runtimeEnabled:activeRuntimeEnabled});
  const layoutItems = barItems.map(item => item.type === 'systemMonitor' && item.autoFitContent && matchedMonitorPreviews.has(item.id)
    ? {...item,runtimePreview:matchedMonitorPreviews.get(item.id)} : item);
  const dockForPreview = barItems.find(item => item.type === 'dock');
  const liveDockPreview = useDockPreview(dockForPreview ? (dockForPreview.filter ?? '') : undefined, native && Boolean(dockForPreview) && !dockPreviewOverride);
  const dockPreview = dockPreviewOverride || liveDockPreview;
  const [activeId, setActiveId] = useState(null);
  const [activeType, setActiveType] = useState(null);
  const [activeData, setActiveData] = useState(null);
  const clearDrag = () => {
    setActiveId(null);
    setActiveType(null);
    setActiveData(null);
  };
  const sensors = useSensors(
    useSensor(PointerSensor, {
      activationConstraint: {
        distance: 5,
      },
    }),
    useSensor(KeyboardSensor, {
      coordinateGetter: sortableKeyboardCoordinates,
    })
  );

  const collisionDetection = (args) => {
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
        return !item?.notchZone;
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

  const handleDragStart = (event) => {
    const { active } = event;
    setActiveId(active.id);
    setActiveData(active.data.current || null);
    if (active.data.current?.type === 'palette-item' || active.data.current?.type === 'native-control-strip') {
      setActiveType('palette');
    } else {
      setActiveType('touchbar');
    }
  };

  const handleDragEnd = (event) => {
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
        if (newItem) {
          selectItem(newItem.id);
        }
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
        const newItem = addItem(elementType, {...template,...overrides}, positioned?undefined:target?.id);
        if (newItem) {
          selectItem(newItem.id);
        }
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
        reorderItems(items.map(item => item.notchZone ? item : reorderedBar[cursor++]));
      }
    }
    clearDrag();
  };

  const activeItem = activeType === 'touchbar'
    ? (rootItems.find((item) => item.id === activeId) || items.find((item) => item.id === activeId))
    : null;
  const activeItemDef = activeItem ? getElementDefinition(activeItem.type) : null;
  const activeItemOverlayTitle = activeItem
    ? (activeItem.title || activeItemDef?.defaultTitle || NOTCH_WING_LABELS[activeItem.type] || activeItem.type)
    : '';
  const paletteIconKey = activeData?.iconKey || (activeId ? activeId.split(':').at(-1) : null);
  const paletteItemDef = activeType === 'palette' && paletteIconKey ?
    getElementDefinition(paletteIconKey) : null;
  const paletteLabel = activeData?.label || (activeId?.startsWith('palette:custom:') ? activeId.slice(15, -12) : paletteItemDef?.label);

  return (
    <DndContext
      sensors={sensors}
      collisionDetection={collisionDetection}
      onDragStart={handleDragStart}
      onDragEnd={handleDragEnd}
      onDragCancel={clearDrag}
    >
      <div className="app">


        <main className="app-main">
          <div className="control-library"><Palette /></div>
          {selectedItemId && (items.some(item => item.id === selectedItemId) || rootItems.some(item => item.id === selectedItemId && item.notchZone)) &&
            <aside className="sidebar-right"><PropertiesPanel key={selectedItemId}/></aside>}
        </main>
        <div className="touchbar-wrapper">
          <TouchBar key={JSON.stringify([profileId,...groupPath])} dockPreview={dockPreview} />
        </div>
      </div>
      <DragOverlay>
        {activeType === 'touchbar' && activeItem && (
          <div className="touchbar-item-overlay">
            <span className="touchbar-item-title">
              {activeItemOverlayTitle}
            </span>
          </div>
        )}
        {activeType === 'palette' && activeId !== 'palette-native-control-strip' && (paletteLabel || paletteItemDef) && (
          <div className="touchbar-item-overlay">
            <span className="touchbar-item-title">
              <ControlIcon type={paletteIconKey}/> {paletteLabel}
            </span>
          </div>
        )}
        {activeType === 'palette' && activeId === 'palette-native-control-strip' && (
          <div className="touchbar-item-overlay">
            <span className="touchbar-item-title native-control-strip-overlay-title">
              <ControlIcon type="brightness" className="touchbar-icon" /> macOS Control Strip
            </span>
          </div>
        )}
      </DragOverlay>

    </DndContext>
  );
}

export default function App() {
  return (
    <AppProvider>
      <AppContent />
    </AppProvider>
  );
}
