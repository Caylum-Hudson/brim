import allyIcon from '../docs/assets/studio.svg';
import DeveloperMode from './components/DeveloperMode';
import PackBrowser from './components/Palette/PackBrowser';
import TipsPage from './components/TipsPage';
import { useCallback, useEffectEvent, useState, useEffect, useRef } from 'react';
import { useApp } from './context/AppContext';
import { RuntimePermissionsProvider } from './context/RuntimePermissions';
import { getPermissionLabel } from './data/controlAvailability';
import { AppContent } from './App';
import { generateJSON } from './utils/jsonGenerator';
import { wingOverflowMessage } from './utils/notchDrop';
import { normalizeSessionItems } from './utils/launchSession';
import { workspaceImportError } from './utils/workspaceValidation';
import { paletteFor, paletteTokens, palettes, withPalette } from './utils/themeTokens.js';
import {
  DEVICE_MODE_KEY,
  NOTCH_FEATURES_KEY,
  parseDeviceModeState,
  selectDeviceMode,
} from './utils/deviceMode.js';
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
import StudioIcon from './components/StudioIcon';
import './Workspace.css';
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
  if (!native) throw new Error('Open Brim.app to use Mac integration.');
  const response = await fetch('/api/' + route, data ? {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)} : {});
  const result = await response.json().catch(() => null);
  if (!response.ok || !result?.success) throw new Error(result?.error || `The Mac action failed (${response.status}).`);
  return result;
}
function download(name, data) {
  const url = URL.createObjectURL(new Blob([JSON.stringify(data,null,2)],{type:'application/json'}));
  const a = document.createElement('a'); a.href=url; a.download=name; a.click(); setTimeout(()=>URL.revokeObjectURL(url),1000);
}
const defaults = {motion:'subtle',keepControlStrip:false,previewScalePercent:100};
// Echo the native camera sweeps without stroking the tab silhouette.
function CutoutSweep({side}) {
  return <svg aria-hidden="true" className={`cutout-sweep ${side}`} viewBox="0 0 144 52" preserveAspectRatio="none">
    {Array.from({length:14}, (_,i) => <path key={i} opacity={(1-i/14)**1.4 * .36}
      d={`M${124-i*9} 0 C${124-i*9} 28 ${137-i*7} 49 144 49`}/>)}
  </svg>;
}

