import {useEffect, useRef, useState} from 'react';
import {useApp} from '../../context/AppContext';
import {useRuntimePermissions} from '../../context/useRuntimePermissions';
import StripButton from '../TouchBar/StripButton';
import StudioIcon from '../StudioIcon';

/** Undo, redo and the Arrange menu. */
export default function StudioTools({bar, onNotch, showsPlacement, wings, onSort}) {
  const {undo, redo, canUndo, canRedo, clearNotchWings} = useApp();
  const {previewScalePercent = 100, updatePreviewScalePercent} = useRuntimePermissions();
  const [open, setOpen] = useState(false);
  const menuRef = useRef(null);
  const triggerRef = useRef(null);
  useEffect(() => {
    if (!open) return undefined;
    const close = event => {
      if (event.type === 'pointerdown') {
        if (!menuRef.current?.contains(event.target)) setOpen(false);
      } else if (event.key === 'Escape') {
        event.preventDefault();
        setOpen(false);
        triggerRef.current?.focus();
      }
    };
    document.addEventListener('pointerdown', close);
    document.addEventListener('keydown', close);
    return () => { document.removeEventListener('pointerdown', close); document.removeEventListener('keydown', close); };
  }, [open]);
  const {barItems, precise, gap} = bar;
  return <div className="studio-tools" role="group" aria-label="Layout tools">
    <button type="button" className="quiet icon-button" disabled={!canUndo} onClick={undo} title="Undo ⌘Z" aria-label="Undo"><StudioIcon name="undo"/></button>
    <button type="button" className="quiet icon-button" disabled={!canRedo} onClick={redo} title="Redo ⇧⌘Z" aria-label="Redo"><StudioIcon name="redo"/></button>
    <div className="arrange" ref={menuRef}>
      <button type="button" ref={triggerRef} className="quiet icon-button" aria-haspopup="dialog" aria-expanded={open} title="Arrange" aria-label="Arrange"
        onClick={() => setOpen(value => !value)}><StudioIcon name="arrange"/></button>
      {open && <div className="popover glass" role="dialog" aria-label="Arrange">
        {onSort && <button type="button" className="quiet" onClick={() => { onSort(); setOpen(false); }}>Sort Widgets by Type</button>}
        {showsPlacement && <button type="button" className="quiet" disabled={!barItems.length} onClick={() => { bar.autoPlace(); setOpen(false); }}>Spread Widgets Evenly</button>}
        {wings.count > 0 && <button type="button" className="quiet" onClick={() => { clearNotchWings(); setOpen(false); }}>Use the Default Sides</button>}
        {!onNotch && wings.available && <label className="switch-row">Show notch widgets
          <input type="checkbox" role="switch" checked={wings.open} onChange={event => wings.setOpen(event.target.checked)}/>
        </label>}
        {showsPlacement && <>
          <label className="switch-row">Place widgets anywhere
            <input type="checkbox" role="switch" checked={precise} onChange={bar.togglePlacement}/>
          </label>
          <label className="switch-row">Same gap between widgets
            <input type="checkbox" role="switch" checked={gap !== null} disabled={!barItems.length}
              onChange={event => event.target.checked ? bar.applySpacing(12) : bar.disableSpacing()}/>
          </label>
          {gap !== null && <div className="switch-row"><label htmlFor="arrange-gap">Gap</label>
            <span className="gap-row">
              <input id="arrange-gap" aria-label="Gap between widgets" type="number" min="0" max="64" step="1" value={gap} onChange={event => bar.applySpacing(event.target.value)}/>
              <button type="button" onClick={() => bar.applySpacing(gap, true)}>Even Out</button>
            </span>
          </div>}
        </>}
        {!onNotch && <>
          <label className="switch-row">Preview size
            <input aria-label="Preview size" type="range" min="50" max="100" step="5" value={Math.min(100, previewScalePercent)}
              onChange={event => updatePreviewScalePercent?.(+event.target.value)}/>
          </label>
          <StripButton/>
        </>}
        {onNotch && !showsPlacement && <p className="menu-note">Sound goes on the left, files on the right and everything else in the middle. Drag a widget on your notch to put it somewhere else.</p>}
        {bar.spacingError && <p className="layout-warning" role="alert">{bar.spacingError}</p>}
      </div>}
    </div>
  </div>;
}
