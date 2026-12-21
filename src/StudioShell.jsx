import DeveloperMode from './components/DeveloperMode';
import PackBrowser from './components/Palette/PackBrowser';
import TipsPage from './components/TipsPage';
import { useCallback, useEffectEvent, useState, useEffect, useRef } from 'react';
import { useApp } from './context/AppContext';
import { RuntimePermissionsProvider } from './context/RuntimePermissions';
import { getPermissionLabel } from './data/controlAvailability';
import { AppContent } from './App';
import { generateJSON } from './utils/jsonGenerator';
import { normalizeSessionItems } from './utils/launchSession';
import { workspaceImportError, validImage } from './utils/workspaceValidation';
import { themeTokens } from './utils/themeTokens.js';
import {
  GITHUB_REPO_URL,
  STAR_PROMPT_KEY,
  completeStarPrompt,
  parseStarPromptState,
  recordStarPromptSave,
  shouldShowStarPrompt,
  snoozeStarPrompt,
} from './utils/starPrompt.js';
import './StudioShell.css';
import './StudioTheme.css';
import './Glass.css';
import appMetadata from '../package.json';
const keepEqual = next => previous => JSON.stringify(previous) === JSON.stringify(next) ? previous : next;
function readPreference(key) {
  try { return localStorage.getItem(key); } catch { return null; }
}
function writePreference(key, value) {
  try { localStorage.setItem(key, value); }
  catch { console.warn('Could not save local Studio preferences.'); }
}
const native = location.protocol === 'mtmr-app:';
async function api(route, data) {
  if (!native) throw new Error('Open Touch Bar Studio.app to use Mac integration.');
  const response = await fetch('/api/' + route, data ? {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)} : {});
  const result = await response.json().catch(() => null);
  if (!response.ok || !result?.success) throw new Error(result?.error || `The Mac action failed (${response.status}).`);
  return result;
}
function download(name, data) {
  const url = URL.createObjectURL(new Blob([JSON.stringify(data,null,2)],{type:'application/json'}));
  const a = document.createElement('a'); a.href=url; a.download=name; a.click(); setTimeout(()=>URL.revokeObjectURL(url),1000);
}
const defaults = {accent:'#95ead4',background:'#121619',motion:'off',keepControlStrip:false,previewScalePercent:100};
const formatSimulatorInfo = r => r?.simulatorRenderer
  ? r.simulatorRenderer + (r.layoutCapacity ? ' · ' + Math.round(r.layoutCapacity.physicalWidth) + ' × 30 pt for widgets' : '')
  : '';
