import DisclosureChevron from '../DisclosureChevron';
import {useEffect,useRef,useState} from 'react';
import {normalizeSession,sessionError,websiteAddress} from '../../utils/launchSession';
import {useRuntimePermissions} from '../../context/useRuntimePermissions';

async function request(route, data) {
  const response = await fetch('/api/'+route, data ? {
    method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data),
  } : {});
  const result = await response.json().catch(()=>null);
  if (!response.ok || !result?.success) throw Error(result?.error || 'Could not complete the Mac action.');
  return result;
}

function AppRow({id,remove,native}) {
  const [loaded,setLoaded] = useState(null);
  useEffect(()=>{
    if (!native) return undefined;
    let cancelled = false;
    request('profile-icon?bundleId='+encodeURIComponent(id))
      .then(result=>{ if (!cancelled) setLoaded({id,info:result}); })
      .catch(()=>{ if (!cancelled) setLoaded({id,info:{name:'Unavailable · '+id}}); });
    return ()=>{ cancelled = true; };
  },[id,native]);
  const info = native && loaded?.id === id ? loaded.info : null;
  return <div className="session-app">
    {info?.iconData && <img width="22" height="22" src={info.iconData} alt=""/>}
    <span title={id}>{info?.name || id}</span>
    <button type="button" className="plain" aria-label={'Remove '+(info?.name || id)} onClick={remove}>×</button>
  </div>;
}

