import {widgetName} from '../../utils/widgetSetup.js';
import {SECTION_NAMES} from '../../utils/notchSnap.js';

/**
 * One line about the notch above the window, and the way to its widgets without a mouse:
 * focusing a widget in this list lights it up on the real notch.
 * The line stays out of the way while a widget's settings are open.
 */
export default function NotchGuide({off, rows, highlighted, litId, isDefault, carrying, groupName, onLeaveGroup, onFocus, onOpen}) {
  const widgets = Object.entries(rows).flatMap(([zone, row]) => row.map(item => ({item, zone})));
  const back = groupName && <button type="button" className="quiet" onClick={onLeaveGroup}>‹ Back</button>;
  return <div className="notch-guide">
    <div className="notch-hint" role="status">
      {off ? off
        : carrying ? <p>Let go on your notch. <b>{carrying.name}</b> snaps to the {carrying.place}.</p>
          : highlighted ? <>{back}<b>{widgetName(highlighted)}</b>{isDefault ? <span>comes with every notch. Drag it to move it, or off the notch to remove it.</span>
            : <span><kbd>↩</kbd> settings <kbd>⌥</kbd><kbd>←</kbd><kbd>→</kbd> move <kbd>⌫</kbd> remove</span>}</>
            : groupName ? <>{back}<p>Your notch is showing <b>{groupName}</b>. Widgets you drag up go in this group.</p></>
              : 'Drag widgets up to your notch. Click one there to change it.'}
    </div>
    <ul className="visually-hidden" aria-label="Widgets on your notch">
      {widgets.map(({item, zone}) => <li key={item.id}><button type="button" data-tile-id={item.id} aria-pressed={litId === item.id}
        aria-label={groupName ? widgetName(item) : `${widgetName(item)}, ${SECTION_NAMES[zone]}`}
        onFocus={() => onFocus(item.id)} onClick={() => onOpen(item)}>{widgetName(item)}</button></li>)}
    </ul>
  </div>;
}
