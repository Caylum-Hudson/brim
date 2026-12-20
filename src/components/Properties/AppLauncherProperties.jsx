import {useEffect, useRef, useState} from 'react';
import {useRuntimePermissions} from '../../context/useRuntimePermissions';

const MAX_BLOCK_APPS = 12;

async function request(route, data) {
  const response = await fetch('/api/' + route, data ? {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify(data),
  } : {});
  const result = await response.json().catch(() => null);
  if (!response.ok || !result?.success) throw Error(result?.error || 'Could not complete the Mac action.');
  return result;
}

function AppRow({id, native, onRemove, onMoveUp, onMoveDown}) {
  const [loaded, setLoaded] = useState(null);
  useEffect(() => {
    if (!native || !id) return undefined;
    let cancelled = false;
    request('profile-icon?bundleId=' + encodeURIComponent(id))
      .then(result => { if (!cancelled) setLoaded({id, info: result}); })
      .catch(() => { if (!cancelled) setLoaded({id, info: {name: 'Unavailable · ' + id}}); });
    return () => { cancelled = true; };
  }, [id, native]);
  const info = native && loaded?.id === id ? loaded.info : null;
  const label = info?.name || id;
  return (
    <div className="session-app">
      {info?.iconData && <img width="22" height="22" src={info.iconData} alt="" />}
      <span title={id}>{label}</span>
      {onMoveUp && <button type="button" className="plain" aria-label={'Move ' + label + ' left'} onClick={onMoveUp}>↑</button>}
      {onMoveDown && <button type="button" className="plain" aria-label={'Move ' + label + ' right'} onClick={onMoveDown}>↓</button>}
      {onRemove && <button type="button" className="plain" aria-label={'Remove ' + label} onClick={onRemove}>×</button>}
    </div>
  );
}

