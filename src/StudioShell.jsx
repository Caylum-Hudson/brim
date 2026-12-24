import DeveloperMode from './components/DeveloperMode';
import PackBrowser from './components/Palette/PackBrowser';
import TipsPage from './components/TipsPage';
import { STARTER_PRESETS, buildStarterPresetItems, getStarterPresetPreview } from './data/starterPresets';
import StarterMiniPreview from './components/Palette/StarterMiniPreview';
import { useCallback, useEffectEvent, useMemo, useState, useEffect, useRef } from 'react';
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
  previewSurface, DEVICE_MODE_KEY,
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
  const [savedPaletteId,setSavedPaletteId] = useState(()=>paletteFor(settings).id);
  const [status,setStatus] = useState('');
  const [saving,setSaving] = useState(false);
  const [workspaceLoadError,setWorkspaceLoadError] = useState('');
  const [workspaceReplacementPrepared,setWorkspaceReplacementPrepared] = useState(false);
  const [active,setActive] = useState('default');
  const [simulator,setSimulator] = useState(false);
  const [simulatorPrefs,setSimulatorPrefs] = useState({mode:'notch',notchStyle:'auto',trigger:'hover',hotkey:'optionShiftT',hideAfterTap:false,hideInFullScreen:false});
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
    const delay = typeof status === 'object' && status.canUndo ? 6500 : 5000;
    const timer=setTimeout(()=>setStatus(''),delay);
    return ()=>clearTimeout(timer);
  },[status]);
  useEffect(()=>{
    setStatus(current => (current && typeof current === 'object' && current.canUndo ? '' : current));
  },[app.profileId]);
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
            const resolvedPalette = paletteFor(saved);
            setSettings(current => withPalette({...current,...saved}, resolvedPalette));
            setSavedPaletteId(resolvedPalette.id);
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
              hideInFullScreen: Boolean(r.simulatorHideInFullScreen),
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
    setSavedPaletteId(paletteFor(data.settings).id);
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
      const isFloatingBar = simulator && simulatorPrefs.mode !== 'notch';
      setStatus(isNotch
        ? (result.enabled ? 'Brim Notch on' : 'Brim Notch off')
        : isFloatingBar
          ? (result.enabled ? 'Floating bar on' : 'Floating bar off')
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
          hideInFullScreen: Boolean(result.simulatorHideInFullScreen),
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
      if(showTutorial || document.querySelector('dialog[open]')) return;
      if(!(e.metaKey || e.ctrlKey)) return;
      if(e.key.toLowerCase()==='s'){e.preventDefault();save();}
      if(e.key.toLowerCase()==='z' && tab==='Studio' && !e.target.isContentEditable && !e.target.closest?.('input,select,textarea,[contenteditable]')){
        e.preventDefault();
        if(e.shiftKey) app.redo();
        else {
          app.undo();
          setStatus(current => (current && typeof current === 'object' && current.canUndo ? '' : current));
        }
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
  const [tutorialStep,setTutorialStep]=useState(0);
  const [selectedPreset,setSelectedPreset]=useState('minimalist');
  const tutorialDialogRef=useRef(null);
  const prevFocusRef=useRef(null);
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
  const openTutorial=useCallback(()=>{
    prevFocusRef.current = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    setSelectedPreset('minimalist');
    setTutorialStep(0);
    setTutorialOpen(true);
  },[]);
  const finishSetup=useCallback(()=>{
    writePreference('studio-welcome-seen','1');
    setFirstRun(false);
    setTutorialOpen(false);
    setTutorialStep(0);
  },[]);
  useEffect(()=>{
    if(!showTutorial) return undefined;
    const dialog = tutorialDialogRef.current;
    if (!dialog) return undefined;
    if (!prevFocusRef.current && document.activeElement instanceof HTMLElement && document.activeElement !== document.body) {
      prevFocusRef.current = document.activeElement;
    }
    if (typeof dialog.showModal === 'function') {
      if (!dialog.open) dialog.showModal();
    } else {
      dialog.setAttribute('open', '');
    }
    return () => {
      if (typeof dialog.close === 'function') {
        if (dialog.open) dialog.close();
      } else {
        dialog.removeAttribute('open');
      }
      const restoreTarget = prevFocusRef.current;
      prevFocusRef.current = null;
      if (restoreTarget && typeof restoreTarget.focus === 'function' && restoreTarget.isConnected) {
        restoreTarget.focus();
      }
    };
  },[showTutorial]);
  const applyStarterPreset=useCallback((presetId, { switchToStudio = false } = {})=>{
    const preset=STARTER_PRESETS.find(item=>item.id===presetId);
    if(!preset)return;
    const items=buildStarterPresetItems(presetId,{deviceMode,showNotchFeatures});
    app.reorderRootItems(items);
    setStatus({text:`Loaded ${preset.name} starter — click Apply & Save to keep it.`,canUndo:true});
    if(switchToStudio)setTab('Studio');
  },[app,deviceMode,showNotchFeatures]);
  const completeWithPreset=useCallback(()=>{
    if(selectedPreset)applyStarterPreset(selectedPreset);
    finishSetup();
  },[selectedPreset,applyStarterPreset,finishSetup]);
  const activeStarterPreset=STARTER_PRESETS.find(item=>item.id===selectedPreset) || STARTER_PRESETS[0];
  const presetPreviews = useMemo(() => (
    Object.fromEntries(STARTER_PRESETS.map(preset => [
      preset.id,
      getStarterPresetPreview(preset.id, { deviceMode, showNotchFeatures }),
    ]))
  ), [deviceMode, showNotchFeatures]);
  useEffect(()=>{
    if(!showTutorial)return undefined;
    const onKey=e=>{
      if(e.key==='Escape'){e.preventDefault();finishSetup();}
      else if(e.key==='ArrowRight'&&tutorialStep<1){e.preventDefault();setTutorialStep(1);}
      else if(e.key==='ArrowLeft'&&tutorialStep>0){e.preventDefault();setTutorialStep(0);}
    };
    window.addEventListener('keydown',onKey);
    return ()=>window.removeEventListener('keydown',onKey);
  },[showTutorial,tutorialStep,finishSetup]);
  const liveNotch = native && showNotchFeatures && simulator && enabled && simulatorPrefs.mode==='notch';
  const surface = previewSurface({native, simulator, mode:simulatorPrefs.mode, deviceMode});
  const physicalTouchBar = surface === 'touchbar';
  const isFloatingBarSurface = surface === 'floating';
  const isNotchSurface = surface === 'notch';
  const runtimeToggleLabel = enabled === null
    ? 'Connecting…'
    : isNotchSurface
      ? (enabled ? 'Notch on' : 'Notch off')
      : isFloatingBarSurface
        ? (enabled ? 'Floating bar on' : 'Floating bar off')
        : (enabled ? 'Touch Bar on' : 'Touch Bar off');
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
            {profile.enabled===false?' (off)':''}{' '}
            <svg className="profile-chevron" width="12" height="12" viewBox="0 0 12 12" fill="none" aria-hidden="true"><path d="M2.75 4.5 6 7.75 9.25 4.5" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round"/></svg>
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
  const statusText = typeof status === 'string' ? status : status?.text || '';
  const statusCanUndo = Boolean(status && typeof status === 'object' && status.canUndo && app.canUndo);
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
          <span/>{runtimeToggleLabel}</button> : <span className="preview-note">Browser preview</span>}
        <button className="primary" disabled={saving || (native&&enabled===null)} onClick={save}><StudioIcon name="save" size={16}/>{saving?'Saving…':'Apply & Save'}</button>
      </div>
    </header>
    {statusText && <div className="studio-feedback" role="status"><span>{statusText}</span>{statusCanUndo && <button type="button" className="studio-feedback-undo" onClick={()=>{app.undo();setStatus('');}}>Undo ⌘Z</button>}<button className="plain" aria-label="Dismiss message" onClick={()=>setStatus('')}>×</button></div>}
    {starPrompt.visible && !showTutorial && !statusText && !workspaceLoadError && !controlStripError && (
      <aside className="star-nudge" aria-label="Support Brim">
        <span aria-hidden="true" className="star-nudge-icon">★</span>
        <span>Enjoying Brim?</span>
        <a href={GITHUB_REPO_URL} onClick={dismissStarPromptForever}>Star on GitHub ↗</a>
        <button type="button" className="plain" onClick={dismissStarPromptLater}>Later</button>
        <button type="button" className="plain" aria-label="Don’t show star prompt again" onClick={dismissStarPromptForever}>Don’t ask</button>
      </aside>
    )}
    {showTutorial && (
      <dialog
        ref={tutorialDialogRef}
        className="tutorial-dialog tutorial-modal tutorial-v2"
        aria-labelledby="tutorial-heading"
        onCancel={e => { e.preventDefault(); finishSetup(); }}
        onClick={e => { if (e.target === e.currentTarget) finishSetup(); }}
        onKeyDown={e => {
          if ((e.key === 'Delete' || e.key === 'Backspace') && !e.target.isContentEditable && !e.target.closest?.('input,textarea,select,[contenteditable]')) {
            e.stopPropagation();
          }
        }}
      >
        <div className="tutorial-dialog-body">
          <div className="tutorial-header">
            <div>
              <h2 id="tutorial-heading">{tutorialStep === 0 ? 'Choose your Mac' : 'Choose a starting bar'}</h2>
              <p>{tutorialStep === 0
                ? 'Pick the layout you want to edit. You can switch anytime in Settings.'
                : 'Choose a starter bar. You can customise or undo it anytime.'}</p>
            </div>
            <button type="button" className="plain" aria-label="Close tutorial" onClick={finishSetup}>×</button>
          </div>

          <nav className="tutorial-stepper" aria-label="Setup steps">
            {['1. Your Mac', '2. Starting bar'].map((label, idx) => (
              <button
                key={label}
                type="button"
                className={'tutorial-tab' + (tutorialStep === idx ? ' is-active' : '')}
                aria-current={tutorialStep === idx ? 'step' : undefined}
                data-active={tutorialStep === idx ? 'true' : 'false'}
                onClick={() => setTutorialStep(idx)}
              >
                {label}
              </button>
            ))}
          </nav>

          {tutorialStep === 0 && (
            <div className="tutorial-pane">
              <div className="device-choice-grid" role="group" aria-label="Choose your Mac">
                <button type="button" className="device-card" aria-pressed={deviceMode === 'notch'} onClick={() => chooseDeviceMode('notch')}>
                  <span className="device-glyph" aria-hidden="true">
                    <svg width="38" height="24" viewBox="0 0 38 24"><rect x="1.5" y="1.5" width="35" height="21" rx="3.5"/><path d="M14 1.5h10v3.8a1.5 1.5 0 0 1-1.5 1.5h-7a1.5 1.5 0 0 1-1.5-1.5v-3.8Z" fill="currentColor" stroke="none"/></svg>
                  </span>
                  <strong>Mac with a Notch</strong>
                  <span>Drop-down beside the camera with quick tools and shelf widgets.</span>
                </button>
                <button type="button" className="device-card" aria-pressed={deviceMode === 'touchbar'} onClick={() => chooseDeviceMode('touchbar')}>
                  <span className="device-glyph" aria-hidden="true">
                    <svg width="38" height="24" viewBox="0 0 38 24"><rect x="1.5" y="7.5" width="35" height="9" rx="2.5"/><path d="M6.5 12h6.5M16.5 12h5.5M25.5 12h5.5"/></svg>
                  </span>
                  <strong>Mac with a Touch Bar</strong>
                  <span>Dedicated Studio for the physical Touch Bar and Control Strip.</span>
                </button>
              </div>
            </div>
          )}

          {tutorialStep === 1 && (
            <div className="tutorial-pane">
              <div className="preset-grid" role="group" aria-label="Starter bar presets">
                {STARTER_PRESETS.map(preset => {
                  const isSelected = activeStarterPreset.id === preset.id;
                  const preview = presetPreviews[preset.id];
                  const tagline = deviceMode === 'touchbar' && preset.touchBarTagline
                    ? preset.touchBarTagline
                    : preset.tagline;
                  return (
                    <button
                      key={preset.id}
                      type="button"
                      className={'preset-card' + (isSelected ? ' is-selected' : '')}
                      aria-pressed={isSelected}
                      onClick={() => setSelectedPreset(preset.id)}
                    >
                      <div className="preset-card-top">
                        <strong>{preset.name}</strong>
                        <span className="group-total">{preview.totalCount} items</span>
                      </div>
                      <p>{tagline}</p>
                      <StarterMiniPreview preview={preview} />
                    </button>
                  );
                })}
              </div>
            </div>
          )}

          <div className="tutorial-actions">
            <a href="https://github.com/Caylum-Hudson/brim/blob/main/FIRST-RUN.md">Guide ↗</a>
            <div className="tutorial-nav-btns">
              {tutorialStep === 0 ? (
                <button type="button" className="primary" onClick={() => setTutorialStep(1)}>Next</button>
              ) : (
                <>
                  <button type="button" onClick={() => setTutorialStep(0)}>Back</button>
                  <button type="button" onClick={finishSetup}>Keep my layout</button>
                  <button type="button" className="primary" onClick={completeWithPreset}>
                    Use {activeStarterPreset.name} &amp; start
                  </button>
                </>
              )}
            </div>
          </div>
        </div>
      </dialog>
    )}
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
          <AppContent layoutTools={layoutTools} onTutorial={openTutorial} liveNotch={liveNotch} surface={surface} physicalTouchBar={physicalTouchBar} deviceMode={deviceMode} showNotchFeatures={showNotchFeatures} onFeedback={setStatus}/>
        </RuntimePermissionsProvider>
      </div>
    </>}
    {tab==='Browse' && <PackBrowser deviceMode={deviceMode} showNotchFeatures={showNotchFeatures} onShowNotchFeatures={()=>setShowNotchFeatures(true)} onOpenSettings={()=>changeTab('Settings')} onApplyPreset={id=>applyStarterPreset(id,{switchToStudio:true})}/>}
    {tab==='Tips' && <TipsPage deviceMode={deviceMode} onNavigate={changeTab} onOpenTutorial={openTutorial}/>}
    {tab==='Settings' && <main className="settings-page">
      <div className="settings-heading"><h1>Settings</h1><small>Brim · v{appMetadata.version}</small></div>
      <section>
        <div className="settings-section-head">
          <h2>Appearance</h2>
          {palette.id !== savedPaletteId && (
            <span className="preview-palette-pill" role="status">Previewing {palette.name}</span>
          )}
        </div>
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
        <label>Liquid Glass<input type="checkbox" role="switch" checked={glass}
          onChange={event=>chooseGlass(event.target.checked)}/></label>
        <label>Motion<select value={settings.motion} onChange={e=>setSettings(current=>({...current,motion:e.target.value}))}><option value="off">Off</option><option value="subtle">Subtle fade</option></select></label>
      </section>
      <section><h2>Edit layout</h2>
        <div className="device-choice-grid settings-device-grid" role="group" aria-label="Edit layout">
          <button type="button" className="device-card" aria-pressed={deviceMode==='notch'} onClick={()=>chooseDeviceMode('notch')}>
            <span className="device-glyph" aria-hidden="true">
              <svg width="34" height="22" viewBox="0 0 34 22"><rect x="1.5" y="1.5" width="31" height="19" rx="3.5"/><path d="M12.5 1.5h9v3.5a1.5 1.5 0 0 1-1.5 1.5h-6a1.5 1.5 0 0 1-1.5-1.5v-3.5Z" fill="currentColor" stroke="none"/></svg>
            </span>
            <strong>Notch</strong>
            <span>Notch &amp; Shelf widgets, wings, and on-screen drop-down.</span>
          </button>
          <button type="button" className="device-card" aria-pressed={deviceMode==='touchbar'} onClick={()=>chooseDeviceMode('touchbar')}>
            <span className="device-glyph" aria-hidden="true">
              <svg width="34" height="22" viewBox="0 0 34 22"><rect x="1.5" y="6.5" width="31" height="9" rx="2.5"/><path d="M6 11h6M15 11h5M23 11h5"/></svg>
            </span>
            <strong>Touch Bar</strong>
            <span>Physical Touch Bar layout and Control Strip.</span>
          </button>
        </div>
        {deviceMode === 'touchbar' && <>
          <label>Show Notch widgets
            <input type="checkbox" role="switch" checked={showNotchFeatures} onChange={e=>setShowNotchFeatures(e.target.checked)}/>
          </label>
          <p>Show Notch widgets and customised wings in Touch Bar mode. Your saved layouts stay available.</p>
        </>}
        {native && (
          <label>Run Brim
            <input type="checkbox" role="switch" checked={enabled===true} disabled={enabled===null||toggling} onChange={toggleTouchBar}/>
          </label>
        )}
      </section>
      {native && (showNotchFeatures || simulator) && <section><h2>Notch &amp; display</h2>
        <label>Enable Notch drop-down
          <input type="checkbox" role="switch" checked={simulator} disabled={simulatorBusy || enabled===null} onChange={e=>toggleSimulator(e.target.checked)}/>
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
              <input type="checkbox" role="switch" checked={simulatorPrefs.hideAfterTap} disabled={simulatorBusy} onChange={e=>updateSimulatorPrefs({hideAfterTap:e.target.checked})}/>
            </label>
            <label>Hide automatically in full-screen apps &amp; games
              <input type="checkbox" role="switch" checked={simulatorPrefs.hideInFullScreen} disabled={simulatorBusy} onChange={e=>updateSimulatorPrefs({hideInFullScreen:e.target.checked})}/>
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
          <input type="checkbox" role="switch" checked={settings.keepControlStrip} disabled={controlStripBusy} onChange={e=>updateControlStrip(e.target.checked)}/>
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
