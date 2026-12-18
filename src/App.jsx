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

export function AppContent({dockPreviewOverride = null} = {}) {
  const { native, updateKeepControlStrip, systemMonitorPreviews, activeStudioGroupPath, activeRuntimeProfile, activeRuntimeResolvePage, activeRuntimeEnabled } = useRuntimePermissions();
  const {
    addItem, selectItem, items, reorderItems, moveItem, updateItem, selectedItemId,
    profiles, profileId, resolvePageId, groupPath
  } = useApp();
  const matchedMonitorPreviews = matchSystemMonitorRuntimePreviews({rows:systemMonitorPreviews,profiles,profileId,resolvePageId,groupPath,activeProfile:activeRuntimeProfile,activeResolvePage:activeRuntimeResolvePage,activeGroupPath:activeStudioGroupPath,runtimeEnabled:activeRuntimeEnabled});
  const layoutItems = items.map(item => item.type === 'systemMonitor' && item.autoFitContent && matchedMonitorPreviews.has(item.id)
    ? {...item,runtimePreview:matchedMonitorPreviews.get(item.id)} : item);
  const dockForPreview = items.find(item => item.type === 'dock');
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
    const pointerCollisions = args.pointerCoordinates ? pointerWithin(args) : rectIntersection(args);
    if (isControlStripWidget) return pointerCollisions.filter(collision => collision.id === 'control-strip-slot');
    const pointer = args.pointerCoordinates;
    const viewport = args.droppableRects.get('touchbar-drop-zone');
    if (!isPointerWithinViewport(pointer, viewport)) return [];
    return pointerCollisions.filter(collision => collision.id !== 'control-strip-slot');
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
    const positioned = isPrecise(items);
    const previewCanvas=document.getElementById('precise-touchbar-canvas');
    const projection=previewCanvas?{
      baseScale:Number(previewCanvas.dataset.baseScale)||1,
      childScale:Number(previewCanvas.dataset.childScale)||1,
      fitScale:Number(previewCanvas.dataset.fitScale)||1,
      reserved:Number(previewCanvas.dataset.reserved)||0,
    }:null;
    const contentScale=projection?projection.baseScale*projection.childScale:1;
    const layoutOptions={dockPreferredWidth:dockPreview.preferredWidth,visibleRightEdge:BAR_WIDTH,contentScale};
    const dragged = items.find(item=>item.id===active.id);
    if (active.data.current?.type === 'native-control-strip') {
      if (over?.id === 'control-strip-slot') updateKeepControlStrip?.(true);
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
    if (active.data.current?.type === 'palette-item') {
      if (over) {
        const elementType = active.data.current.elementType;
        const target = items.find(i=>i.id===over.id && i.type==='group');
        const translated=active.rect.current.translated;
        const screenX=previewCanvas&&translated?translated.left-previewCanvas.getBoundingClientRect().left:0;
        const x=projection?screenXToLogical(screenX,projection):screenX;
        const template=active.data.current.template;
        const createdElement=createElement(elementType,template);
        const width=Math.max(itemWidth(createdElement),Math.ceil(contentMinimumWidth(createdElement)/contentScale));
        const placement=snapPosition(layoutItems,null,x,width,undefined,layoutOptions);
        const overrides=positioned?{studioPosition:placement.x,...(spacingGap(items)!==null?{studioGap:spacingGap(items)}:{})}:{};
        const newItem = addItem(elementType, {...template,...overrides}, positioned?undefined:target?.id);
        if (newItem) {
          selectItem(newItem.id);
        }
      }
    } else if (over && active.id !== over.id) {
      const target = items.find(i=>i.id===over.id && i.type==='group');
      if(target){moveItem(active.id,target.id);clearDrag();return;}
      const oldIndex = items.findIndex((item) => item.id === active.id);
      const newIndex = items.findIndex((item) => item.id === over.id);
      if (oldIndex !== -1 && newIndex !== -1) {
        reorderItems(arrayMove(items, oldIndex, newIndex));
      }
    }
    clearDrag();
  };

  const activeItem = activeType === 'touchbar' ? items.find((item) => item.id === activeId) : null;
  const activeItemDef = activeItem ? getElementDefinition(activeItem.type) : null;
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
          {selectedItemId && items.some(item => item.id === selectedItemId) &&
            <aside className="sidebar-right"><PropertiesPanel key={selectedItemId}/></aside>}
        </main>
        <div className="touchbar-wrapper">
          <TouchBar key={JSON.stringify([profileId,...groupPath])} dockPreview={dockPreview} />
        </div>
      </div>
      <DragOverlay>
        {activeType === 'touchbar' && activeItem && activeItemDef && (
          <div className="touchbar-item-overlay">
            <span className="touchbar-item-title">
              {activeItem.title || activeItemDef.defaultTitle}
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
