import {useCallback, useEffect, useRef, useState} from 'react';
import {SortableContext, horizontalListSortingStrategy} from '@dnd-kit/sortable';
import {useDndContext, useDroppable} from '@dnd-kit/core';
import keyboard from '../../assets/keyboard.jpg';
import {useApp} from '../../context/AppContext';
import {useRuntimePermissions} from '../../context/useRuntimePermissions';
import {BAR_WIDTH, contentFitWidth} from '../../utils/positionLayout';
import {previewProjection, projectFrame} from '../../utils/previewProjection.js';
import ControlIcon from '../ControlIcon/ControlIcon';
import ControlStripPreview from './ControlStripPreview';
import TouchBarItem from './TouchBarItem';
import './TouchBar.css';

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
              <span key={item.id} data-tile-id={item.id}><TouchBarItem
                item={item}
                inNotchWing
                isSelected={selectedItemId === item.id}
                onSelect={() => onSelectItem(item)}
                onContextMenu={e => onContextMenu(e, item.id)}
              /></span>
            ))}
          </div>
        ) : (
          <span className="notch-wing-empty">{emptyHint}</span>
        )}
      </SortableContext>
    </div>
  );
}

/** The layout as it looks on a Touch Bar, on a real keyboard, or on the floating bar above the Dock. */
export default function TouchBar({bar, surface, showWings, dockPreview, previewSliderId = null, onCloseSlider, onOpen, onMenu, locked = false}) {
  const {rootItems, selectedItemId, clearNotchWings, groupPath, groupNames, leaveGroup} = useApp();
  const {keepControlStrip, updateKeepControlStrip, layoutCapacity, previewScalePercent = 100} = useRuntimePermissions();
  const {active: draggedThing} = useDndContext();
  const draggingControlStrip = draggedThing?.data.current?.type === 'native-control-strip';
  const draggingWidget = Boolean(draggedThing) && !draggingControlStrip;
  const {barItems, renderItems, contentScale, frames, precise} = bar;
  const leftWingItems = rootItems.filter(item => item.notchZone === 'leftWing');
  const rightWingItems = rootItems.filter(item => item.notchZone === 'rightWing');
  const hasCustomWings = leftWingItems.length + rightWingItems.length > 0;
  const [containerWidth, setContainerWidth] = useState(BAR_WIDTH);
  const [previewValue, setPreviewValue] = useState(50);
  const [controlStripExpanded, setControlStripExpanded] = useState(false);
  const expanded = barItems.find(item => item.id === previewSliderId && ['volume', 'brightness'].includes(item.type));
  const setPreviewId = () => onCloseSlider?.();
  const showControlStrip = keepControlStrip && !expanded;
  if (!keepControlStrip && controlStripExpanded) setControlStripExpanded(false);
  const containerRef = useRef(null);
  const {setNodeRef, isOver} = useDroppable({id: 'touchbar-drop-zone', disabled: locked});
  const attachViewport = useCallback(node => { setNodeRef(node); }, [setNodeRef]);
  useEffect(() => {
    const node = containerRef.current;
    const measure = () => setContainerWidth(node.clientWidth || BAR_WIDTH);
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(node);
    return () => observer.disconnect();
  }, []);
  const reservedWidth = groupPath.length ? 62 : 0;
  const physicalWidth = contentScale ? layoutCapacity.physicalWidth : BAR_WIDTH;
  const projection = previewProjection(physicalWidth, {reserved:reservedWidth, availableWidth:containerWidth, extraWidth:(showControlStrip?176:0)+2, calibration:previewScalePercent/100});
  const projectedFrames = new Map([...frames].map(([id, frame]) => [id, projectFrame(frame, projection)]));
  const previewWidth = physicalWidth + (showControlStrip ? 176 : 0);
  const previewContentHeight = NATIVE_PREVIEW_HEIGHT;
  const previewOuterWidth = previewWidth + 2;
  const previewOuterHeight = previewContentHeight + 2;
  const previewScaleStyle = {width: previewWidth, transform: `scale(${projection.fitScale})`, transformOrigin: 'top left',
    marginRight: (projection.fitScale - 1) * previewOuterWidth, marginBottom: (projection.fitScale - 1) * previewOuterHeight};
  const previewItem = item => ({
    ...item,
    width: projectedFrames.get(item.id)?.width ?? contentFitWidth(item),
    ...(item.type === 'dock' ? {dockApps: dockPreview.apps, dockIconSize: dockPreview.iconSize, dockItemSpacing: dockPreview.itemSpacing} : {}),
  });
  const projectedItems = renderItems.map(item => {
    const frame = projectedFrames.get(item.id);
    return <div className="positioned-control" key={item.id} data-tile-id={item.id} style={{left: frame.x, width: frame.width}}>
      <TouchBarItem item={previewItem(item)} dragScale={projection.fitScale} isSelected={selectedItemId === item.id}
        onSelect={() => onOpen(item)} onContextMenu={event => onMenu(event, item.id)}/>
    </div>;
  });
  const {setNodeRef: setControlStripSlotRef, isOver: isOverControlStripSlot} = useDroppable({
    id: 'control-strip-slot',
    disabled: keepControlStrip || locked,
  });
  const controlStripDropTarget = !keepControlStrip && (
    <div className={`control-strip-drop-target ${draggingControlStrip ? 'is-active' : ''} ${isOverControlStripSlot ? 'is-over' : ''}`} ref={setControlStripSlotRef} aria-label="Drop to add macOS Control Strip at the right edge">
      <span>{isOverControlStripSlot ? 'Release to add Control Strip' : 'Drop Control Strip here'}</span>
    </div>
  );
  const problem = bar.placementError || (bar.overlaps && 'Some widgets overlap. Spread them evenly from the Arrange menu, or remove one.');
  const wingProps = {dragging: draggingWidget, selectedItemId, onSelectItem: onOpen, onContextMenu: onMenu};

  return <div className="touchbar-stage" inert={locked}>
    {showWings && <div className="notch-preview-container" aria-label="Notch widgets">
      <div className="notch-preview-shell">
        <NotchWingZone id="notch-left-wing" side="left" label="Left of the camera" items={leftWingItems} {...wingProps}
          emptyHint={hasCustomWings ? 'Drop here' : 'Profile and Pin, until you add your own'}/>
        <div className="notch-camera-cutout" aria-label="Camera"><span className="notch-camera-lens" aria-hidden="true"/></div>
        <NotchWingZone id="notch-right-wing" side="right" label="Right of the camera" items={rightWingItems} {...wingProps}
          emptyHint={hasCustomWings ? 'Drop here' : 'File Shelf and AirDrop, until you add your own'}/>
      </div>
      {hasCustomWings && !locked && <button type="button" className="quiet" onClick={clearNotchWings}>Use the Default Sides</button>}
    </div>}
    {groupPath.length > 0 && <div className="group-crumb"><button type="button" className="quiet" onClick={leaveGroup}>‹ Back</button><strong>{groupNames.join(' / ')}</strong></div>}
    <div className={surface === 'touchbar' ? 'keyboard-stage' : 'floating-stage'}>
      {surface === 'touchbar' && <img src={keyboard} alt="" draggable="false"/>}
      <div className="bar-window" ref={containerRef}>
        {expanded && <div className="preview-scale-stage" style={{...previewScaleStyle,width:previewOuterWidth}}><div className="touchbar-frame preview-projected" style={{width:previewWidth}}><div className="touchbar-screen preview-projected expanded-slider-bar" style={{width:previewWidth,height:NATIVE_PREVIEW_HEIGHT}}><button type="button" onClick={()=>setPreviewId(null)} aria-label="Close the full slider">‹ Back</button><div className="expanded-slider-center"><ControlIcon type={expanded.type === 'volume' ? 'mute' : 'brightnessDown'}/><input aria-label={`${expanded.type} slider preview`} type="range" min="0" max="100" value={previewValue} onChange={event=>setPreviewValue(+event.target.value)}/><ControlIcon type={expanded.type === 'volume' ? 'volumeUp' : 'brightnessUp'}/></div></div></div></div>}
        {!expanded && <>
      {showControlStrip && controlStripExpanded ? (
        <div className="control-strip-expanded-stage">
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
        </>
      ) : <div className={`touchbar-frame preview-projected ${showControlStrip?'with-control-strip':''} ${isOver ? 'drag-over' : ''}`} style={previewScaleStyle}>
        <div className={`touchbar-screen preview-projected ${showControlStrip?'with-control-strip':''}`} style={{width:previewWidth,height:previewContentHeight}}>
          <div className="touchbar-custom-region" ref={attachViewport} id="precise-touchbar-canvas" data-base-scale={projection.baseScale} data-child-scale={projection.childScale} data-fit-scale={projection.fitScale} data-reserved={reservedWidth} style={{width:physicalWidth,flex:`0 0 ${physicalWidth}px`,height:NATIVE_PREVIEW_HEIGHT,position:'relative',overflow:'hidden'}}>
          {reservedWidth>0&&<div className="preview-native-navigation" style={{width:reservedWidth*projection.baseScale}} aria-label="Back to parent group"><span style={{width:54*projection.baseScale}}>‹ Back</span></div>}
          <SortableContext items={barItems.map((i) => i.id)} strategy={horizontalListSortingStrategy}>{projectedItems}</SortableContext>
          {barItems.length===0&&<div className="touchbar-empty" style={{width:physicalWidth}}>Click a widget below, or drag it here</div>}
          </div>
          {showControlStrip&&<div className="control-strip-widget-slot" ref={setControlStripSlotRef}><button type="button" className="control-strip-remove" onClick={()=>updateKeepControlStrip?.(false)} aria-label="Remove macOS Control Strip" title="Remove Control Strip">×</button><ControlStripPreview expanded={false} onExpand={()=>setControlStripExpanded(true)}/></div>}
          {controlStripDropTarget}
        </div>
      </div>
}
        </>}
      </div>
    </div>
    {(expanded || controlStripExpanded) && <p className="bar-caption">Only a preview. These controls work on your Mac’s own bar.</p>}
    {problem && !locked && <p className="layout-warning studio-warning" role="alert">{problem}</p>}
  </div>;
}