export default function StudioShell() {
  const app = useApp();
  const {restoreWorkspace}=app;
  const [tab,setTab] = useState('Studio');
  const [settings,setSettings] = useState(()=> {try{return {...defaults,...JSON.parse(readPreference('studio-settings'))};}catch{return defaults;}});
  const [status,setStatus] = useState('');
  const [saving,setSaving] = useState(false);
  const [workspaceLoadError,setWorkspaceLoadError] = useState('');
  const [workspaceReplacementPrepared,setWorkspaceReplacementPrepared] = useState(false);
  const [active,setActive] = useState('default');
  const [simulatorInfo,setSimulatorInfo] = useState('');
  const [simulator,setSimulator] = useState(false);
  const [simulatorPrefs,setSimulatorPrefs] = useState({mode:'notch',notchStyle:'auto',trigger:'hover',hotkey:'optionShiftT',hideAfterTap:false});
  const [simulatorBusy,setSimulatorBusy] = useState(false);
  const [enabled,setEnabled] = useState(null);
  const [toggling,setToggling] = useState(false);
  const [keyboardAccess,setKeyboardAccess] = useState(null);
  const [eventPostingAllowed,setEventPostingAllowed] = useState(null);
  const [controlStripBusy,setControlStripBusy] = useState(false);
  const [controlStripError,setControlStripError] = useState('');
  const [layoutCapacity,setLayoutCapacity] = useState(null);
  const [systemMonitorPreviews,setSystemMonitorPreviews] = useState([]);
  const [activeStudioGroupPath,setActiveStudioGroupPath] = useState([]);
  const [nativeBarApps,setNativeBarApps] = useState([]);
  const controlStripBusyRef=useRef(false);
  const simulatorBusyRef=useRef(false);
  const simulatorPrefInFlightRef=useRef(0);
  const studioRequestRef=useRef(null);
  const refreshStudioRef=useRef(null);
  const studioWorkspaceFetchedRef=useRef(false);
  useEffect(()=>{
    if(!status) return;
    const timer=setTimeout(()=>setStatus(''),5000);
    return ()=>clearTimeout(timer);
  },[status]);
  const [profileOpen,setProfileOpen] = useState(false);
  const profileRef=useRef(null);
  useEffect(()=>{
    const close = e=>{if(e.key==='Escape'||(e.type==='pointerdown'&&!profileRef.current?.contains(e.target)))setProfileOpen(false);};
    document.addEventListener('pointerdown',close);
    document.addEventListener('keydown',close);
    return ()=>{document.removeEventListener('pointerdown',close);document.removeEventListener('keydown',close);};
  },[]);
  const importRef=useRef(null);
  useEffect(()=>{writePreference('studio-settings',JSON.stringify(settings));},[settings]);
  useEffect(()=>{
    if(!native)return;
    const refreshStudio=()=>{
      if(studioRequestRef.current)return studioRequestRef.current;
      const includeWorkspace=!studioWorkspaceFetchedRef.current;
      const request=api(includeWorkspace?'studio':'studio?statusOnly=1').then(r=>{
        if (includeWorkspace) {
          const hasStoredWorkspace = r.workspace && Object.keys(r.workspace).some(key => key !== 'settings');
          const validationError = hasStoredWorkspace ? workspaceImportError(r.workspace) : null;
          const loadError = r.workspaceLoadError || validationError || '';
          setWorkspaceLoadError(loadError);
          if (loadError) setStatus('Saved workspace needs attention. ' + loadError);
          else if (r.workspace?.profiles) {
            restoreWorkspace(r.workspace);
            setSettings(current => ({...defaults,...current,...r.workspace.settings}));
          }
          studioWorkspaceFetchedRef.current = true;
        }
        setLayoutCapacity(keepEqual(r.layoutCapacity || null));
        setSystemMonitorPreviews(keepEqual(Array.isArray(r.systemMonitorPreviews) ? r.systemMonitorPreviews : []));
        setActiveStudioGroupPath(keepEqual(Array.isArray(r.studioGroupPath) ? r.studioGroupPath : []));
        setNativeBarApps(keepEqual(Array.isArray(r.nativeBarApps) ? r.nativeBarApps : []));
        setActive(r.activeProfile);
        setEnabled(r.enabled);
        if (!simulatorBusyRef.current && simulatorPrefInFlightRef.current === 0) {
          setSimulator(!!r.simulator);
          setSimulatorInfo(formatSimulatorInfo(r));
          if (r.simulatorMode) {
            setSimulatorPrefs(keepEqual({
              mode: r.simulatorMode || 'notch',
              notchStyle: r.simulatorNotchStyle || 'auto',
              trigger: r.simulatorTrigger || 'hover',
              hotkey: r.simulatorHotkey || 'optionShiftT',
              hideAfterTap: Boolean(r.simulatorHideAfterTap),
            }));
          }
        }
        setKeyboardAccess(r.accessibilityTrusted ?? r.keyboardAccess ?? null);
        setEventPostingAllowed(r.eventPostingAllowed ?? null);
        const effective=r.keepControlStrip ?? r.workspace?.settings?.keepControlStrip;
        if(typeof effective==='boolean'&&!controlStripBusyRef.current)setSettings(s=>s.keepControlStrip===effective?s:{...s,keepControlStrip:effective});
        return r;
      }).catch(e=>{setStatus(e.message);throw e;}).finally(()=>{studioRequestRef.current=null;});
      studioRequestRef.current=request;
      return request;
    };
    refreshStudioRef.current=refreshStudio;
    refreshStudio().catch(()=>{});
    const refreshOnFocus=()=>refreshStudio().catch(()=>{});
    const refreshWhenVisible=()=>{if(document.visibilityState==='visible')refreshOnFocus();};
    window.addEventListener('focus',refreshOnFocus);
    document.addEventListener('visibilitychange',refreshWhenVisible);
    const timer=setInterval(refreshWhenVisible,2000);
    return ()=>{clearInterval(timer); window.removeEventListener('focus',refreshOnFocus); document.removeEventListener('visibilitychange',refreshWhenVisible);refreshStudioRef.current=null;};
  },[restoreWorkspace]);
  const run=async fn=>{try{await fn();}catch(e){setStatus(e.message);}};
  const profile=app.profiles[app.profileId];
  const workspace=()=>({version:1,profiles:Object.fromEntries(Object.entries(app.profiles).map(([id,p])=>{
    const {legacyItems, ...rest} = p;
    return [id,{...rest,items:JSON.parse(generateJSON(normalizeSessionItems(p.items))),...(Array.isArray(legacyItems)?{legacyItems:JSON.parse(generateJSON(normalizeSessionItems(legacyItems)))}:{}),...(p.resolvePageLayouts?{resolvePageLayouts:Object.fromEntries(Object.entries(p.resolvePageLayouts).map(([page,items])=>[page,JSON.parse(generateJSON(normalizeSessionItems(items)))]))}:{})}];
  })),settings});
  const save=()=>run(async()=>{
    if(saving || (native && !studioWorkspaceFetchedRef.current)) return;
    if(!native){setStatus('Preview saved in this browser. Open the Mac app to use the physical bar.');return;}
    let replaceUnreadable=false;
    if(workspaceLoadError){
      if(workspaceReplacementPrepared)replaceUnreadable=true;
      else {
        if(!window.confirm('The saved workspace could not be loaded. The original file will be preserved as an unreadable backup. Save this editor workspace over it? Import a backup first if you want to restore an earlier layout.'))return;
        replaceUnreadable=true;
      }
    }
    setSaving(true);
    try {
    const data = workspace();
    const problem = workspaceImportError(data);
    if (problem) throw new Error(problem);
    const result=await api('studio',{workspace:data,replaceUnreadable});
    setWorkspaceLoadError('');
    setWorkspaceReplacementPrepared(false);
    if(typeof result.keepControlStrip==='boolean')setSettings(s=>({...s,keepControlStrip:result.keepControlStrip}));
    setStarPrompt(current=>{
      const now=Date.now();
      const next=recordStarPromptSave(current.state,now);
      writePreference(STAR_PROMPT_KEY,JSON.stringify(next));
      return {state:next,visible:shouldShowStarPrompt(next,now)};
    });
    setStatus(result.enabled?'Saved and applied to your Touch Bar.':'Saved. Turn on the Touch Bar to use this layout.');
    } finally { setSaving(false); }
  });
  const updateControlStrip=useCallback(async value=>{
    if(controlStripBusyRef.current)return;
    if(!native){setSettings(s=>({...s,keepControlStrip:value}));return;}
    const previous=settings.keepControlStrip===true;
    controlStripBusyRef.current=true;setControlStripBusy(true);setControlStripError('');
    setSettings(s=>({...s,keepControlStrip:value}));
    try{
      const result=await api('control-strip',{enabled:value});
      const effective=typeof result.keepControlStrip==='boolean'?result.keepControlStrip:value;
      setSettings(s=>({...s,keepControlStrip:effective}));
      setStatus(effective?'macOS Control Strip kept available':'macOS Control Strip removed');
    }catch(error){
      setSettings(s=>({...s,keepControlStrip:previous}));setControlStripError(error.message);setStatus('Could not update the macOS Control Strip setting.');
    }finally{controlStripBusyRef.current=false;setControlStripBusy(false);}
  },[settings.keepControlStrip]);
  const updatePreviewScalePercent = useCallback(value=>setSettings(current=>({...current,previewScalePercent:value})),[]);
  const recheckAccessibility=()=>{refreshStudioRef.current?.().catch(e=>setControlStripError(e.message));};
  const toggleTouchBar=()=>run(async()=>{
    setToggling(true);
    try {const result=await api('touchbar',{enabled:!enabled});setEnabled(result.enabled);setStatus(result.enabled?'Custom Touch Bar on':'Custom Touch Bar off · macOS controls restored');}
    finally {setToggling(false);}
  });
  const updateSimulatorPrefs=useCallback(async patch=>{
    simulatorPrefInFlightRef.current += 1;
    setSimulatorPrefs(current=>({...current,...patch}));
    try{
      const result=await api('simulator',patch);
      if (simulatorPrefInFlightRef.current === 1 && result.simulatorMode) {
        setSimulatorPrefs({
          mode: result.simulatorMode,
          notchStyle: result.simulatorNotchStyle || 'auto',
          trigger: result.simulatorTrigger || 'hover',
          hotkey: result.simulatorHotkey || 'optionShiftT',
          hideAfterTap: Boolean(result.simulatorHideAfterTap),
        });
      }
    }catch(error){
      setStatus(error.message);
      refreshStudioRef.current?.().catch(()=>{});
    }finally{
      simulatorPrefInFlightRef.current = Math.max(0, simulatorPrefInFlightRef.current - 1);
    }
  },[]);
  const toggleSimulator=useCallback(async value=>{
    if(simulatorBusyRef.current || enabled===null) return;
    const previous=simulator;
    simulatorBusyRef.current=true;
    setSimulatorBusy(true);
    setSimulator(value);
    try{
      const result=await api('simulator',{enabled:value});
      setSimulator(!!result.simulator);
      setEnabled(result.enabled);
      if('simulatorRenderer' in result || 'layoutCapacity' in result){
        if(result.layoutCapacity!==undefined) setLayoutCapacity(keepEqual(result.layoutCapacity || null));
        setSimulatorInfo(formatSimulatorInfo(result));
      }
      const pending=studioRequestRef.current;
      if(pending) await pending.catch(()=>{});
      simulatorBusyRef.current=false;
      refreshStudioRef.current?.().catch(()=>{});
    }catch(error){
      setSimulator(previous);
      setStatus(error.message);
    }finally{
      simulatorBusyRef.current=false;
      setSimulatorBusy(false);
    }
  },[enabled,simulator]);
  const onKey = useEffectEvent(e => {
      if(!(e.metaKey || e.ctrlKey)) return;
      if(e.key.toLowerCase()==='s'){e.preventDefault();save();}
      if(e.key.toLowerCase()==='z' && tab==='Studio' && !e.target.isContentEditable && !e.target.closest?.('input,select,textarea,[contenteditable]')){
        e.preventDefault();
        if(e.shiftKey) app.redo(); else app.undo();
      }
  });
  useEffect(()=>{
    window.addEventListener('keydown',onKey);
    return ()=>window.removeEventListener('keydown',onKey);
  },[]);
  const [profileIcon,setProfileIcon]=useState(null);
  const currentBundle=profile?.bundleId;
  useEffect(()=>{
    if(!native || !currentBundle)return;
    let stale=false;
    api('profile-icon?bundleId='+encodeURIComponent(currentBundle))
      .then(r=>{if(!stale)setProfileIcon({bundle:currentBundle,url:r.iconData});})
      .catch(()=>{});
    return ()=>{stale=true;};
  },[currentBundle]);
  const addProfile=()=>run(async()=>{
    const choice=await api('choose?kind=app',{});
    if(choice.cancelled)return;
    if(!choice.bundleId)throw Error('Choose an installed Mac app.');
    app.addProfile({...choice, id:crypto.randomUUID()});
    setProfileOpen(false);
    setStatus('App layout opened. Apply & Save to activate it.');
  });
  const addNativeBarApp=()=>run(async()=>{
    const choice=await api('choose?kind=app',{});
    if(choice.cancelled)return;
    if(!choice.bundleId)throw Error('Choose an installed Mac app.');
    const result=await api('native-bar-apps',{action:'add',bundleId:choice.bundleId});
    setNativeBarApps(Array.isArray(result.nativeBarApps)?result.nativeBarApps:[]);
    setStatus(`${choice.name || choice.bundleId} will now use Apple’s native Touch Bar.`);
  });
  const removeNativeBarApp=bundleId=>run(async()=>{
    const result=await api('native-bar-apps',{action:'remove',bundleId});
    setNativeBarApps(Array.isArray(result.nativeBarApps)?result.nativeBarApps:[]);
    setStatus('App removed from the native Touch Bar list.');
  });
  const removeProfile=()=>{
    if(!confirm('Delete the layout for '+profile.name+'? This also removes any archived pages in that layout.')) return;
    const next={...app.profiles};
    delete next[app.profileId];
    app.switchProfile('default');
    app.setProfiles(next);
    setProfileOpen(false);
  };
  const exportWorkspace=()=>run(async()=>{
    const data=workspace();
    const problem=workspaceImportError(data);
    if(problem) throw new Error(problem);
    if(!native) return download('Touch Bar Studio.json',data);
    const result=await api('export-workspace',data);
    if(!result.cancelled)setStatus('Workspace exported.');
  });
  const importWorkspace=event=>run(async()=>{
    const file=event.target.files[0];
    event.target.value='';
    if(!file)return;
    const data=JSON.parse(await file.text());
    const error=workspaceImportError(data);
    if(error)throw Error(error);
    if(!confirm('Replace your current edits with this backup? Apply & Save will make the imported layout active.'))return;
    app.restoreWorkspace(data);
    if(data.settings)setSettings(current=>({...defaults,...data.settings,keepControlStrip:current.keepControlStrip}));
    setWorkspaceReplacementPrepared(true);
    setTab('Studio');
    setStatus('Imported. Apply & Save to activate. The Mac’s Control Strip setting is unchanged.');
  });
  const changeTab=next=>{setTab(next);setProfileOpen(false);};
  const tokens=themeTokens(settings.background,settings.accent);
  // Device preference: loading an older workspace must not reset the setup choice.
  const [glass,setGlass]=useState(()=>readPreference('studio-liquid-glass') !== 'off');
  function chooseGlass(enabled) {
    writePreference('studio-liquid-glass',enabled?'on':'off');
    setGlass(enabled);
  }
  const [firstRun,setFirstRun]=useState(()=>native && !readPreference('studio-welcome-seen'));
  const [tutorialOpen,setTutorialOpen]=useState(false);
  const [starPrompt,setStarPrompt]=useState(()=>{
    const now=Date.now();
    const state=parseStarPromptState(readPreference(STAR_PROMPT_KEY),now);
    writePreference(STAR_PROMPT_KEY,JSON.stringify(state));
    return {state,visible:shouldShowStarPrompt(state,now)};
  });
  const dismissStarPromptLater=()=>{
    const now=Date.now();
    setStarPrompt(current=>{
      const next=snoozeStarPrompt(current.state,now);
      writePreference(STAR_PROMPT_KEY,JSON.stringify(next));
      return {state:next,visible:false};
    });
  };
  const dismissStarPromptForever=()=>{
    const now=Date.now();
    setStarPrompt(current=>{
      const next=completeStarPrompt(current.state,now);
      writePreference(STAR_PROMPT_KEY,JSON.stringify(next));
      return {state:next,visible:false};
    });
  };
  const showTutorial = (firstRun && enabled!==null) || tutorialOpen;
  const finishSetup=useCallback(()=>{
    writePreference('studio-welcome-seen','1');
    setFirstRun(false);
    setTutorialOpen(false);
  },[]);
  useEffect(()=>{
    if(!showTutorial)return undefined;
    const onEscape=e=>{if(e.key==='Escape')finishSetup();};
    window.addEventListener('keydown',onEscape);
    return ()=>window.removeEventListener('keydown',onEscape);
  },[showTutorial,finishSetup]);
  return <div className="studio-shell" data-motion={settings.motion} data-glass={glass?'on':'off'}
    style={{...tokens,colorScheme:tokens['--studio-text']==='#000000'?'light':'dark',
      backgroundImage:validImage(settings.image)?'linear-gradient(var(--studio-bg) 0%,transparent 200%),url("'+settings.image+'")':undefined}}>
    <header className="studio-header">
      <div className="brand">
        <svg viewBox="0 0 36 36" width="34" height="34" aria-hidden="true">
          <rect width="36" height="36" rx="10" fill="currentColor" stroke="none"/>
          <path d="M8 16v4m5-9v14m5-11v8m5-10v12m5-8v4" stroke="var(--studio-primary-text)" strokeWidth="2.8"/>
        </svg>Touch Bar Studio
      </div>
      <nav aria-label="Main">{['Studio','Browse','Tips','Settings'].map(t=>
        <button key={t} aria-current={tab===t?'page':undefined} onClick={()=>changeTab(t)}>{t}</button>)}</nav>
      <div className="header-actions">
        {native ? <button className="runtime-toggle" aria-pressed={enabled===true} disabled={enabled===null||toggling} onClick={toggleTouchBar}>
          <span/>{enabled===null?'Connecting…':enabled?'Touch Bar on':'Touch Bar off'}</button> : <span className="preview-note">Browser preview</span>}
        <button className="primary" disabled={saving || (native&&enabled===null)} onClick={save}>{saving?'Saving…':'Apply & Save'}</button>
      </div>
    </header>
    {status && <div className="studio-feedback" role="status">{status}<button className="plain" aria-label="Dismiss message" onClick={()=>setStatus('')}>×</button></div>}
    {starPrompt.visible && !showTutorial && !status && !workspaceLoadError && !controlStripError && (
      <aside className="star-nudge" aria-label="Support Touch Bar Studio">
        <span aria-hidden="true" className="star-nudge-icon">★</span>
        <span>Enjoying Touch Bar Studio?</span>
        <a href={GITHUB_REPO_URL} onClick={dismissStarPromptForever}>Star on GitHub ↗</a>
        <button type="button" className="plain" onClick={dismissStarPromptLater}>Later</button>
        <button type="button" className="plain" aria-label="Don’t show star prompt again" onClick={dismissStarPromptForever}>Don’t ask</button>
      </aside>
    )}
    {showTutorial && <div className="tutorial-backdrop" onClick={finishSetup}>
      <section className="tutorial-modal" role="dialog" aria-modal="true" aria-labelledby="tutorial-heading" onClick={e=>e.stopPropagation()}>
        <div className="tutorial-header">
          <div>
            <span className="tutorial-eyebrow">Quick start tutorial</span>
            <h2 id="tutorial-heading">Welcome to Touch Bar Studio</h2>
          </div>
          <button type="button" className="plain" aria-label="Close tutorial" onClick={finishSetup}>×</button>
        </div>
        <ol className="tutorial-steps">
          <li><strong>1. Build your bar</strong><p>Click <b>+</b> or drag widgets down to the preview, choose <b>Auto-place evenly</b>, then click <b>Apply &amp; Save</b>.</p></li>
          <li className="tutorial-highlight"><strong>2. Keep any app’s native Touch Bar</strong><p>Want Safari, Logic Pro, or another app to keep its own built-in Touch Bar? Click the <b>Studio waveform icon</b> in the macOS menu bar while that app is open and choose <b>Use native bar in current app</b> (<code>⌘B</code>) — or manage your full list in <b>Settings → Apps that use Apple’s native Touch Bar</b>.</p></li>
          <li><strong>3. Keep Apple’s Control Strip</strong><p>Click <b>+ macOS Control Strip</b> above the preview to keep Apple’s expandable controls a tap away on the right.</p></li>
          <li><strong>4. Start a study or work session</strong><p>Add a button from <b>Sessions</b> to open apps and websites together. Choose an Apple Shortcut to turn on Do Not Disturb or a custom Focus.</p></li>
          <li><strong>5. Create custom shortcuts &amp; per-app bars</strong><p>Switch layouts from the top-left <b>Default bar</b> menu, or turn on <b>Settings → Developer mode</b> to add your own keyboard shortcut buttons.</p></li>
        </ol>
        <div className="tutorial-prefs">
          <fieldset className="glass-choice">
            <legend>Appearance style</legend>
            <div>{[true,false].map(value=>
              <button type="button" key={String(value)} aria-pressed={glass===value}
                onClick={()=>chooseGlass(value)}>{value?'Liquid Glass':'Solid'}</button>)}</div>
            <small>Change anytime in Settings.</small>
          </fieldset>
          {native && keyboardAccess===false && <div className="tutorial-permission">
            <p>Keyboard and media shortcuts need Accessibility access.</p>
            <button type="button" onClick={()=>run(()=>api('keyboard-permission',{}))}>Open Accessibility settings</button>
          </div>}
        </div>
        <div className="tutorial-actions">
          <a href="https://github.com/Caylum-Hudson/touch-bar-studio/blob/main/FIRST-RUN.md">Open full picture tutorial ↗</a>
          <button type="button" className="primary" onClick={finishSetup}>Start editing</button>
        </div>
      </section>
    </div>}
    {!firstRun && native && keyboardAccess===false && tab!=='Settings' && <div className="notice" role="status">
      Keyboard and media shortcuts need Accessibility access.
      <button onClick={()=>changeTab('Settings')}>Review access</button>
    </div>}
    {workspaceLoadError && <div className="notice" role="alert">{workspaceLoadError} Import a backup in Settings before saving.</div>}
    {controlStripError && <div className="notice" role="alert">{controlStripError}</div>}
    {tab==='Studio' && <>
      <div className="studio-tools">
        <div className="profile-picker" ref={profileRef}>
          <button aria-expanded={profileOpen} onClick={()=>setProfileOpen(!profileOpen)}>
            {currentBundle && profileIcon?.bundle===currentBundle
              ? <img src={profileIcon.url} width="20" height="20" alt=""/>
              : <span className="profile-symbol">⌘</span>}{app.profileId==='default'?'Default bar':profile.name}
            {profile.enabled===false?' (off)':''} <span aria-hidden="true">⌄</span>
          </button>
          {profileOpen && <div className="profile-list">
            <h3>Choose a layout</h3>
            {Object.entries(app.profiles).map(([id,p])=><button key={id} aria-pressed={id===app.profileId}
              onClick={()=>{app.switchProfile(id);setProfileOpen(false);}}>
              {id==='default'?'Default bar':p.name}{p.enabled===false?' (off)':''}{id===app.profileId?' ✓':''}
            </button>)}
            <button onClick={addProfile}>+ Add app layout…</button>
            {app.profileId!=='default' && <>
              <label><input type="checkbox" checked={profile.enabled!==false} onChange={e=>{
                const nextEnabled = e.target.checked;
                if (nextEnabled) {
                  const bundleId = typeof profile.bundleId === 'string' ? profile.bundleId.trim() : '';
                  if (!bundleId) { setStatus('This layout needs an app bundle identifier before it can be enabled.'); return; }
                  const conflict = Object.entries(app.profiles).find(([otherId, other]) =>
                    otherId !== 'default' && otherId !== app.profileId && other.enabled !== false &&
                    typeof other.bundleId === 'string' && other.bundleId.trim() === bundleId
                  );
                  if (conflict) { setStatus(`Disable the existing layout for ${conflict[1].name || bundleId} first.`); return; }
                }
                app.setProfiles({...app.profiles,[app.profileId]:{...profile,enabled:nextEnabled}});
              }}/> Use when this app is active</label>
              <button className="danger" onClick={removeProfile}>Delete this layout</button>
            </>}
          </div>}
        </div>
        {app.groupPath.length>0 && <><button onClick={app.leaveGroup}>‹ Back</button><strong>{app.groupNames.join(' / ')}</strong></>}
        {native && enabled && active!==app.profileId && <small>Active now · {app.profiles[active]?.name || 'Default bar'}</small>}
        <button className="plain help-toggle" onClick={()=>setTutorialOpen(true)}>
          <svg viewBox="0 0 24 24" width="17" height="17" aria-hidden="true"><circle cx="12" cy="12" r="10"/><path d="M9 9a3 3 0 1 1 5 2c-1 1-2 1-2 3m0 3v.1"/></svg>
          Tutorial
        </button>
      </div>
      <div className="editor-host">
        <RuntimePermissionsProvider accessibilityAccess={keyboardAccess} eventPostingAllowed={eventPostingAllowed}
          native={native} keepControlStrip={settings.keepControlStrip===true} updateKeepControlStrip={updateControlStrip}
          controlStripBusy={controlStripBusy} layoutCapacity={layoutCapacity} systemMonitorPreviews={systemMonitorPreviews}
          activeStudioGroupPath={activeStudioGroupPath} activeRuntimeProfile={active} activeRuntimeEnabled={enabled===true}
          previewScalePercent={settings.previewScalePercent ?? 100} updatePreviewScalePercent={updatePreviewScalePercent}>
          <AppContent/>
        </RuntimePermissionsProvider>
      </div>
    </>}
    {tab==='Browse' && <PackBrowser/>}
    {tab==='Tips' && <TipsPage onNavigate={changeTab} onOpenTutorial={()=>setTutorialOpen(true)}/>}
    {tab==='Settings' && <main className="settings-page">
      <div className="settings-heading"><h1>Settings</h1><small>Touch Bar Studio · v{appMetadata.version}</small></div>
      {native && <section><h2>Touch Bar Simulator</h2>
        <label>Enable on-screen Touch Bar (Notch Drop-Down or floating bar)
          <input type="checkbox" checked={simulator} disabled={simulatorBusy || enabled===null} onChange={e=>toggleSimulator(e.target.checked)}/>
        </label>
        {simulator && <>
          <label>Placement
            <select value={simulatorPrefs.mode} disabled={simulatorBusy} onChange={e=>updateSimulatorPrefs({mode:e.target.value})}>
              <option value="notch">Notch drop-down (auto-hide)</option>
              <option value="bottom">Floating bar above Dock</option>
            </select>
          </label>
          {simulatorPrefs.mode === 'notch' && <>
            <label>Notch shape
              <select value={simulatorPrefs.notchStyle} disabled={simulatorBusy} onChange={e=>updateSimulatorPrefs({notchStyle:e.target.value})}>
                <option value="auto">Auto (Notch on MacBook · Pill on external)</option>
                <option value="notch">Attached notch</option>
                <option value="pill">Floating Dynamic Island pill</option>
              </select>
            </label>
            <label>Open when
              <select value={simulatorPrefs.trigger} disabled={simulatorBusy} onChange={e=>updateSimulatorPrefs({trigger:e.target.value})}>
                <option value="hover">Hover camera notch, click, or hotkey</option>
                <option value="click">Click notch or hotkey</option>
                <option value="hotkey">Global hotkey only</option>
              </select>
            </label>
            <label>Global hotkey
              <select value={simulatorPrefs.hotkey} disabled={simulatorBusy} onChange={e=>updateSimulatorPrefs({hotkey:e.target.value})}>
                <option value="optionShiftT">⌥⇧T (Option + Shift + T)</option>
                <option value="optionSpace">⌥Space (Option + Space)</option>
                <option value="controlSpace">⌃Space (Control + Space)</option>
                <option value="commandShiftB">⌘⇧B (Command + Shift + B)</option>
                <option value="off">Off</option>
              </select>
            </label>
            <label>Hide automatically after clicking a button
              <input type="checkbox" checked={simulatorPrefs.hideAfterTap} disabled={simulatorBusy} onChange={e=>updateSimulatorPrefs({hideAfterTap:e.target.checked})}/>
            </label>
          </>}
          <p>{simulatorInfo || 'Waiting for a visible layout'} · Right-click the bar to switch modes or change width.</p>
        </>}
        <p>{simulatorPrefs.mode === 'notch'
          ? 'Move your mouse into the camera notch (or press your hotkey) to drop down your custom Touch Bar. Press Esc or move away to tuck it back in.'
          : 'Apply & Save updates the floating bar above the Dock. Click to run real actions, hold for a long press, and drag sliders.'}</p>
      </section>}
      <section><h2>macOS Control Strip</h2>
        <label>Keep Apple’s expandable controls on the right
          <input type="checkbox" checked={settings.keepControlStrip} disabled={controlStripBusy} onChange={e=>updateControlStrip(e.target.checked)}/>
        </label>
        <p>Applies immediately to all layouts. Use the arrow on the bar to expand Apple’s controls.</p>
        <button onClick={()=>run(()=>api('control-strip-settings',{}))}>Open Apple Keyboard settings…</button>
      </section>
      <section><h2>Apps that use Apple’s native Touch Bar</h2>
        <p>Studio automatically steps aside whenever one of these apps is in focus so you get that app’s built-in Touch Bar controls. You can also toggle the focused app anytime from the menu bar (<strong>Use native bar in current app</strong>, <code>⌘B</code>).</p>
        {native ? <>
          {nativeBarApps.length > 0 ? <div className="native-bar-apps-list">
            {nativeBarApps.map(entry => <div className="shortcut-row" key={entry.bundleId}>
              <div><strong>{entry.name}</strong><br/><small>{entry.bundleId}</small></div>
              <button type="button" onClick={()=>removeNativeBarApp(entry.bundleId)}>Remove</button>
            </div>)}
          </div> : <p><small>No apps added yet. Studio will show your custom bar in every app.</small></p>}
          <button type="button" onClick={addNativeBarApp}>+ Choose app…</button>
        </> : <p><small>Open Touch Bar Studio.app on your Mac to manage per-app native Touch Bar rules.</small></p>}
      </section>
      <section><h2>Appearance</h2>
        <label>Liquid Glass<input type="checkbox" role="switch" checked={glass}
          onChange={event=>chooseGlass(event.target.checked)}/></label>
        <p>Use translucent panels and soft highlights. The Touch Bar stays black.</p>
        <label>Accent color<input type="color" value={settings.accent} onChange={e=>setSettings(current=>({...current,accent:e.target.value}))}/></label>
        <label>Background color<input type="color" value={settings.background} onChange={e=>setSettings(current=>({...current,background:e.target.value}))}/></label>
        <label>Motion<select value={settings.motion} onChange={e=>setSettings(current=>({...current,motion:e.target.value}))}><option value="off">Off</option><option value="subtle">Subtle fade</option></select></label>
        <button onClick={()=>run(async()=>{const r=await api('choose?kind=image',{});if(r.image)setSettings(current=>({...current,image:r.image}));})}>Choose background…</button>
        <button onClick={()=>setSettings(current=>({...current,background:defaults.background,accent:defaults.accent,image:null}))}>Reset colors & image</button>
      </section>
      <section><h2>Keyboard access</h2>
        <p>Accessibility lets buttons send keyboard and media shortcuts. Full Disk Access is unnecessary.</p>
        <p>Accessibility <strong>{getPermissionLabel(keyboardAccess)}</strong></p>
        <p>Keyboard events <strong>{getPermissionLabel(eventPostingAllowed)}</strong></p>
        <button onClick={()=>run(()=>api('keyboard-permission',{}))}>Review Accessibility settings</button>
        <button onClick={recheckAccessibility}>Recheck access</button>
      </section>
      <DeveloperMode/>
      <section><h2>Workspace backup</h2>
        <p>Save a copy of your layouts and appearance before making changes. Library favorites and hidden packs stay on this Mac.</p>
        <button onClick={exportWorkspace}>Export workspace</button>
        <button onClick={()=>importRef.current.click()}>Import workspace</button>
        <input ref={importRef} hidden type="file" accept=".json" onChange={importWorkspace}/>
      </section>
    </main>}
  </div>;
}
