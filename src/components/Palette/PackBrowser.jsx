import LibrarySearch from './LibrarySearch';
import {useEffect, useMemo, useRef, useState} from 'react';
import {controlPacks, normalizeControlPackPreferences} from '../../data/controlPacks';
import {isControlSupportedForDevice, isPrimaryLibraryControl} from '../../data/controlCatalog';
import {STARTER_PRESETS, getStarterPresetPreview} from '../../data/starterPresets';
import WidgetSymbol from '../WidgetSymbol';
import StarterMiniPreview from './StarterMiniPreview.jsx';
import './Palette.css';

function DisclosureChevron() {
  return (
    <svg className="disclosure-chevron" width="12" height="12" viewBox="0 0 12 12" fill="none" aria-hidden="true">
      <path d="M4.5 2.5 8 6l-3.5 3.5" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round"/>
    </svg>
  );
}

export default function PackBrowser({deviceMode = 'notch', showNotchFeatures = true, onShowNotchFeatures, onOpenSettings, onApplyPreset} = {}) {
  const [query,setQuery] = useState('');
  const [sort,setSort] = useState('alphabetical');
  const [selectedPresetId, setSelectedPresetId] = useState(STARTER_PRESETS[0].id);
  const [openMenuId, setOpenMenuId] = useState(null);
  const activeMenuRef = useRef(null);
  const triggerRefs = useRef({});
  const [preferences,setPreferences] = useState(() => {
    try { return normalizeControlPackPreferences(JSON.parse(localStorage.getItem('mtmr-control-packs'))); }
    catch { return normalizeControlPackPreferences(null); }
  });
  useEffect(() => {
    try { localStorage.setItem('mtmr-control-packs', JSON.stringify(preferences)); }
    catch { console.warn('Could not save widget pack preferences.'); }
  }, [preferences]);
  useEffect(() => {
    if (!openMenuId) return undefined;
    const onPointerDown = event => {
      if (!activeMenuRef.current?.contains(event.target)) setOpenMenuId(null);
    };
    const onKeyDown = event => {
      if (event.key === 'Escape') {
        event.preventDefault();
        const prevId = openMenuId;
        setOpenMenuId(null);
        triggerRefs.current[prevId]?.focus();
      }
    };
    document.addEventListener('pointerdown', onPointerDown);
    document.addEventListener('keydown', onKeyDown);
    return () => {
      document.removeEventListener('pointerdown', onPointerDown);
      document.removeEventListener('keydown', onKeyDown);
    };
  }, [openMenuId]);
  const presetPreviews = useMemo(() => (
    Object.fromEntries(STARTER_PRESETS.map(preset => [
      preset.id,
      getStarterPresetPreview(preset.id, {deviceMode, showNotchFeatures}),
    ]))
  ), [deviceMode, showNotchFeatures]);
  const selectedPreset = STARTER_PRESETS.find(preset => preset.id === selectedPresetId) || STARTER_PRESETS[0];
  const search = query.trim().toLowerCase();
  const packs = controlPacks
    .filter(pack => showNotchFeatures || pack.id !== 'notch')
    .map(pack => ({
      ...pack,
      controls: pack.controls.filter(control => isControlSupportedForDevice(control, {deviceMode, showNotchFeatures})),
    }))
    .filter(pack => pack.controls.length > 0 && [pack.label,pack.description,...pack.controls.map(item=>item.label)].some(value=>value.toLowerCase().includes(search)))
    .sort((a,b)=>{
    if (sort === 'most') return b.controls.length-a.controls.length || a.label.localeCompare(b.label);
    if (sort === 'recent') return (preferences.addedAt[b.id] || 0)-(preferences.addedAt[a.id] || 0) || a.label.localeCompare(b.label);
    return a.label.localeCompare(b.label);
  });
  function togglePack(id) {
    setPreferences(previous => {
      const installed = previous.installed.includes(id);
      return {...previous, installed: installed ? previous.installed.filter(item=>item!==id) : [...previous.installed,id], hidden: installed ? previous.hidden.filter(item=>item!==id) : previous.hidden, addedAt: installed ? previous.addedAt : {...previous.addedAt,[id]:Date.now()}};
    });
    setOpenMenuId(null);
  }
  function toggleVisibility(id) {
    setPreferences(prev => ({...prev, hidden: prev.hidden.includes(id)
      ? prev.hidden.filter(key=>key!==id) : [...prev.hidden,id]}));
  }
  return <main className="pack-browser-page">
    <div className="pack-browser-results">
      <header className="pack-browser-heading">
        <h1>Browse</h1>
      </header>
      {!search && onApplyPreset && <section className="browse-starters" aria-labelledby="browse-starters-heading">
        <div className="browse-starters-heading">
          <h2 id="browse-starters-heading">Starter setups</h2>
          <p>Select a layout tuned for your {deviceMode === 'notch' && showNotchFeatures ? 'notch' : 'Touch Bar'}. You can undo with ⌘Z.</p>
        </div>
        <div className="preset-grid browse-starters-grid" role="group" aria-label="Starter setups">
          {STARTER_PRESETS.map(preset => {
            const isSelected = selectedPreset.id === preset.id;
            const preview = presetPreviews[preset.id];
            return <button
              type="button"
              className={'preset-card browse-starter-card' + (isSelected ? ' is-selected' : '')}
              key={preset.id}
              aria-pressed={isSelected}
              onClick={() => setSelectedPresetId(preset.id)}
            >
              <div className="preset-card-top">
                <strong>{preset.name}</strong>
                <span className="group-total">{preview.totalCount} items</span>
              </div>
              <p>{deviceMode === 'touchbar' && preset.touchBarTagline ? preset.touchBarTagline : preset.tagline}</p>
              <StarterMiniPreview preview={preview} />
            </button>;
          })}
        </div>
        <div className="starter-action-bar">
          <span><strong>{selectedPreset.name}</strong> selected · {presetPreviews[selectedPreset.id].totalCount} items</span>
          <button type="button" className="primary" onClick={() => onApplyPreset(selectedPreset.id)}>
            Use {selectedPreset.name}
          </button>
        </div>
      </section>}
      <div className="pack-browser-bar">
        <h2>Widget packs</h2>
        <LibrarySearch label="Search packs" query={query} setQuery={setQuery}/>
        <label>Sort <select aria-label="Sort packs" value={sort} onChange={event=>setSort(event.target.value)}>
          <option value="alphabetical">Alphabetical</option>
          <option value="recent">Most recently added</option>
          <option value="most">Most widgets</option>
        </select></label>
      </div>
      {sort==='recent' && <p className="pack-browser-note">Packs without an added date appear last.</p>}
      {packs.map(pack=>{
        const installed=preferences.installed.includes(pack.id);
        const hidden=preferences.hidden.includes(pack.id);
        const primaryControls = pack.controls.filter(c => isPrimaryLibraryControl(c, {deviceMode, developerMode: false}));
        const legacyControls = pack.controls.filter(c => !isPrimaryLibraryControl(c, {deviceMode, developerMode: false}));
        const previewControls = primaryControls.length >= 3 ? primaryControls.slice(0, 3) : pack.controls.slice(0, 3);
        const countLabel = legacyControls.length > 0
          ? `${primaryControls.length} primary · ${legacyControls.length} hardware/legacy`
          : `${pack.controls.length} widgets`;
        const menuOpen = openMenuId === pack.id;
        return <article className={'pack-card' + (menuOpen ? ' has-open-menu' : '')} key={pack.id} data-pack={pack.id}>
          <div className="pack-title">
            <div className="pack-keys" aria-hidden="true">
              {previewControls.map(c=><span key={c.key} className="keycap"><WidgetSymbol name={c.key} size={19}/></span>)}
            </div>
            <div><strong>{pack.label}</strong><p>{pack.description}</p></div>
          </div>
          <details className="pack-inventory" open={!!search}>
            <summary><DisclosureChevron/>{countLabel}</summary>
            {legacyControls.length > 0 ? (
              <div className="pack-inventory-groups">
                <div className="pack-inventory-group">
                  <span className="pack-inventory-label">Primary · {primaryControls.length}</span>
                  <ul className="pack-samples">{primaryControls.map(c=>
                    <li key={c.key} title={c.benefit}><WidgetSymbol name={c.key} size={17}/>{c.label}</li>)}</ul>
                </div>
                <div className="pack-inventory-group">
                  <span className="pack-inventory-label">Hardware &amp; legacy · {legacyControls.length}</span>
                  <ul className="pack-samples">{legacyControls.map(c=>
                    <li key={c.key} title={c.benefit}><WidgetSymbol name={c.key} size={17}/>{c.label}</li>)}</ul>
                </div>
              </div>
            ) : (
              <ul className="pack-samples">{pack.controls.map(c=>
                <li key={c.key} title={c.benefit}><WidgetSymbol name={c.key} size={17}/>{c.label}</li>)}</ul>
            )}
          </details>
          <footer>
            {installed ? (
              <>
                <div className="pack-visibility-row">
                  <span>{hidden ? 'Hidden' : 'In Studio'}</span>
                  <button
                    type="button"
                    role="switch"
                    aria-checked={!hidden}
                    aria-label={`Show ${pack.label} in Studio`}
                    className={'prop-switch' + (!hidden ? ' is-on' : '')}
                    onClick={() => toggleVisibility(pack.id)}
                  >
                    <span className="prop-switch-thumb" aria-hidden="true" />
                  </button>
                </div>
                <div className="pack-overflow-menu" ref={menuOpen ? activeMenuRef : null}>
                  <button
                    type="button"
                    ref={el => { if (el) triggerRefs.current[pack.id] = el; else delete triggerRefs.current[pack.id]; }}
                    className="plain pack-overflow-trigger"
                    aria-haspopup="menu"
                    aria-expanded={menuOpen}
                    aria-label={`More actions for ${pack.label} pack`}
                    onClick={() => setOpenMenuId(menuOpen ? null : pack.id)}
                  >⋯</button>
                  {menuOpen && (
                    <div className="pack-overflow-popover" role="menu" aria-label={`${pack.label} pack actions`}>
                      {hidden && (
                        <button type="button" role="menuitem" onClick={() => { toggleVisibility(pack.id); setOpenMenuId(null); }}>
                          Show in Studio
                        </button>
                      )}
                      <button
                        type="button"
                        role="menuitem"
                        className="danger"
                        title="Remove from the library. Widgets on your bar stay in place."
                        onClick={() => togglePack(pack.id)}
                      >
                        Remove pack
                      </button>
                    </div>
                  )}
                </div>
              </>
            ) : (
              <button type="button" className="primary"
                aria-label={'Add '+pack.label+' pack'}
                title="Add to Studio"
                onClick={()=>togglePack(pack.id)}>Add pack</button>
            )}
          </footer>
        </article>;
      })}
      {!packs.length && <p className="pack-browser-note" role="status">
        No packs match “{query}”. <button onClick={()=>setQuery('')}>Clear search</button>
      </p>}
      {!showNotchFeatures && <div className="pack-notch-hidden-banner">
        <div>
          <strong>Notch &amp; Shelf widgets are hidden in Touch Bar mode</strong>
          <p>Turn on Notch widgets anytime to unlock File Shelf, AirDrop, Camera Mirror, and Meeting Mode.</p>
        </div>
        <div className="pack-notch-hidden-actions">
          {onShowNotchFeatures && <button type="button" className="primary" onClick={onShowNotchFeatures}>Show Notch widgets</button>}
          {onOpenSettings && <button type="button" onClick={onOpenSettings}>Open Settings</button>}
        </div>
      </div>}
    </div>
  </main>;
}
