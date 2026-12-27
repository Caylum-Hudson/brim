import { useEffect, useId, useRef, useState } from 'react';
import { useRuntimePermissions } from '../../context/useRuntimePermissions';
import { locationOff, weatherStatus, weatherUnitsChoice } from '../../utils/weatherStatus';

const WINDOW_SNAP_MODES = [
  { value: 'strip', label: 'All 4 snap buttons' },
  { value: 'leftHalf', label: 'Left half' },
  { value: 'rightHalf', label: 'Right half' },
  { value: 'maximize', label: 'Maximize' },
  { value: 'center', label: 'Center' },
];

const WEATHER_UNITS = [
  { value: 'auto', label: 'Match Mac' },
  { value: 'metric', label: 'Celsius (°C)' },
  { value: 'imperial', label: 'Fahrenheit (°F)' },
];

const NETWORK_UNITS = [
  { value: 'dynamic', label: 'Automatic' },
  { value: 'B/s', label: 'B/s' },
  { value: 'KB/s', label: 'KB/s' },
  { value: 'MB/s', label: 'MB/s' },
  { value: 'GB/s', label: 'GB/s' },
];

const QUICK_TIPS = {
  micMute: 'Tap to mute or unmute your microphone.',
  audioOutput: 'Tap to switch between your speakers and headphones.',
  darkMode: 'Tap to switch between Light and Dark.',
  dnd: 'Tap to open Focus settings, where you can turn Do Not Disturb on or off.',
  nightShift: 'Tap to turn Night Shift on or off.',
  sleep: 'Tap to put your Mac to sleep right away.',
};

async function requestShortcutChoice() {
  const response = await fetch('/api/choose-shortcut', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({}),
  });
  const result = await response.json().catch(() => null);
  if (!response.ok || !result?.success) {
    throw Error(result?.error || 'Could not choose a Shortcut on this Mac.');
  }
  return result;
}

// The Mac answers these. A plain browser has no one to ask, and gets null.
async function askMac(url, options) {
  try {
    const result = await (await fetch(url, options)).json();
    return result?.success ? result : null;
  } catch { return null; }
}

const askAboutLocation = action => askMac('/api/weather-location', action && {
  method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify({action}),
});

/** A city field that suggests places as you type, and the way to follow this Mac instead. */
function WeatherCity({ item, updateItem }) {
  const { native } = useRuntimePermissions();
  const cityId = useId();
  const listId = useId();
  const [places, setPlaces] = useState([]);
  const [highlighted, setHighlighted] = useState(-1);
  const [location, setLocation] = useState(null);
  const [asking, setAsking] = useState(false);
  const [typing, setTyping] = useState(false);
  // Only the newest search is listened to.
  const search = useRef({number: 0, timer: null});
  const city = (item.city ?? '').trim();
  const open = places.length > 0;
  const off = locationOff(location);

  const stopSearching = () => {
    search.current.number += 1;
    clearTimeout(search.current.timer);
  };
  const close = () => {
    stopSearching();
    setTyping(false);
    setPlaces([]);
    setHighlighted(-1);
  };
  useEffect(() => {
    const current = search.current;
    return () => { current.number += 1; clearTimeout(current.timer); };
  }, []);

  useEffect(() => {
    if (!native) return undefined;
    let here = true;
    const read = () => askAboutLocation().then(result => { if (here && result) setLocation(result); });
    read();
    window.addEventListener('focus', read);
    return () => { here = false; window.removeEventListener('focus', read); };
  }, [native]);

  function type(value) {
    setTyping(true);
    updateItem(item.id, {city: value});
    stopSearching();
    setHighlighted(-1);
    const query = value.trim();
    if (!native || query.length < 2 || query.length > 80) { setPlaces([]); return; }
    const number = search.current.number;
    search.current.timer = setTimeout(async () => {
      const result = await askMac(`/api/weather-cities?q=${encodeURIComponent(query)}`);
      if (number !== search.current.number) return;
      setPlaces(result?.places ?? []);
      setHighlighted(-1);
    }, 250);
  }

  function pick(place) {
    close();
    updateItem(item.id, {city: place.city});
  }

  function onKeyDown(event) {
    if (!open || event.nativeEvent.isComposing) return;
    if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
      // The list being moved through must not change underneath.
      stopSearching();
      setHighlighted(now => event.key === 'ArrowDown' ? Math.min(now + 1, places.length - 1) : Math.max(now - 1, -1));
    } else if (event.key === 'Enter') {
      if (highlighted >= 0) pick(places[highlighted]);
      else close();
    } else if (event.key === 'Escape') {
      // Only the list closes, not the settings around it.
      event.stopPropagation();
      close();
    } else return;
    event.preventDefault();
  }

  async function useCurrentLocation() {
    close();
    updateItem(item.id, {city: undefined});
    if (!native) return;
    setAsking(true);
    const result = await askAboutLocation('use');
    setAsking(false);
    if (result) setLocation(result);
  }

  const status = weatherStatus({city, location, asking});

  return <>
    <div className="property-field">
      <label htmlFor={cityId} className="property-label">City</label>
      <input
        id={cityId}
        type="text"
        className="property-input"
        placeholder="City, such as Auckland"
        role="combobox"
        aria-autocomplete="list"
        aria-expanded={open}
        aria-controls={listId}
        aria-activedescendant={highlighted >= 0 ? `${listId}-${highlighted}` : undefined}
        autoComplete="off"
        spellCheck={false}
        value={item.city ?? ''}
        onChange={event => type(event.target.value)}
        onKeyDown={onKeyDown}
        onBlur={close}
      />
    </div>
    <ul id={listId} role="listbox" aria-label="City suggestions" className="city-suggestions" hidden={!open}>
      {places.map((place, index) => {
        const [name, ...rest] = place.title.split(', ');
        return <li key={place.title} id={`${listId}-${index}`} role="option" aria-selected={index === highlighted} title={place.title}
          // Pressing must not take the keyboard from the field, which would close the list first.
          onMouseDown={event => event.preventDefault()} onClick={() => pick(place)}>
          <b>{name}</b>{rest.length > 0 && `, ${rest.join(', ')}`}
        </li>;
      })}
    </ul>
    {native && <>
      {/* A half-typed name is not announced letter by letter. */}
      {status && !typing && <p className="placement-help" role="status">{status}</p>}
      <button type="button" className="property-button" disabled={asking} onClick={useCurrentLocation}>Use Current Location</button>
      {off && !city && <button type="button" className="property-button" onClick={() => askAboutLocation('settings')}>Open Location Settings…</button>}
    </>}
  </>;
}