export default function AppLauncherProperties({item, updateItem}) {
  const {native} = useRuntimePermissions();
  const isBlock = item.type === 'appBlock';
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const [pickerOpen, setPickerOpen] = useState(false);
  const [installedApps, setInstalledApps] = useState([]);
  const [query, setQuery] = useState('');
  const mountedRef = useRef(true);

  useEffect(() => {
    mountedRef.current = true;
    return () => { mountedRef.current = false; };
  }, []);

  const bundleId = typeof item.bundleId === 'string' ? item.bundleId.trim() : '';
  const apps = Array.isArray(item.apps) ? item.apps.filter(id => typeof id === 'string' && id.trim()) : [];

  const run = async fn => {
    setError('');
    setBusy(true);
    try { await fn(); }
    catch (e) { if (mountedRef.current) setError(e.message); }
    finally { if (mountedRef.current) setBusy(false); }
  };

  const openPicker = async () => {
    if (pickerOpen) { setPickerOpen(false); return; }
    const result = await request('installed-apps');
    if (!mountedRef.current) return;
    setInstalledApps(Array.isArray(result.apps) ? result.apps : []);
    setQuery('');
    setPickerOpen(true);
  };

  const selectApp = nextBundleId => {
    if (!isBlock) {
      updateItem(item.id, {bundleId: nextBundleId});
      setPickerOpen(false);
      return;
    }
    if (apps.includes(nextBundleId)) throw Error('That app is already in this block.');
    if (apps.length >= MAX_BLOCK_APPS) throw Error(`Choose up to ${MAX_BLOCK_APPS} apps per block.`);
    const nextApps = [...apps, nextBundleId];
    const autoWidth = Math.max(44, nextApps.length * 32 + Math.max(0, nextApps.length - 1) * 1 + 12);
    updateItem(item.id, {apps: nextApps, width: autoWidth});
    if (nextApps.length >= MAX_BLOCK_APPS) setPickerOpen(false);
  };

  const pickFromFinder = async () => {
    const app = await request('choose?kind=app', {});
    if (!mountedRef.current || app.cancelled) return;
    if (!app.bundleId) throw Error('Choose an installed Mac app.');
    selectApp(app.bundleId);
    setPickerOpen(false);
  };

  const filteredApps = installedApps.filter(app => {
    if (isBlock && apps.includes(app.bundleId)) return false;
    if (!isBlock && app.bundleId === bundleId) return false;
    const needle = query.trim().toLowerCase();
    return !needle || app.name.toLowerCase().includes(needle) || app.bundleId.toLowerCase().includes(needle);
  });

  if (!isBlock) {
    return (
      <section className="session-editor">
        <div className="session-heading">
          <span className="property-label">Selected app</span>
          {native && (
            <button type="button" disabled={busy} onClick={() => run(openPicker)}>
              {pickerOpen ? 'Close list' : bundleId ? 'Change app' : '+ Choose app'}
            </button>
          )}
        </div>
        {bundleId
          ? <AppRow id={bundleId} native={native} onRemove={() => updateItem(item.id, {bundleId: ''})} />
          : <p className="placement-help">Choose any installed Mac app to pin it on your Touch Bar.</p>}
        {!native && (
          <input
            className="property-input"
            aria-label="App bundle identifier"
            placeholder="com.apple.Safari"
            value={bundleId}
            onChange={e => updateItem(item.id, {bundleId: e.target.value})}
          />
        )}
        {pickerOpen && native && (
          <div className="session-app-picker">
            <input
              type="search"
              className="property-input"
              aria-label="Search installed apps"
              placeholder="Search Mac apps…"
              value={query}
              onChange={e => setQuery(e.target.value)}
            />
            <div className="session-app-results">
              {filteredApps.slice(0, 40).map(app => (
                <button
                  key={app.bundleId}
                  type="button"
                  className="session-app-option"
                  onClick={() => run(() => selectApp(app.bundleId))}
                >
                  <span>{app.name}</span>
                  <small>{app.bundleId}</small>
                </button>
              ))}
              {!filteredApps.length && <p className="placement-help">No matching apps.</p>}
            </div>
            <button type="button" className="plain" disabled={busy} onClick={() => run(pickFromFinder)}>
              Browse Finder…
            </button>
          </div>
        )}
        <label className="session-check">
          <input
            type="checkbox"
            checked={item.showLabel === true}
            onChange={e => {
              const showLabel = e.target.checked;
              updateItem(item.id, {showLabel, width: showLabel ? undefined : 44, ...(showLabel ? {} : {title: undefined})});
            }}
          />
          <span>Show app name beside icon</span>
        </label>
        {item.showLabel === true && (
          <div className="property-field">
            <label className="property-label">Custom label (optional)</label>
            <input
              className="property-input"
              placeholder="Uses app name by default"
              value={item.title || ''}
              onChange={e => updateItem(item.id, {title: e.target.value})}
            />
          </div>
        )}
        {error && <p className="layout-warning" role="alert">{error}</p>}
      </section>
    );
  }

  const moveApp = (from, to) => {
    if (to < 0 || to >= apps.length) return;
    const next = [...apps];
    const [moved] = next.splice(from, 1);
    next.splice(to, 0, moved);
    updateItem(item.id, {apps: next});
  };

  return (
    <section className="session-editor">
      <div className="session-heading">
        <span className="property-label">Apps in block ({apps.length}/{MAX_BLOCK_APPS})</span>
        {native && apps.length < MAX_BLOCK_APPS && (
          <button type="button" disabled={busy} onClick={() => run(openPicker)}>
            {pickerOpen ? 'Close list' : '+ Add app'}
          </button>
        )}
      </div>
      {pickerOpen && native && (
        <div className="session-app-picker">
          <input
            type="search"
            className="property-input"
            aria-label="Search installed apps"
            placeholder="Search Mac apps…"
            value={query}
            onChange={e => setQuery(e.target.value)}
          />
          <div className="session-app-results">
            {filteredApps.slice(0, 40).map(app => (
              <button
                key={app.bundleId}
                type="button"
                className="session-app-option"
                onClick={() => run(() => selectApp(app.bundleId))}
              >
                <span>{app.name}</span>
                <small>{app.bundleId}</small>
              </button>
            ))}
            {!filteredApps.length && <p className="placement-help">No matching apps.</p>}
          </div>
          <button type="button" className="plain" disabled={busy} onClick={() => run(pickFromFinder)}>
            Browse Finder…
          </button>
        </div>
      )}
      {apps.map((id, index) => (
        <AppRow
          key={id}
          id={id}
          native={native}
          onMoveUp={index > 0 ? () => moveApp(index, index - 1) : null}
          onMoveDown={index < apps.length - 1 ? () => moveApp(index, index + 1) : null}
          onRemove={() => {
            const next = apps.filter(existing => existing !== id);
            const autoWidth = next.length ? Math.max(44, next.length * 32 + Math.max(0, next.length - 1) * 1 + 12) : undefined;
            updateItem(item.id, {apps: next, width: autoWidth});
          }}
        />
      ))}
      {!apps.length && <p className="placement-help">Add Mac apps to display them together in one compact Touch Bar block.</p>}
      <label className="session-check">
        <input
          type="checkbox"
          checked={item.autoResize !== false}
          onChange={e => updateItem(item.id, {autoResize: e.target.checked})}
        />
        <span>Fit apps automatically</span>
      </label>
      {error && <p className="layout-warning" role="alert">{error}</p>}
    </section>
  );
}
