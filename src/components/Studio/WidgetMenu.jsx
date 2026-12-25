/** Right-click menu for one widget. */
export default function WidgetMenu({at, onClose, onEdit, onDuplicate, onRemove}) {
  const choose = action => () => { onClose(); action(at.itemId); };
  return <div className="context-menu" role="menu" aria-label="Widget actions"
    style={{left: Math.max(8, Math.min(at.x, window.innerWidth - 170)), top: Math.max(8, Math.min(at.y, window.innerHeight - 145))}}
    onClick={event => event.stopPropagation()}
    onKeyDown={event => {
      if (event.key === 'Escape') { event.stopPropagation(); onClose(); }
      if (!['ArrowUp', 'ArrowDown'].includes(event.key)) return;
      event.preventDefault();
      const buttons = [...event.currentTarget.querySelectorAll('button')];
      buttons[(buttons.indexOf(event.target) + (event.key === 'ArrowUp' ? -1 : 1) + buttons.length) % buttons.length].focus();
    }}>
    <button autoFocus type="button" role="menuitem" onClick={choose(onEdit)}>Settings</button>
    <button type="button" role="menuitem" onClick={choose(onDuplicate)}>Duplicate</button>
    <button type="button" role="menuitem" className="danger" onClick={choose(onRemove)}>Remove</button>
  </div>;
}