function SnapHelp() {
  const { native, accessibilityAccess } = useRuntimePermissions();
  return <>
    <p className="placement-help">
      Moves the window you’re using to the left, right or center, or fills the screen. The last button has thirds and your next display. Use it from any other app.
    </p>
    {native && accessibilityAccess === false && <>
      <p className="placement-help">It needs Accessibility access before it can move windows.</p>
      <button type="button" className="quiet" onClick={() => fetch('/api/keyboard-permission', {
        method: 'POST', headers: {'Content-Type': 'application/json'}, body: '{}',
      }).catch(() => {})}>Open Accessibility Settings…</button>
    </>}
  </>;
}

function QuickShortcutProperties({ item, updateItem }) {
  const { native } = useRuntimePermissions();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const titleId = useId();
  const shortcutId = useId();
  const mountedRef = useRef(true);
  const latestItemIdRef = useRef(item.id);

  useEffect(() => {
    latestItemIdRef.current = item.id;
  }, [item.id]);

  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
    };
  }, []);

  const chooseShortcut = async () => {
    const targetId = item.id;
    setError('');
    setBusy(true);
    try {
      const choice = await requestShortcutChoice();
      if (!mountedRef.current || latestItemIdRef.current !== targetId) return;
      if (choice.cancelled) return;
      if (typeof choice.name !== 'string') {
        throw Error('Could not read the selected Shortcut.');
      }
      updateItem(targetId, { shortcut: choice.name });
    } catch (e) {
      if (mountedRef.current && latestItemIdRef.current === targetId) {
        setError(e.message);
      }
    } finally {
      if (mountedRef.current) setBusy(false);
    }
  };

  return (
    <section className="session-editor">
      <div className="property-field">
        <label htmlFor={titleId} className="property-label">Button title</label>
        <input
          id={titleId}
          type="text"
          maxLength={24}
          className="property-input"
          placeholder="Shortcut"
          value={item.title ?? ''}
          onChange={e => updateItem(item.id, { title: e.target.value })}
        />
      </div>
      <div className="property-field">
        <label htmlFor={shortcutId} className="property-label">Apple Shortcut</label>
        <input
          id={shortcutId}
          type="text"
          className="property-input"
          placeholder="Exact shortcut name"
          value={item.shortcut ?? ''}
          onChange={e => updateItem(item.id, { shortcut: e.target.value })}
        />
      </div>
      {native && (
        <button type="button" disabled={busy} onClick={chooseShortcut}>
          Choose Shortcut…
        </button>
      )}
      {error && <p className="layout-warning" role="alert">{error}</p>}
      <p className="placement-help">
        Brim may ask for your approval the first time it runs.
      </p>
    </section>
  );
}

