import {useEffect, useLayoutEffect, useRef, useState} from 'react';
import {useDraggable} from '@dnd-kit/core';
import {usePackPreferences} from '../../hooks/usePackPreferences';
import {useRuntimePermissions} from '../../context/useRuntimePermissions';
import {hiddenControlPacks, visibleControlPacks} from '../../data/controlPacks';
import {isControlSupportedForDevice, isPrimaryLibraryControl} from '../../data/controlCatalog';
import {getControlStatus} from '../../data/controlAvailability';
import {library, button, shortcut} from '../../utils/customWidgets';
import {sessionButton} from '../../utils/launchSession';
import WidgetSymbol from '../WidgetSymbol';
import LibrarySearch from '../Palette/LibrarySearch';

const HEIGHT_KEY = 'studio-drawer-height';
const SHORT = 198;
const TALL = 240;
const OPENED = 390;
const PACK_NAMES = {notch: 'Notch', 'sound-media': 'Sound', 'display-keyboard': 'Display', 'time-status': 'Time & Status', navigation: 'Navigation'};
const PACK_ORDER = ['notch', 'sound-media', 'display-keyboard', 'time-status', 'navigation'];
const MARGINS = 32;

/** How tall the drawer can be while the layouts and the bar stay usable above it. */
function roomForDrawer() {
  const page = document.querySelector('.studio-page');
  if (!page) return Math.round(window.innerHeight * 0.5);
  const kept = 84 + (page.querySelector('.touchbar-stage')?.offsetHeight || 0);
  return Math.round(window.innerHeight - page.getBoundingClientRect().top - kept - MARGINS);
}

function savedHeight() {
  try { return Number(localStorage.getItem(HEIGHT_KEY)) || SHORT; } catch { return SHORT; }
}

/**
 * Every widget you can add: one row, or a full page when you pull it taller. `fills` gives
 * it the rest of the window, for the notch, which has no bar in here to make room for.
 */