export default function StudioShell() {
  const app = useApp();
  const {restoreWorkspace}=app;
  const [tab,setTab] = useState('Studio');
  const [settings,setSettings] = useState(()=> {try{return withPalette({...defaults,...JSON.parse(readPreference('studio-settings'))});}catch{return withPalette(defaults);}});
  const [status,setStatus] = useState('');
  const [saving,setSaving] = useState(false);
  const [workspaceLoadError,setWorkspaceLoadError] = useState('');
  const [workspaceReplacementPrepared,setWorkspaceReplacementPrepared] = useState(false);
  const [active,setActive] = useState('default');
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
          else {
            if (r.workspace?.profiles) restoreWorkspace(r.workspace);
            // The Mac owns the applied palette. Discard a cached preview on reopen.
            const saved = r.workspace?.settings ?? {};
            setSettings(current => withPalette({...current,...saved}, paletteFor(saved)));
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
    const items = data.profiles[app.profileId]?.items;
    const bridge = liveNotch && window.webkit?.messageHandlers?.brimNotch;
    if (bridge && items?.some(item=>item.notchZone)) {
      const fit = await bridge.postMessage({action:'preview',items});
      const warning = fit?.shown ? wingOverflowMessage(fit.overflow) : 'Brim couldn’t check the notch width.';
      if (warning && !window.confirm(warning+' Save this layout anyway?')) return;
    }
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
    setStatus(result.enabled?'Layout saved and applied.':'Layout saved. Turn the bar on to use it.');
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
    try {
      const result=await api('touchbar',{enabled:!enabled});
      setEnabled(result.enabled);
      const isNotch = simulator && simulatorPrefs.mode === 'notch';
      setStatus(isNotch
        ? (result.enabled ? 'Brim Notch on' : 'Brim Notch off')
        : (result.enabled ? 'Custom Touch Bar on' : 'Custom Touch Bar off · macOS controls restored'));
    }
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
      if('layoutCapacity' in result && result.layoutCapacity!==undefined){
        setLayoutCapacity(keepEqual(result.layoutCapacity || null));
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
    if(!native) return download('Brim.json',data);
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
    if(data.settings) {
      const imported = withPalette({...defaults,...data.settings,keepControlStrip:settings.keepControlStrip});
      setSettings(imported);
      previewPalette(imported.palette);
    }
    setWorkspaceReplacementPrepared(true);
    setTab('Studio');
    setStatus('Imported. Apply & Save to activate. The Mac’s Control Strip setting is unchanged.');
  });
  const changeTab=next=>{setTab(next);setProfileOpen(false);};
  const palette = paletteFor(settings);
  const tokens = paletteTokens(palette);
  function previewPalette(id, reveal = false) {
    const bridge = window.webkit?.messageHandlers?.brimNotch;
    if (bridge) bridge.postMessage({action:'palette', id, reveal}).then(ok => {
      if (!ok) setStatus('Couldn’t preview this palette on the notch.');
    }).catch(()=>setStatus('Couldn’t preview this palette on the notch.'));
  }
  // Device preference: loading an older workspace must not reset the setup choice.
  const [glass,setGlass]=useState(()=>readPreference('studio-liquid-glass') !== 'off');
  function chooseGlass(enabled) {
    writePreference('studio-liquid-glass',enabled?'on':'off');
    setGlass(enabled);
  }
  const [devicePrefs,setDevicePrefs]=useState(()=>parseDeviceModeState(
    readPreference(DEVICE_MODE_KEY),
    readPreference(NOTCH_FEATURES_KEY),
  ));
  const {deviceMode, showNotchFeatures} = devicePrefs;
  const chooseDeviceMode = useCallback((nextMode, syncSimulator = true) => {
    const next = selectDeviceMode(nextMode);
    writePreference(DEVICE_MODE_KEY, next.deviceMode);
    writePreference(NOTCH_FEATURES_KEY, next.showNotchFeatures ? 'on' : 'off');
    setDevicePrefs(next);
    if (syncSimulator && native && enabled !== null) {
      if (nextMode === 'touchbar' && simulator) toggleSimulator(false);
      if (nextMode === 'notch') {
        if (simulatorPrefs.mode !== 'notch') updateSimulatorPrefs({ mode: 'notch' });
        if (!simulator) toggleSimulator(true);
      }
    }
  }, [enabled, simulator, simulatorPrefs.mode, toggleSimulator, updateSimulatorPrefs]);
  const setShowNotchFeatures = useCallback((visible) => {
    writePreference(NOTCH_FEATURES_KEY, visible ? 'on' : 'off');
    setDevicePrefs(current => ({...current, showNotchFeatures: visible}));
  }, []);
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
  const liveNotch = native && showNotchFeatures && simulator && enabled && simulatorPrefs.mode==='notch';
  useEffect(()=>{
    const bridge = window.webkit?.messageHandlers?.brimNotch;
    if (!bridge) return undefined;
    const active = tab === 'Studio' && liveNotch && !showTutorial;
    bridge.postMessage({action:'studioActive', active}).catch(()=>{});
    return () => {
      if (active) bridge.postMessage({action:'studioActive', active:false}).catch(()=>{});
    };
  },[tab, liveNotch, showTutorial]);
  const layoutTools = (
      <div className="studio-tools">
        <div className="profile-picker" ref={profileRef}>
          <button aria-expanded={profileOpen} onClick={()=>setProfileOpen(!profileOpen)}>
            {currentBundle && profileIcon?.bundle===currentBundle
              ? <img src={profileIcon.url} width="20" height="20" alt=""/>
              : <StudioIcon name="bar"/>}<span className="profile-label">{app.profileId==='default'?'Default bar':profile.name}</span>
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
      </div>
  );
  return <div className="studio-shell" data-light={tokens['--studio-text']==='#000000'} data-motion={settings.motion} data-glass={glass?'on':'off'}
    data-palette={palette.id} style={{...tokens,colorScheme:tokens['--studio-text']==='#000000'?'light':'dark'}}>
    <header className="studio-header">
      <div className="brand">
        <svg className="ally-icon" aria-hidden="true" viewBox="0 0 100 100" width="42" height="42">
          <path fillRule="evenodd" d="M5 70Q5 65 13 63Q24 60 24 49L24 35Q24 22 36 23Q48 24 57 19Q68 14 72 27L78 43Q82 52 92 49Q97 48 96 54C93 71 7 86 5 70ZM47 38a8 8 0 1 0 16 0a8 8 0 1 0 -16 0Z"/>
        </svg>Brim
      </div>
      <nav aria-label="Main">
        <CutoutSweep side="left"/>
        {['Studio','Browse','Tips','Settings'].map(t=>
          <button key={t} aria-current={tab===t?'page':undefined} onClick={()=>changeTab(t)}><StudioIcon name={t}/>{t}</button>)}
        <CutoutSweep side="right"/>
      </nav>
      <div className="header-actions">
        {native ? <button className="runtime-toggle" aria-pressed={enabled===true} disabled={enabled===null||toggling} onClick={toggleTouchBar}>
          <span/>{enabled===null?'Connecting…':enabled?(liveNotch?'Notch on':'Touch Bar on'):(deviceMode==='notch'?'Notch off':'Bar off')}</button> : <span className="preview-note">Browser preview</span>}
        <button className="primary" disabled={saving || (native&&enabled===null)} onClick={save}><StudioIcon name="save" size={16}/>{saving?'Saving…':'Apply & Save'}</button>
      </div>
    </header>
    {status && <div className="studio-feedback" role="status">{status}<button className="plain" aria-label="Dismiss message" onClick={()=>setStatus('')}>×</button></div>}
    {starPrompt.visible && !showTutorial && !status && !workspaceLoadError && !controlStripError && (
      <aside className="star-nudge" aria-label="Support Brim">
        <span aria-hidden="true" className="star-nudge-icon">★</span>
        <span>Enjoying Brim?</span>
        <a href={GITHUB_REPO_URL} onClick={dismissStarPromptForever}>Star on GitHub ↗</a>
        <button type="button" className="plain" onClick={dismissStarPromptLater}>Later</button>
        <button type="button" className="plain" aria-label="Don’t show star prompt again" onClick={dismissStarPromptForever}>Don’t ask</button>
      </aside>
    )}
    {showTutorial && <div className="tutorial-backdrop" onClick={finishSetup}>
      <section className="tutorial-modal" role="dialog" aria-modal="true" aria-labelledby="tutorial-heading" onClick={e=>e.stopPropagation()}>
        <div className="tutorial-header">
          <div>
            <h2 id="tutorial-heading">Welcome to Brim</h2>
            <p>Choose your Mac to tailor Studio. You can switch anytime in Settings.</p>
          </div>
          <button type="button" className="plain" aria-label="Close tutorial" onClick={finishSetup}>×</button>
        </div>
        <fieldset className="device-choice">
          <legend>Which Mac are you using?</legend>
          <div className="device-choice-grid">
            <button type="button" className="device-card" aria-pressed={deviceMode==='notch'}
              onClick={()=>chooseDeviceMode('notch')}>
              <span className="device-glyph" aria-hidden="true">
                <svg width="34" height="22" viewBox="0 0 34 22"><rect x="1.5" y="1.5" width="31" height="19" rx="3.5"/><path d="M12.5 1.5h9v3.5a1.5 1.5 0 0 1-1.5 1.5h-6a1.5 1.5 0 0 1-1.5-1.5v-3.5Z" fill="currentColor" stroke="none"/></svg>
              </span>
              <strong>Mac with a Notch</strong>
              <span>Notch drop-down beside the camera with File Shelf, Clipboard, App Mixer &amp; Meeting Mode.</span>
            </button>
            <button type="button" className="device-card" aria-pressed={deviceMode==='touchbar'}
              onClick={()=>chooseDeviceMode('touchbar')}>
              <span className="device-glyph" aria-hidden="true">
                <svg width="34" height="22" viewBox="0 0 34 22"><rect x="1.5" y="6.5" width="31" height="9" rx="2.5"/><path d="M6 11h6M15 11h5M23 11h5"/></svg>
              </span>
              <strong>Mac with a Touch Bar</strong>
              <span>Native physical Touch Bar editor. Notch-only widgets stay hidden — and upgrade with you later.</span>
            </button>
          </div>
        </fieldset>
        {deviceMode==='notch' && <div className="drop-demo" aria-hidden="true">
          <div className="demo-notch">
            <img src={allyIcon} width="20" alt=""/><span/><StudioIcon name="study"/>
          </div>
          <div className="demo-key"><StudioIcon name="study" size={22}/>
            <svg viewBox="0 0 14 18" width="14" height="18"><path d="M1 1v14l4-4 3 6 3-1-3-6h5Z"/></svg>
          </div>
        </div>}
        <ol className="tutorial-steps">
          {deviceMode==='notch'
            ? <>
                <li><strong>Edit directly on your live notch</strong><p>In Studio, your real Mac notch opens above the window in safe preview mode (clicks never fire live actions). Drag any widget up into the notch, <b>click + press Delete</b> (or <b>drag it off the notch</b>) to remove it, and <b>double-click</b> to edit settings.</p></li>
                <li><strong>57 native tools &amp; one-tap Sessions</strong><p>Drop files onto <b>File Shelf</b> to browse recent files, shrink/strip EXIF, merge PDFs, zip, or run OCR — or add <b>Meeting mode</b>, <b>App mixer</b>, and <b>Study / Work mode</b>. Choose <b>Apply &amp; Save</b> to keep your layout.</p></li>
                <li className="tutorial-highlight"><strong>Stays out of your way</strong><p>Move up into the notch from below to open Brim (crossing sideways or dragging windows to tile leaves it closed), or press <b>⌥⇧T</b>. Switch to Touch Bar mode anytime in <b>Settings → Your Mac &amp; Notch features</b>.</p></li>
              </>
            : <>
                <li><strong>Build your physical Touch Bar</strong><p>Notch-only tools stay hidden out of your way. Click or drag widgets onto the bottom preview, arrange with <b>Auto-place evenly</b>, and choose <b>Apply &amp; Save</b>.</p></li>
                <li className="tutorial-highlight"><strong>Keep an app’s native Touch Bar &amp; Control Strip</strong><p>Open any app like Logic Pro or Safari, click the Brim hat in the menu bar and choose <b>Use native bar in current app</b> (⌘B). Enable <b>+ macOS Control Strip</b> to keep Apple’s expandable controls on the right.</p></li>
                <li><strong>Upgrading to a Notch Mac later?</strong><p>Export your workspace anytime under <b>Settings → Workspace backup</b>. Every widget, palette and per-app bar carries straight over — and you can turn on Notch features anytime in <b>Settings</b>.</p></li>
              </>}
        </ol>
        <div className="tutorial-prefs">
          <fieldset className="glass-choice">
            <legend>Appearance style</legend>
            <div>{[true,false].map(value=>
              <button type="button" key={String(value)} aria-pressed={glass===value}
                onClick={()=>chooseGlass(value)}>{value?'Liquid Glass':'Solid'}</button>)}</div>

          </fieldset>
          {native && keyboardAccess===false && <div className="tutorial-permission">
            <p>Keyboard and media shortcuts need Accessibility access.</p>
            <button type="button" onClick={()=>run(()=>api('keyboard-permission',{}))}>Open Accessibility settings</button>
          </div>}
        </div>
        <div className="tutorial-actions">
          <a href="https://github.com/Caylum-Hudson/brim/blob/main/FIRST-RUN.md">Open full picture tutorial ↗</a>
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
      <div className="editor-host">
        <RuntimePermissionsProvider accessibilityAccess={keyboardAccess} eventPostingAllowed={eventPostingAllowed}
          native={native} keepControlStrip={settings.keepControlStrip===true} updateKeepControlStrip={updateControlStrip}
          controlStripBusy={controlStripBusy} layoutCapacity={layoutCapacity} systemMonitorPreviews={systemMonitorPreviews}
          activeStudioGroupPath={activeStudioGroupPath} activeRuntimeProfile={active} activeRuntimeEnabled={enabled===true}
          previewScalePercent={settings.previewScalePercent ?? 100} updatePreviewScalePercent={updatePreviewScalePercent}>
          <AppContent layoutTools={layoutTools} onTutorial={()=>setTutorialOpen(true)} liveNotch={liveNotch} showNotchFeatures={showNotchFeatures} onFeedback={setStatus}/>
        </RuntimePermissionsProvider>
      </div>
    </>}
    {tab==='Browse' && <PackBrowser showNotchFeatures={showNotchFeatures} onShowNotchFeatures={()=>setShowNotchFeatures(true)} onOpenSettings={()=>changeTab('Settings')}/>}
    {tab==='Tips' && <TipsPage deviceMode={deviceMode} onNavigate={changeTab} onOpenTutorial={()=>setTutorialOpen(true)}/>}
    {tab==='Settings' && <main className="settings-page">
      <div className="settings-heading"><h1>Settings</h1><small>Brim · v{appMetadata.version}</small></div>
      <section><h2>Appearance</h2>
        <div className="theme-presets" role="group" aria-label="Color palette">
          {palettes.map(option => <button key={option.id} aria-pressed={palette.id===option.id}
            style={paletteTokens(option)} onClick={()=>{
              setSettings(current=>withPalette(current,option));
              previewPalette(option.id, true);
            }}>
            <span aria-hidden="true" className="swatch-notch"/>
            {option.name}<span aria-hidden="true" className="swatch-check">{palette.id===option.id?'✓':''}</span>
          </button>)}
        </div>
        <p>Preview a palette in Brim and on your notch. Choose Apply &amp; Save to keep it.</p>
        <label>Liquid Glass<input type="checkbox" role="switch" checked={glass}
          onChange={event=>chooseGlass(event.target.checked)}/></label>
        <label>Motion<select value={settings.motion} onChange={e=>setSettings(current=>({...current,motion:e.target.value}))}><option value="off">Off</option><option value="subtle">Subtle fade</option></select></label>
      </section>
      <section><h2>Your Mac &amp; Notch features</h2>
        <div className="device-choice-grid settings-device-grid" role="group" aria-label="Mac type">
          <button type="button" className="device-card" aria-pressed={deviceMode==='notch'} onClick={()=>chooseDeviceMode('notch')}>
            <strong>Mac with a Notch</strong>
            <span>Shows Notch &amp; Shelf widgets, Notch wings, and the on-screen Notch Drop-Down.</span>
          </button>
          <button type="button" className="device-card" aria-pressed={deviceMode==='touchbar'} onClick={()=>chooseDeviceMode('touchbar')}>
            <strong>Mac with a Touch Bar</strong>
            <span>Clean physical Touch Bar workspace with Notch-only widgets hidden by default.</span>
          </button>
        </div>
        <label>Show Notch features &amp; widgets
          <input type="checkbox" role="switch" checked={showNotchFeatures} onChange={e=>setShowNotchFeatures(e.target.checked)}/>
        </label>
        <p>Reveal Notch &amp; Shelf widgets (File Shelf, AirDrop, Camera Mirror, Meeting Mode) and Notch wings even in Touch Bar mode. Upgrade from a Touch Bar Mac to a Notch Mac anytime — your saved layouts carry right over.</p>
      </section>
      {native && (showNotchFeatures || simulator) && <section><h2>Notch &amp; display</h2>
        <label>Enable Notch drop-down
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
                <option value="hover">Move up into the notch, click, or use the hotkey</option>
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
          <p>{simulatorPrefs.mode === 'notch'
            ? 'Drag widgets up from Studio to place them in the notch. Right-click the notch to change width or turn it off.'
            : 'Apply & Save updates the floating bar above the Dock. Right-click the bar to change width or turn it off.'}</p>
        </>}
      </section>}
      {deviceMode === 'touchbar' && <>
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
        </> : <p><small>Open Brim.app on your Mac to manage per-app native Touch Bar rules.</small></p>}
      </section>
      </>}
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