export default function NewWidgetProperties({ item, updateItem }) {
  const modeId = useId();
  const weatherUnitsId = useId();
  const networkUnitsId = useId();
  const flipId = useId();
  const marqueeId = useId();
  const maxToShowId = useId();

  if (!item) return null;

  switch (item.type) {
    case 'windowSnap':
      return (
        <section className="session-editor">
          <div className="property-field">
            <label htmlFor={modeId} className="property-label">Snap mode</label>
            <select
              id={modeId}
              className="property-select"
              value={item.mode || 'strip'}
              onChange={e => {
                const mode = e.target.value;
                updateItem(item.id, { mode, width: mode === 'strip' ? 142 : 44 });
              }}
            >
              {WINDOW_SNAP_MODES.map(opt => (
                <option key={opt.value} value={opt.value}>{opt.label}</option>
              ))}
            </select>
          </div>
          <SnapHelp/>
        </section>
      );

    case 'quickShortcut':
      return <QuickShortcutProperties key={item.id} item={item} updateItem={updateItem} />;

    case 'weather':
      return (
        <section className="session-editor">
          <WeatherCity item={item} updateItem={updateItem} />
          <div className="property-field">
            <label htmlFor={weatherUnitsId} className="property-label">Units</label>
            <select
              id={weatherUnitsId}
              className="property-select"
              value={weatherUnitsChoice(item)}
              onChange={e => updateItem(item.id, { units: e.target.value })}
            >
              {WEATHER_UNITS.map(opt => (
                <option key={opt.value} value={opt.value}>{opt.label}</option>
              ))}
            </select>
          </div>
        </section>
      );

    case 'network':
      return (
        <section className="session-editor">
          <div className="property-field">
            <label htmlFor={networkUnitsId} className="property-label">Units</label>
            <select
              id={networkUnitsId}
              className="property-select"
              value={item.units || 'dynamic'}
              onChange={e => updateItem(item.id, { units: e.target.value })}
            >
              {NETWORK_UNITS.map(opt => (
                <option key={opt.value} value={opt.value}>{opt.label}</option>
              ))}
            </select>
          </div>
          <label htmlFor={flipId} className="session-check">
            <input
              id={flipId}
              type="checkbox"
              checked={Boolean(item.flip)}
              onChange={e => updateItem(item.id, { flip: e.target.checked })}
            />
            <span>Show upload first</span>
          </label>
        </section>
      );

    case 'music': {
      const keepStatic = Boolean(item.disableMarquee);
      return (
        <section className="session-editor">
          <div className="property-field property-toggle">
            <label htmlFor={marqueeId} className="property-label">Keep track title static</label>
            <button
              id={marqueeId}
              type="button"
              role="switch"
              aria-checked={keepStatic}
              aria-label="Keep track title static"
              className={`prop-switch ${keepStatic ? 'is-on' : ''}`}
              onClick={() => updateItem(item.id, { disableMarquee: !keepStatic })}
            >
              <span className="prop-switch-thumb" aria-hidden="true" />
            </button>
          </div>
        </section>
      );
    }

    case 'upnext':
      return (
        <section className="session-editor">
          <div className="property-field">
            <label htmlFor={maxToShowId} className="property-label">Events to show (1–5)</label>
            <input
              id={maxToShowId}
              type="number"
              min={1}
              max={5}
              step={1}
              className="property-input"
              value={item.maxToShow ?? 3}
              onChange={e => {
                const parsed = Number(e.target.value);
                if (!Number.isFinite(parsed)) return;
                const clamped = Math.min(5, Math.max(1, Math.round(parsed)));
                updateItem(item.id, { maxToShow: clamped });
              }}
            />
          </div>
        </section>
      );

    case 'micMute':
    case 'audioOutput':
    case 'darkMode':
    case 'dnd':
    case 'nightShift':
    case 'sleep':
      return <p className="placement-help">{QUICK_TIPS[item.type]}</p>;

    default:
      return null;
  }
}