export default function WidgetDrawer({fills = false, deviceMode, showNotchFeatures, onAdd}) {
  const {accessibilityAccess} = useRuntimePermissions();
  const [preferences, setPreferences] = usePackPreferences();
  const [custom] = useState(library);
  const [query, setQuery] = useState('');
  const [category, setCategory] = useState('all');
  const [wanted, setHeight] = useState(savedHeight);
  const [room, setRoom] = useState(SHORT);
  useLayoutEffect(() => {
    const measure = () => setRoom(roomForDrawer());
    measure();
    const observer = new ResizeObserver(measure);
    const page = document.querySelector('.studio-page');
    if (page) [page, ...page.querySelectorAll('.touchbar-stage')].forEach(node => observer.observe(node));
    window.addEventListener('resize', measure);
    return () => { observer.disconnect(); window.removeEventListener('resize', measure); };
  }, []);
  const limit = value => Math.max(SHORT, Math.min(room, value));
  const height = limit(wanted);
  const [edges, setEdges] = useState({start: true, end: false});
  const scroller = useRef(null);
  const tall = fills || height >= TALL;
  const search = query.trim().toLowerCase();

  const device = {deviceMode, showNotchFeatures};
  const primary = control => isPrimaryLibraryControl(control, {deviceMode, developerMode: custom.enabled});
  const inPacks = packs => packs.filter(pack => showNotchFeatures || pack.id !== 'notch')
    .sort((a, b) => PACK_ORDER.indexOf(a.id) - PACK_ORDER.indexOf(b.id))
    .flatMap(pack => pack.controls.filter(control => isControlSupportedForDevice(control, device))
      .map(control => ({...control, pack: pack.id, packLabel: pack.label, id: control.key, icon: control.key})));
  const sessions = ['Study', 'Work'].map(name => ({
    id: 'session-' + name, key: name.toLowerCase(), icon: name.toLowerCase(), label: name + ' Mode', pack: 'sessions', packLabel: 'Sessions focus launch desktop', tier: 1,
    benefit: 'Open your apps and websites together, and run an Apple Shortcut if you like.', status: 'Built in', template: sessionButton(name),
  }));
  const mine = custom.enabled ? custom.widgets.map(widget => ({
    id: 'custom-' + widget.name, key: 'inputsource', icon: 'inputsource', label: widget.name, pack: 'mine', packLabel: 'My widgets', tier: 1,
    benefit: shortcut(widget), status: 'Accessibility required', template: button(widget),
  })) : [];
  const shown = inPacks([...visibleControlPacks(preferences)]);
  const main = [...sessions, ...mine, ...shown.filter(primary)];
  const older = shown.filter(control => !primary(control));
  const favorite = control => !control.template && preferences.favorites.includes(control.key);
  const rank = control => favorite(control) ? 0 : control.pack === 'mine' ? 1 : control.tier === 1 ? 2 : 3;

  const categories = [
    ['all', 'All'], ['sessions', 'Sessions'], ['mine', 'My Widgets'],
    ...PACK_ORDER.map(id => [id, PACK_NAMES[id]]), ['older', 'Single Keys'],
  ].filter(([id]) => id === 'all' || (id === 'older' ? older.length : main.some(control => control.pack === id)));
  const current = categories.some(([id]) => id === category) ? category : 'all';
  const matches = control => [control.key, control.label, control.benefit, control.packLabel].some(text => text.toLowerCase().includes(search));
  const widgets = search
    ? [...main, ...older, ...inPacks([...hiddenControlPacks(preferences)])].filter(matches)
      .sort((a, b) => Number(!a.label.toLowerCase().includes(search)) - Number(!b.label.toLowerCase().includes(search)))
    : current === 'older' ? older
      : [...main.filter(control => current === 'all' || control.pack === current)].sort((a, b) => rank(a) - rank(b));

  const measure = () => {
    const node = scroller.current;
    if (!node) return;
    const start = node.scrollLeft <= 2;
    const end = node.scrollLeft + node.clientWidth >= node.scrollWidth - 2;
    setEdges(now => now.start === start && now.end === end ? now : {start, end});
  };
  useEffect(() => {
    const node = scroller.current;
    node.scrollLeft = 0;
    node.scrollTop = 0;
    measure();
    // A mouse wheel turns sideways in the single row.
    const wheel = event => {
      if (tall || Math.abs(event.deltaX) > Math.abs(event.deltaY) || node.scrollWidth <= node.clientWidth) return;
      event.preventDefault();
      node.scrollLeft += event.deltaY;
    };
    const observer = new ResizeObserver(measure);
    observer.observe(node);
    node.addEventListener('wheel', wheel, {passive: false});
    return () => { observer.disconnect(); node.removeEventListener('wheel', wheel); };
  }, [current, search, tall]);

  const keepHeight = value => {
    const next = limit(value);
    setHeight(next);
    try { localStorage.setItem(HEIGHT_KEY, String(next)); } catch { /* The height is only a convenience. */ }
  };
  const grab = event => {
    if (event.button !== 0) return;
    const handle = event.currentTarget;
    const from = {y: event.clientY, height};
    let latest = height;
    let moved = false;
    handle.setPointerCapture(event.pointerId);
    const move = next => {
      moved ||= Math.abs(next.clientY - from.y) > 3;
      latest = limit(from.height + from.y - next.clientY);
      setHeight(latest);
    };
    const drop = () => {
      handle.removeEventListener('pointermove', move);
      handle.removeEventListener('pointerup', drop);
      handle.removeEventListener('pointercancel', drop);
      // Settle on one row unless there is room for at least two.
      keepHeight(!moved ? (tall ? SHORT : OPENED) : latest < TALL ? SHORT : latest);
    };
    handle.addEventListener('pointermove', move);
    handle.addEventListener('pointerup', drop);
    handle.addEventListener('pointercancel', drop);
  };
  const star = key => setPreferences(now => ({...now, favorites: now.favorites.includes(key)
    ? now.favorites.filter(entry => entry !== key) : [...now.favorites, key]}));

  return <section className="drawer glass" style={fills ? undefined : {height}} data-tall={tall || undefined} data-fills={fills || undefined} aria-label="Widgets">
    {!fills && <div className="drawer-handle" role="separator" aria-orientation="horizontal" aria-label="Widget drawer height" tabIndex={0}
      aria-valuemin={SHORT} aria-valuemax={limit(9999)} aria-valuenow={height} title="Drag up to see more widgets"
      onPointerDown={grab}
      onKeyDown={event => {
        const step = {ArrowUp: 60, ArrowDown: -60}[event.key];
        if (step) { event.preventDefault(); keepHeight(height + step); }
        if (event.key === 'Enter' || event.key === ' ') { event.preventDefault(); keepHeight(tall ? SHORT : OPENED); }
      }}><i/></div>}
    <div className="drawer-top">
      <LibrarySearch label="Search widgets" query={query} setQuery={setQuery}/>
      <div className="pills" role="group" aria-label="Widget categories">
        {categories.map(([id, name]) => <button key={id} type="button" aria-pressed={!search && current === id}
          onClick={() => { setQuery(''); setCategory(id); }}>{name}</button>)}
      </div>
    </div>
    <div className="drawer-widgets" ref={scroller} onScroll={measure} data-start={edges.start || undefined} data-end={edges.end || undefined}>
      {widgets.map(control => <Widget key={control.pack + control.id} control={control} status={getControlStatus(control, accessibilityAccess)}
        favorite={favorite(control)} onFavorite={() => star(control.key)} onAdd={() => onAdd(control)}/>)}
      {!widgets.length && <p className="empty-state" role="status">{search
        ? <>No widgets match “{query.trim()}”. <button type="button" onClick={() => setQuery('')}>Clear Search</button></>
        : 'Every widget pack is hidden. Turn one on in Browse.'}</p>}
    </div>
  </section>;
}

function Widget({control, status, favorite, onFavorite, onAdd}) {
  const {label, benefit, template, pack} = control;
  const {listeners, setNodeRef, isDragging} = useDraggable({
    id: `palette:${pack}:${control.id}`,
    data: {type: 'palette-item', elementType: template ? 'staticButton' : control.key, template, label, icon: control.icon, pack},
  });
  // Return and Space add the widget, so only the pointer starts a drag.
  const {onKeyDown: _, ...drag} = listeners || {};
  const starLabel = favorite ? `Remove ${label} from favorites` : `Add ${label} to favorites`;
  return <article className={'widget' + (isDragging ? ' is-dragging' : '')} data-pack={pack} title={`${benefit}${status === 'Built in' ? '' : ' ' + status + '.'}`}>
    <button type="button" className="widget-face" ref={setNodeRef} {...drag} aria-label={`Add ${label}`} onClick={onAdd}>
      <span className="widget-icon"><WidgetSymbol name={control.icon} size={34}/></span>
      <span className="widget-label">{label}</span>
    </button>
    {!template && <button type="button" className={'star' + (favorite ? ' starred' : '')} onClick={onFavorite} aria-pressed={favorite} aria-label={starLabel} title={starLabel}>
      <svg width="13" height="13" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3l2.8 5.8 6.5.9-4.7 4.6 1.1 6.4-5.7-3-5.7 3 1.1-6.4-4.7-4.6 6.5-.9Z"/></svg>
    </button>}
  </article>;
}
