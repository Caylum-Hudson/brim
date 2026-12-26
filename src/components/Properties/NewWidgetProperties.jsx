import { useEffect, useId, useRef, useState } from 'react';
import { useRuntimePermissions } from '../../context/useRuntimePermissions';

const WINDOW_SNAP_MODES = [
  { value: 'strip', label: 'All 4 snap buttons' },
  { value: 'leftHalf', label: 'Left half' },
  { value: 'rightHalf', label: 'Right half' },
  { value: 'maximize', label: 'Maximize' },
  { value: 'center', label: 'Center' },
];

const WEATHER_UNITS = [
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
  const cityId = useId();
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
          <div className="property-field">
            <label htmlFor={cityId} className="property-label">City</label>
            <input
              id={cityId}
              type="text"
              className="property-input"
              placeholder="Current location or city (e.g. Auckland)"
              value={item.city ?? ''}
              onChange={e => updateItem(item.id, { city: e.target.value })}
            />
          </div>
          <div className="property-field">
            <label htmlFor={weatherUnitsId} className="property-label">Units</label>
            <select
              id={weatherUnitsId}
              className="property-select"
              value={item.units || 'metric'}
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