export default function SessionProperties({item,updateItem}) {
  const {native,accessibilityAccess} = useRuntimePermissions();
  const [error,setError] = useState('');
  const [busyCount,setBusyCount] = useState(0);
  const [websitesDraft,setWebsitesDraft] = useState(null);
  const [shortcutDraft,setShortcutDraft] = useState(null);
  const [appPickerOpen,setAppPickerOpen] = useState(false);
  const [installedApps,setInstalledApps] = useState([]);
  const [appQuery,setAppQuery] = useState('');
  const busy = busyCount > 0;
  const rawAction = Array.isArray(item.actions) && item.actions[0] && typeof item.actions[0] === 'object' && !Array.isArray(item.actions[0])
    ? item.actions[0]
    : {trigger:'singleTap',action:'launchSession',session:{}};
  const rawSession = rawAction.session && typeof rawAction.session === 'object' && !Array.isArray(rawAction.session)
    ? rawAction.session
    : {};
  const apps = Array.isArray(rawSession.apps) ? rawSession.apps.filter(id=>typeof id === 'string') : [];
  const websites = Array.isArray(rawSession.websites) ? rawSession.websites.filter(site=>typeof site === 'string') : [];
  const shortcut = typeof rawSession.shortcut === 'string' ? rawSession.shortcut : '';
  const newDesktop = rawSession.newDesktop === true;
  const session = {apps,websites,shortcut,...(newDesktop ? {newDesktop:true} : {})};
  const websitesKey = JSON.stringify(websites);
  const websitesValue = websitesDraft && websitesDraft.key === websitesKey ? websitesDraft.text : websites.join('\n');
  const shortcutValue = shortcutDraft && shortcutDraft.committed === shortcut ? shortcutDraft.text : shortcut;
  const websiteCount = websites.filter(site=>site.trim()).length;

  const latestRef = useRef({item,action:rawAction,session});
  const mountedRef = useRef(true);
  useEffect(()=>{
    latestRef.current = {item,action:rawAction,session};
  });
  useEffect(()=>{
    mountedRef.current = true;
    return ()=>{ mountedRef.current = false; };
  },[]);

  const change = updater => {
    const {item:currentItem,action:currentAction,session:currentSession} = latestRef.current;
    const patch = typeof updater === 'function' ? updater(currentSession) : updater;
    if (!patch) return;
    const next = {...currentSession,...patch};
    if (next.newDesktop === true) next.newDesktop = true;
    else delete next.newDesktop;
    setError('');
    updateItem(currentItem.id,{actions:[{...currentAction,trigger:'singleTap',action:'launchSession',session:next}]});
  };
  const run = async fn => {
    const targetId = latestRef.current.item.id;
    setError('');
    setBusyCount(count=>count+1);
    try { await fn(targetId); }
    catch (e) { if (mountedRef.current && latestRef.current.item.id === targetId) setError(e.message); }
    finally { if (mountedRef.current) setBusyCount(count=>Math.max(0,count-1)); }
  };
  const addBundleId = bundleId => {
    const currentApps = latestRef.current.session.apps;
    if (currentApps.includes(bundleId)) throw Error('That app is already in this session.');
    if (currentApps.length >= 12) throw Error('Use up to 12 apps and 20 websites per session.');
    change(current=>({apps:[...current.apps,bundleId]}));
    if (currentApps.length + 1 >= 12) setAppPickerOpen(false);
  };
  const openAppPicker = async targetId => {
    if (appPickerOpen) { setAppPickerOpen(false); return; }
    const result = await request('installed-apps');
    if (!mountedRef.current || latestRef.current.item.id !== targetId) return;
    setInstalledApps(Array.isArray(result.apps) ? result.apps : []);
    setAppQuery('');
    setAppPickerOpen(true);
  };
  const pickFromFinder = async targetId => {
    const app = await request('choose?kind=app',{});
    if (!mountedRef.current || latestRef.current.item.id !== targetId) return;
    if (app.cancelled) return;
    if (!app.bundleId) throw Error('Choose an installed Mac app.');
    addBundleId(app.bundleId);
    setAppPickerOpen(false);
  };
  const pickShortcut = async targetId => {
    const choice = await request('choose-shortcut',{});
    if (!mountedRef.current || latestRef.current.item.id !== targetId) return;
    if (choice.cancelled) return;
    if (typeof choice.name !== 'string') throw Error('Could not read the selected Shortcut.');
    setShortcutDraft(null);
    change({shortcut:choice.name});
  };
  const problem = sessionError(session);
  return <section className="session-editor">
    <p>One tap starts everything below. Leave any section empty to skip it.</p>
    <label className="property-label">Button name
      <input maxLength={24} value={item.title ?? ''} onChange={e=>updateItem(item.id,{title:e.target.value})}
        onBlur={e=>updateItem(item.id,{title:e.target.value.trim() || 'Session'})}/>
    </label>
    <label className="property-toggle"><strong>Open on a new Desktop</strong>
      <input type="checkbox" checked={newDesktop} onChange={e=>change({newDesktop:e.target.checked || undefined})}/>
    </label>
    {newDesktop && <>
      <p>Makes a new Desktop and opens everything there. Apps that are already open move over, and everything else stays where it is. Leave the rest empty to only make a new Desktop.</p>
      {native && accessibilityAccess === false && <button type="button" disabled={busy} onClick={()=>run(()=>request('keyboard-permission',{}))}>Allow Accessibility…</button>}
    </>}
    <div className="session-heading"><strong>Apps · {apps.length}/12</strong>
      <button type="button" disabled={!native || busy || (!appPickerOpen && apps.length>=12)} onClick={()=>run(openAppPicker)}>
        {appPickerOpen ? 'Done' : '+ Add app'}
      </button>
    </div>
    {appPickerOpen && native && <div className="session-app-picker" onKeyDown={e=>{ if (e.key === 'Escape') setAppPickerOpen(false); }}>
      <input type="search" placeholder="Search Mac apps…" aria-label="Search installed Mac apps" value={appQuery}
        onChange={e=>setAppQuery(e.target.value)}/>
      <div className="session-app-picker-list" role="listbox" aria-label="Installed Mac apps">
        {installedApps
          .filter(entry => !apps.includes(entry.bundleId))
          .filter(entry => !appQuery.trim() || entry.name.toLowerCase().includes(appQuery.trim().toLowerCase()) || entry.bundleId.toLowerCase().includes(appQuery.trim().toLowerCase()))
          .slice(0, 40)
          .map(entry => <button type="button" key={entry.bundleId} className="session-app-option" disabled={apps.length>=12}
            onClick={()=>{ try { addBundleId(entry.bundleId); } catch (e) { setError(e.message); } }}>
            <span>{entry.name}</span>
            <small>{entry.bundleId}</small>
          </button>)}
      </div>
      <button type="button" disabled={busy || apps.length>=12} onClick={()=>run(pickFromFinder)}>Browse Finder…</button>
    </div>}
    {apps.map(id=><AppRow key={id} id={id} native={native} remove={()=>change(current=>({apps:current.apps.filter(app=>app!==id)}))}/>)}
    <label className="property-label">Websites · {websiteCount}/20
      <textarea rows={4} spellCheck="false" value={websitesValue}
        placeholder={'https://www.apple.com\nhttps://www.youtube.com'}
        onChange={e=>{
          const text = e.target.value;
          const nextSites = text.split('\n').map(websiteAddress).filter(Boolean);
          const nextKey = JSON.stringify(nextSites);
          setWebsitesDraft({key:nextKey,text});
          if (nextKey !== websitesKey) change({websites:nextSites});
        }}
        onBlur={()=>{
          setWebsitesDraft(null);
          const cleaned = websites.map(websiteAddress).filter(Boolean);
          if (JSON.stringify(cleaned) !== websitesKey) change({websites:cleaned});
        }}/>
    </label>
    <p>Paste one link per line. Your default browser opens them each time, even if they’re already open.</p>
    <label className="property-label">Apple Shortcut · optional
      <input placeholder="Exact shortcut name" value={shortcutValue}
        onChange={e=>{
          const text = e.target.value;
          const trimmed = text.trim();
          setShortcutDraft({committed:trimmed,text});
          if (trimmed !== shortcut) change({shortcut:trimmed});
        }}
        onBlur={()=>{
          setShortcutDraft(null);
          const trimmed = shortcut.trim();
          if (trimmed !== shortcut) change({shortcut:trimmed});
        }}/>
    </label>
    {native && <button type="button" disabled={busy} onClick={()=>run(pickShortcut)}>Choose from Shortcuts…</button>}
    <details className="property-more">
      <summary>Focus, notifications and battery<DisclosureChevron/></summary>
      <ol>
        <li>In Shortcuts, create a shortcut named e.g. “Study time”.</li>
        <li>Add <b>Set Focus</b>. Turn on Do Not Disturb or Work for your chosen duration. Choose allowed people and apps in System Settings → Focus.</li>
        <li>Optionally add <b>Set Low Power Mode</b> if available on your Mac. You can also add a timer or start music.</li>
        <li>Run it once in Shortcuts to check permissions, then enter its name above.</li>
      </ol>
      <button type="button" disabled={!native || busy} onClick={()=>run(()=>request('session-shortcuts',{}))}>Open Shortcuts ↗</button>
      <p>Settings stay active until they expire or you turn them off. You can create a separate “Finish” button with an off shortcut.</p>
    </details>
    {(error || problem) && <p className="layout-warning" role={error ? 'alert' : 'status'}>{error || problem}</p>}
    {native ? <button type="button" className="session-test" disabled={!!problem || busy}
      onClick={()=>run(()=>request('session-test',normalizeSession(latestRef.current.session)))}>Review & run…</button>
      : <p>Use the Mac app to choose apps and run sessions.</p>}
    <p>Choose Apply to use this. Brim asks for your approval the first time it runs.</p>
  </section>;
}
