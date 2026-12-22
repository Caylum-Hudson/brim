import LibrarySearch from './LibrarySearch';
import {useEffect, useState} from 'react';
import {controlPacks, normalizeControlPackPreferences} from '../../data/controlPacks';
import WidgetSymbol from '../WidgetSymbol';
import './Palette.css';

export default function PackBrowser({showNotchFeatures = true, onShowNotchFeatures, onOpenSettings} = {}) {
  const [query,setQuery] = useState('');
  const [sort,setSort] = useState('alphabetical');
  const [preferences,setPreferences] = useState(() => {
    try { return normalizeControlPackPreferences(JSON.parse(localStorage.getItem('mtmr-control-packs'))); }
    catch { return normalizeControlPackPreferences(null); }
  });
  useEffect(() => {
    try { localStorage.setItem('mtmr-control-packs', JSON.stringify(preferences)); }
    catch { console.warn('Could not save widget pack preferences.'); }
  }, [preferences]);
  const search = query.trim().toLowerCase();
  const packs = controlPacks.filter(pack => (showNotchFeatures || pack.id !== 'notch') && [pack.label,pack.description,...pack.controls.map(item=>item.label)].some(value=>value.toLowerCase().includes(search))).sort((a,b)=>{
    if (sort === 'most') return b.controls.length-a.controls.length || a.label.localeCompare(b.label);
    if (sort === 'recent') return (preferences.addedAt[b.id] || 0)-(preferences.addedAt[a.id] || 0) || a.label.localeCompare(b.label);
    return a.label.localeCompare(b.label);
  });
  function togglePack(id) {
    setPreferences(previous => {
      const installed = previous.installed.includes(id);
      return {...previous, installed: installed ? previous.installed.filter(item=>item!==id) : [...previous.installed,id], hidden: installed ? previous.hidden.filter(item=>item!==id) : previous.hidden, addedAt: installed ? previous.addedAt : {...previous.addedAt,[id]:Date.now()}};
    });
  }
  function toggleVisibility(id) {
    setPreferences(prev => ({...prev, hidden: prev.hidden.includes(id)
      ? prev.hidden.filter(key=>key!==id) : [...prev.hidden,id]}));
  }
  return <main className="pack-browser-page">
    <div className="pack-browser-bar">
      <h1>Widget packs</h1>
      <LibrarySearch label="Search packs" query={query} setQuery={setQuery}/>
      <label>Sort <select aria-label="Sort packs" value={sort} onChange={event=>setSort(event.target.value)}>
        <option value="alphabetical">Alphabetical</option>
        <option value="recent">Most recently added</option>
        <option value="most">Most widgets</option>
      </select></label>
    </div>
    <div className="pack-browser-results">
      {sort==='recent' && <p className="pack-browser-note">Packs without an added date appear last.</p>}
      {packs.map(pack=>{
        const installed=preferences.installed.includes(pack.id);
        const hidden=preferences.hidden.includes(pack.id);
        return <article className="pack-card" key={pack.id} data-pack={pack.id}>
          <div className="pack-title">
            <div className="pack-keys" aria-hidden="true">
              {pack.controls.slice(0,3).map(c=><span key={c.key} className="keycap"><WidgetSymbol name={c.key} size={19}/></span>)}
            </div>
            <div><strong>{pack.label}</strong><p>{pack.description}</p></div>
          </div>
          <details className="pack-inventory" open={!!search}>
            <summary>{pack.controls.length} widgets</summary>
            <ul className="pack-samples">{pack.controls.map(c=>
            <li key={c.key} title={c.benefit}><WidgetSymbol name={c.key} size={17}/>{c.label}</li>)}</ul>
          </details>
          <footer>
            {installed && <button className="plain pack-visibility"
              aria-label={(hidden?'Show ':'Hide ')+pack.label+' in Studio'}
              onClick={()=>toggleVisibility(pack.id)}>
              {hidden?'Show in Studio':'Hide in Studio'}
            </button>}
            <button type="button" className={installed?'':'primary'}
              aria-label={(installed?'Remove ':'Add ')+pack.label+' pack'}
              title={installed?'Remove from the library. Widgets on your bar stay in place.':'Add to Studio'}
              onClick={()=>togglePack(pack.id)}>{installed?'Remove':'Add pack'}</button>
          </footer>
        </article>;
      })}
      {!packs.length && <p className="pack-browser-note" role="status">
        No packs match “{query}”. <button onClick={()=>setQuery('')}>Clear search</button>
      </p>}
      {!showNotchFeatures && <div className="pack-notch-hidden-banner">
        <div>
          <strong>Notch &amp; Shelf widgets are hidden in Touch Bar mode</strong>
          <p>Turn on Notch features anytime to unlock File Shelf, Recent Tray, AirDrop, Camera Mirror, and Meeting Mode.</p>
        </div>
        <div className="pack-notch-hidden-actions">
          {onShowNotchFeatures && <button type="button" className="primary" onClick={onShowNotchFeatures}>Show Notch features</button>}
          {onOpenSettings && <button type="button" onClick={onOpenSettings}>Open Settings</button>}
        </div>
      </div>}
    </div>
  </main>;
}
