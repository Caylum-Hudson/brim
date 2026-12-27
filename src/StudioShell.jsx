import {useCallback, useEffect, useEffectEvent, useMemo, useRef, useState} from 'react';
import {AppContent} from './App';
import BrowsePage from './components/Studio/BrowsePage';
import SettingsPage from './components/Studio/SettingsPage';
import TipsPage from './components/Studio/TipsPage';
import WelcomeScreen from './components/Studio/WelcomeScreen';
import StudioIcon from './components/StudioIcon';
import {useApp} from './context/AppContext';
import {RuntimePermissionsProvider} from './context/RuntimePermissions';
import {STARTER_PRESETS, buildStarterPresetItems} from './data/starterPresets';
import {wingOverflowMessage} from './utils/notchDrop';
import {paletteFor, paletteTokens, withPalette} from './utils/themeTokens.js';
import {serializeProfiles, workspaceFingerprint} from './utils/workspaceChanges.js';
import {workspaceImportError} from './utils/workspaceValidation';
import {dockFilterError} from './utils/appFilter.js';
import {createGlassLink, storedGlass} from './utils/glass.js';
import {
  DEVICE_MODE_KEY, NOTCH_FEATURES_KEY, parseDeviceModeState, previewSurface, selectDeviceMode,
} from './utils/deviceMode.js';
import {FIRST_LOOK_KEY, confirmFirstLook, startFirstLook, startingWorkspace, wantsLookStep} from './utils/firstLook.js';
import {knownLook,withoutLook} from './data/looks.js';
import {parseJSON} from './utils/jsonGenerator.js';
import {BROKEN_LINK, leftOutNote, mergeWebsiteNotch, readWebsiteNotch} from './utils/websiteNotch.js';
import {
  GITHUB_REPO_URL, STAR_PROMPT_KEY, completeStarPrompt, parseStarPromptState, recordStarPromptSave, shouldShowStarPrompt, snoozeStarPrompt,
} from './utils/starPrompt.js';
import appMetadata from '../package.json';
import './StudioShell.css';
import './StudioPages.css';
import './StudioTheme.css';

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
const sendGlass = glassAmount => api('simulator',{glassAmount});
function download(name, data) {
  const url = URL.createObjectURL(new Blob([JSON.stringify(data,null,2)],{type:'application/json'}));
  const a = document.createElement('a'); a.href=url; a.download=name; a.click(); setTimeout(()=>URL.revokeObjectURL(url),1000);
}
const TABS = ['Studio','Browse','Tips','Settings'];
const bridge = window.webkit?.messageHandlers?.brimNotch;
const defaults = {motion:'subtle',keepControlStrip:false,previewScalePercent:100};
export default function StudioShell() {
  const app = useApp();
  const {restoreWorkspace,applySavedCities}=app;
  const [tab,setTab] = useState(() => TABS.find(name => '#'+name === location.hash) || 'Studio');
  const [settings,setSettings] = useState(()=> {try{return withPalette(withoutLook({...defaults,...JSON.parse(readPreference('studio-settings'))}));}catch{return withPalette(defaults);}});
  const [savedPaletteId,setSavedPaletteId] = useState(()=>paletteFor(settings).id);
  const [status,setStatus] = useState('');
  const [saving,setSaving] = useState(false);
  const [baseline,setBaseline] = useState(null);
  const [baselinePending,setBaselinePending] = useState(!native);
  const [workspaceLoadError,setWorkspaceLoadError] = useState('');
  const [workspaceReplacementPrepared,setWorkspaceReplacementPrepared] = useState(false);
  const [active,setActive] = useState('default');
  const [simulator,setSimulator] = useState(false);
  const [simulatorPrefs,setSimulatorPrefs] = useState({notchLook:'dials',mode:'notch',notchStyle:'auto',trigger:'hover',hotkey:'optionShiftT',hideAfterTap:false,hideInFullScreen:false});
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
  // The last city chosen on the notch that this copy of the layout includes.
  const nativeRevisionRef=useRef(0);
  const editedRef=useRef(false);
  // A notch from the website, being asked about. Nothing is saved until the answer is Use It.
  const [websiteLink,setWebsiteLink]=useState(null);
  const [websiteNote,setWebsiteNote]=useState('');
  const [websiteBusy,setWebsiteBusy]=useState(false);
  const [websiteUndo,setWebsiteUndo]=useState(null);
  const websiteUsedRef=useRef(false);
  // An imported backup's look, shown on the notch and saved by Apply.
  const [heldLook,setHeldLook]=useState(null);
  // Whether to ask for a notch look. Read before anything here is saved: see firstLook.js.
  const [firstLook,setFirstLook]=useState(()=>native ? startFirstLook(readPreference) : 'no');
  const newLookRef=useRef('dials');
  useEffect(()=>{if(native)writePreference(FIRST_LOOK_KEY,firstLook);},[firstLook]);
  const [glass,setGlass]=useState(()=>({amount:storedGlass(),system:0}));
  const [glassLink]=useState(()=>createGlassLink(sendGlass,setGlass,setStatus));
  useEffect(()=>{
    if(!status) return;
    const delay = typeof status === 'object' && status.canUndo ? 6500 : 5000;
    const timer=setTimeout(()=>setStatus(''),delay);
    return ()=>clearTimeout(timer);
  },[status]);
  // An Undo message is about the latest edit, so drop it once there is a newer one.
  const undoItemsRef=useRef(null);
  useEffect(()=>{undoItemsRef.current=app.rootItems;},[status]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(()=>{
    if(undoItemsRef.current!==app.rootItems) setStatus(current => (current?.canUndo ? '' : current));
  },[app.profileId,app.rootItems]);
  useEffect(()=>{writePreference('studio-settings',JSON.stringify(settings));},[settings]);
  useEffect(()=>{
    if(!native)return;
    const refreshStudio=()=>{
      if(studioRequestRef.current)return studioRequestRef.current;
      const includeWorkspace=!studioWorkspaceFetchedRef.current;
      const request=api(includeWorkspace?'studio':'studio?statusOnly=1').then(r=>{
        if (includeWorkspace) {
          newLookRef.current = r.firstLook?.look ?? 'dials';
          setFirstLook(state => confirmFirstLook(state, r.firstLook));
          const hasStoredWorkspace = r.workspace && Object.keys(r.workspace).some(key => key !== 'settings');
          const validationError = hasStoredWorkspace ? workspaceImportError(r.workspace) : null;
          const loadError = r.workspaceLoadError || validationError || '';
          setWorkspaceLoadError(loadError);
          if (!loadError) {
            if (r.workspace?.profiles) {
              restoreWorkspace(r.workspace);
              setBaselinePending(true);
            } else if (r.startingItems) {
              // Shown as the notch shows it, and not as an edit: nothing is saved yet.
              restoreWorkspace(startingWorkspace(r.startingItems));
            }
            // The Mac owns the applied palette. Discard a cached preview on reopen.
            const saved = r.workspace?.settings ?? {};
            const resolvedPalette = paletteFor(saved);
            setSettings(current => withPalette({...current,...saved}, resolvedPalette));
            setSavedPaletteId(resolvedPalette.id);
          }
          studioWorkspaceFetchedRef.current = true;
          nativeRevisionRef.current = r.nativeRevision || 0;
        }
        const cities = (r.weatherCities || []).filter(change => change.revision > nativeRevisionRef.current);
        if (cities.length) {
          nativeRevisionRef.current = r.nativeRevision;
          applySavedCities(cities);
          // With nothing else waiting for Apply, the editor still matches the Mac.
          if (!editedRef.current) setBaselinePending(true);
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
              notchLook: r.notchLook || 'dials',
              notchStyle: r.simulatorNotchStyle || 'auto',
              trigger: r.simulatorTrigger || 'hover',
              hotkey: r.simulatorHotkey || 'optionShiftT',
              hideAfterTap: Boolean(r.simulatorHideAfterTap),
              hideInFullScreen: Boolean(r.simulatorHideInFullScreen),
            }));
          }
        }
        glassLink.adopt(r);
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
  },[restoreWorkspace,applySavedCities,glassLink]);
  const run=async fn=>{try{await fn();}catch(e){setStatus(e.message);}};
  const profile=app.profiles[app.profileId];
  const serializedProfiles = useMemo(()=>serializeProfiles(app.profiles),[app.profiles]);
  const workspace=()=>({version:1,profiles:serializedProfiles,settings});
  // What Apply would write, against what the Mac last loaded or saved.
  const fingerprint = useMemo(()=>workspaceFingerprint(serializedProfiles,settings),[serializedProfiles,settings]);
  if (baselinePending) {
    setBaselinePending(false);
    setBaseline(fingerprint);
  }
  // With nothing saved yet there is nothing to compare, so saving stays available.
  const edited = (baseline===null ? app.isDirty : fingerprint!==baseline) || Boolean(heldLook && heldLook!==simulatorPrefs.notchLook);
  // Undo for a website notch goes at the next edit.
  if (websiteUndo && !baselinePending && edited) setWebsiteUndo(null);
  const canSave = !saving && !(native&&enabled===null) && (edited || baseline===null);
  useEffect(()=>{editedRef.current=edited;},[edited]);
  const save=async()=>{
    // Nothing of the person's own is saved while a website notch is being asked about.
    if(saving || websiteLink || (native && !studioWorkspaceFetchedRef.current)) return false;
    if(!native){
      setBaseline(fingerprint);
      setStatus('Saved in this browser. Open Brim on your Mac to use it.');
      return true;
    }
    if(!edited && baseline!==null) return true;
    if(workspaceLoadError && !workspaceReplacementPrepared &&
      !window.confirm('The saved workspace could not be loaded. The original file will be preserved as an unreadable backup. Save this editor workspace over it? Import a backup first if you want to restore an earlier layout.')) return false;
    setSaving(true);
    try {
      const data = workspace();
      const problem = workspaceImportError(data) || dockFilterError(data);
      if (problem) throw new Error(problem);
      const items = data.profiles[app.profileId]?.items;
      // Only Classic's sides can be too wide. While Studio holds the notch it already says so.
      if (liveNotch && (heldLook??simulatorPrefs.notchLook)==='classic' && tab!=='Studio' && bridge && items?.some(item=>item.notchZone)) {
        const fit = await bridge.postMessage({action:'preview',items,persistent:holdsNotch});
        const warning = fit?.shown ? wingOverflowMessage(fit.overflow) : 'Brim couldn’t check the notch width.';
        if (warning && !window.confirm(warning+' Apply this layout anyway?')) return false;
      }
      const result=await api('studio',{workspace:data,replaceUnreadable:Boolean(workspaceLoadError),nativeRevision:nativeRevisionRef.current});
      setBaseline(workspaceFingerprint(data.profiles,data.settings));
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
      if(heldLook){
        await updateSimulatorPrefs({notchLook:heldLook});
        setHeldLook(null);
      }
      setStatus(result.enabled?'Applied':'Saved. Turn Brim on to use it.');
      return true;
    } catch(e) {
      setStatus(e.message);
      return false;
    } finally { setSaving(false); }
  };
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
      setStatus(effective?'Control Strip kept at the right edge':'Control Strip removed');
    }catch(error){
      setSettings(s=>({...s,keepControlStrip:previous}));setControlStripError(error.message);
    }finally{controlStripBusyRef.current=false;setControlStripBusy(false);}
  },[settings.keepControlStrip]);
  const updatePreviewScalePercent = useCallback(value=>setSettings(current=>({...current,previewScalePercent:value})),[]);
  const recheckAccessibility=()=>{refreshStudioRef.current?.().catch(e=>setControlStripError(e.message));};
  const setRunning=value=>run(async()=>{
    setToggling(true);
    try {
      const result=await api('touchbar',{enabled:value});
      setEnabled(result.enabled);
      const name = !simulator ? 'Touch Bar' : simulatorPrefs.mode==='notch' ? 'Notch' : 'Floating bar';
      setStatus(result.enabled ? `${name} on` : !simulator ? 'Touch Bar off. Apple’s controls are back.' : `${name} off`);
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
          notchLook: result.notchLook || 'dials',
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
    if(simulatorBusyRef.current || enabled===null) return null;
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
      return result;
    }catch(error){
      setSimulator(previous);
      setStatus(error.message);
      return null;
    }finally{
      simulatorBusyRef.current=false;
      setSimulatorBusy(false);
    }
  },[enabled,simulator]);
  // One switch for the notch: on means Brim is running and drawing it.
  const notchOn = Boolean(simulator && enabled);
  const setNotchOn=async value=>{
    if (deviceMode==='touchbar') { await toggleSimulator(value); return; }
    if (!value) { await setRunning(false); return; }
    const result = simulator ? {enabled} : await toggleSimulator(true);
    if (result && !result.enabled) await setRunning(true);
  };
  const isTextField = element => Boolean(element?.isContentEditable || element?.closest?.('input,select,textarea,[contenteditable]'));
  const undoOrRedo = redo => {
    if (redo) return app.redo();
    app.undo();
    setStatus(current => (current?.canUndo ? '' : current));
  };
  const onKey = useEffectEvent(e => {
      if(showTutorial || document.querySelector('dialog[open]')) return;
      if(!(e.metaKey || e.ctrlKey)) return;
      if(e.key.toLowerCase()==='s'){e.preventDefault();save();}
      if(e.key.toLowerCase()==='f' && tab!=='Studio' && !e.shiftKey && !e.altKey){
        e.preventDefault();
        changeTab('Studio');
        setTimeout(()=>document.querySelector('.widget-search input')?.focus(),60);
      }
      if(e.key.toLowerCase()==='z' && tab==='Studio' && !isTextField(e.target)){
        e.preventDefault();
        undoOrRedo(e.shiftKey);
      }
  });
  useEffect(()=>{
    window.addEventListener('keydown',onKey);
    return ()=>window.removeEventListener('keydown',onKey);
  },[]);
  // The Mac's menu bar and close prompt call these.
  const saveFromMac = useEffectEvent(()=>save());
  const showTabFromMac = useEffectEvent(name=>{if(TABS.includes(name)&&!document.querySelector('dialog[open]'))changeTab(name);});
  const undoFromMac = useEffectEvent(redo=>{
    if (isTextField(document.activeElement)) document.execCommand(redo?'redo':'undo');
    else if (tab==='Studio' && !document.querySelector('dialog[open]')) undoOrRedo(redo);
  });
  useEffect(()=>{
    window.__brimSave=()=>saveFromMac();
    window.__brimShowTab=name=>showTabFromMac(name);
    window.__brimUndo=redo=>undoFromMac(redo);
    return ()=>{delete window.__brimSave;delete window.__brimShowTab;delete window.__brimUndo;};
  },[]);
  useEffect(()=>{
    bridge?.postMessage({action:'unsaved',edited,canSave}).catch(()=>{});
  },[edited,canSave]);
  const dragWindow = e => {
    if (e.button!==0 || e.target.closest('button,a,input')) return;
    bridge?.postMessage({action:'titleBar',double:e.detail===2}).catch(()=>{});
  };
  // Every app layout wears its app's icon.
  const [layoutIcons,setLayoutIcons]=useState({});
  const bundles=JSON.stringify(Object.entries(app.profiles).filter(([,entry])=>entry.bundleId).map(([id,entry])=>[id,entry.bundleId]));
  useEffect(()=>{
    if(!native)return;
    let stale=false;
    Promise.all(JSON.parse(bundles).map(([id,bundle])=>api('profile-icon?bundleId='+encodeURIComponent(bundle)).then(r=>[id,r.iconData],()=>null)))
      .then(found=>{if(!stale)setLayoutIcons(Object.fromEntries(found.filter(entry=>entry?.[1])));});
    return ()=>{stale=true;};
  },[bundles]);
  const addProfile=()=>run(async()=>{
    const choice=await api('choose?kind=app',{});
    if(choice.cancelled)return;
    if(!choice.bundleId)throw Error('Choose an installed Mac app.');
    app.addProfile({...choice, id:crypto.randomUUID()});
    setStatus('Layout added. Choose Apply to start using it.');
  });
  const addNativeBarApp=()=>run(async()=>{
    const choice=await api('choose?kind=app',{});
    if(choice.cancelled)return;
    if(!choice.bundleId)throw Error('Choose an installed Mac app.');
    const result=await api('native-bar-apps',{action:'add',bundleId:choice.bundleId});
    setNativeBarApps(Array.isArray(result.nativeBarApps)?result.nativeBarApps:[]);
    setStatus(`${choice.name || choice.bundleId} keeps its own Touch Bar.`);
  });
  const removeNativeBarApp=bundleId=>run(async()=>{
    const result=await api('native-bar-apps',{action:'remove',bundleId});
    setNativeBarApps(Array.isArray(result.nativeBarApps)?result.nativeBarApps:[]);
    setStatus('Brim shows your layout in that app again.');
  });
  const enableProfile=nextEnabled=>{
    if (nextEnabled) {
      const bundleId = typeof profile.bundleId === 'string' ? profile.bundleId.trim() : '';
      if (!bundleId) { setStatus('This layout isn’t linked to an app.'); return; }
      const conflict = Object.entries(app.profiles).find(([otherId, other]) =>
        otherId !== 'default' && otherId !== app.profileId && other.enabled !== false &&
        typeof other.bundleId === 'string' && other.bundleId.trim() === bundleId);
      if (conflict) { setStatus(`Turn off the other layout for ${conflict[1].name || bundleId} first.`); return; }
    }
    app.setProfiles({...app.profiles,[app.profileId]:{...profile,enabled:nextEnabled}});
  };
  const removeProfile=()=>{
    if(app.profileId==='default') return;
    if(!confirm('Delete the layout for '+profile.name+'? This also removes any archived pages in that layout.')) return;
    const next={...app.profiles};
    delete next[app.profileId];
    app.switchProfile('default');
    app.setProfiles(next);
  };
  const exportWorkspace=()=>run(async()=>{
    const data=workspace();
    const problem=workspaceImportError(data);
    if(problem) throw new Error(problem);
    if(!native) return download('Brim.json',data);
    data.settings={...data.settings,notchLook:heldLook??simulatorPrefs.notchLook};
    const result=await api('export-workspace',data);
    if(!result.cancelled)setStatus('Backup exported.');
  });
  const importWorkspace=event=>run(async()=>{
    const file=event.target.files[0];
    event.target.value='';
    if(!file)return;
    const data=JSON.parse(await file.text());
    const error=workspaceImportError(data);
    if(error)throw Error(error);
    if(!confirm('Replace your current layouts with this backup? Nothing changes on your Mac until you choose Apply.'))return;
    app.restoreWorkspace(data);
    setBaseline(current=>current ?? '');
    if(data.settings) {
      const imported = withPalette(withoutLook({...defaults,...data.settings,keepControlStrip:settings.keepControlStrip}));
      setSettings(imported);
      previewPalette(imported.palette);
    }
    if(native) setHeldLook(knownLook(data.settings?.notchLook));
    setWorkspaceReplacementPrepared(true);
    setTab('Studio');
    setStatus('Backup imported. Choose Apply to start using it.');
  });
  // A starter setup being tried in Browse. It never touches the layout until it is used.
  const [trial,setTrial]=useState(null);
  const changeTab=next=>{setTab(next);setTrial(null);};
  const palette = paletteFor(settings);
  const tokens = paletteTokens(palette);
  function previewPalette(id, reveal = false) {
    if (bridge) bridge.postMessage({action:'palette', id, reveal}).then(ok => {
      if (!ok) setStatus('Couldn’t preview this palette on the notch.');
    }).catch(()=>setStatus('Couldn’t preview this palette on the notch.'));
  }
  // Device preference: loading an older workspace must not reset the setup choice.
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
    setTrial(null);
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
  const [choosingLook,setChoosingLook]=useState(false);
  const [tutorialOpen,setTutorialOpen]=useState(false);
  const [accessLater,setAccessLater]=useState(false);
  const [wingsOpen,setWingsOpen]=useState(true);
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
  // A new user's look is saved, never left to the default that people updating are on.
  const saveNewLook=()=>updateSimulatorPrefs({notchLook:newLookRef.current});
  const closeWelcome=()=>{
    if(firstLook==='ask'){
      // Leaving the first question skips the look step.
      if(!choosingLook) saveNewLook();
      setFirstLook('done');
    }
    setChoosingLook(false);
    writePreference('studio-welcome-seen','1');
    setFirstRun(false);
    setTutorialOpen(false);
  };
  const tryPreset=id=>{
    const preset=STARTER_PRESETS.find(item=>item.id===id);
    setTrial({id,name:preset.name,items:buildStarterPresetItems(id,{deviceMode,showNotchFeatures})});
  };
  const usePresetOnTrial=()=>{
    app.reorderRootItems(trial.items);
    setStatus({text:`${trial.name} is in ${app.profileId==='default'?'your Default layout':profile.name}. Choose Apply to keep it.`,canUndo:true});
    changeTab('Studio');
  };
  const liveNotch = native && showNotchFeatures && notchOn && simulatorPrefs.mode==='notch';
  const surface = previewSurface({native, simulator, mode:simulatorPrefs.mode, deviceMode});
  const onNotch = surface==='notch';
  // The real notch stays open on every page, so changes in Settings show as they are made.
  // It also opens for the look step, to show what is picked there.
  const holdsNotch = liveNotch && (!(firstRun && showTutorial) || choosingLook || Boolean(websiteLink));
  useEffect(()=>{
    if (!bridge) return undefined;
    bridge.postMessage({action:'studioActive', active:holdsNotch}).catch(()=>{});
    return () => {
      if (holdsNotch) bridge.postMessage({action:'studioActive', active:false}).catch(()=>{});
    };
  },[holdsNotch,liveNotch]);
  // What is being tried on the notch: the Mac draws it without saving it.
  const trialLook = websiteLink?.look ?? heldLook;
  const trialPalette = websiteLink?.palette ?? null;
  const shownLook = trialLook ?? simulatorPrefs.notchLook;
  const triedRef = useRef({look:false,palette:false});
  const restorePalette = useEffectEvent(()=>previewPalette(palette.id));
  useEffect(()=>{
    const tried = triedRef.current;
    if(!bridge || !(trialLook || trialPalette || tried.look || tried.palette)) return;
    triedRef.current = {look:Boolean(trialLook),palette:Boolean(trialPalette)};
    bridge.postMessage({action:'trial',look:trialLook,palette:trialPalette}).catch(()=>{});
    if(tried.palette && !trialPalette) restorePalette();
  },[trialLook,trialPalette]);
  const linkTrial = useMemo(()=>websiteLink && {id:'website', name:'Website notch', stills:true,
    items:parseJSON(JSON.stringify(websiteLink.profiles.default.items)).items},[websiteLink]);
  const receiveWebsiteNotch = useEffectEvent(({link,tooLong})=>{
    if(!link && !tooLong) return;
    const result = tooLong ? {error:BROKEN_LINK} : readWebsiteNotch(link);
    // A saved layout that can't be read is never offered to be replaced.
    const problem = result.error || (workspaceLoadError && `${workspaceLoadError} Import a backup in Settings before saving.`);
    const inWelcome = firstRun || tutorialOpen;
    setWebsiteLink(problem ? null : result);
    setWebsiteNote(inWelcome && problem ? problem : '');
    if(!inWelcome && result.error) setStatus(result.error);
  });
  // The Mac keeps the link until it is asked for.
  const askForWebsiteNotch = useEffectEvent(()=>{
    if(native && enabled!==null) api('website-notch',{}).then(receiveWebsiteNotch,()=>{});
  });
  const ready = enabled!==null;
  useEffect(()=>{
    window.__brimWebsiteNotch=()=>askForWebsiteNotch();
    return ()=>{delete window.__brimWebsiteNotch;};
  },[]);
  useEffect(()=>{ if(ready) askForWebsiteNotch(); },[ready]);
  const answerWebsiteNotch = async choice => {
    const link = websiteLink;
    setWebsiteBusy(true);
    setWebsiteNote('');
    try {
      const before = await api('studio');
      const saved = before.workspace?.profiles ? before.workspace : null;
      const problem = before.workspaceLoadError || (saved && workspaceImportError(saved));
      if(problem) throw new Error(problem);
      const old = saved ?? workspace();
      const kept = withoutLook(old.settings);
      const data = {version:1, profiles:mergeWebsiteNotch(old.profiles,link.profiles),
        settings:link.palette ? withPalette(kept,paletteFor(link)) : kept};
      const invalid = workspaceImportError(data) || dockFilterError(data);
      if(invalid) throw new Error(invalid);
      const result = await api('studio',{workspace:data,replaceUnreadable:false,nativeRevision:before.nativeRevision||0});
      // Saved. Only now does anything else change.
      websiteUsedRef.current = true;
      const next = result.workspace ?? data;
      if(link.look) await updateSimulatorPrefs({notchLook:link.look});
      else if(firstRun && firstLook==='ask' && !choosingLook) await saveNewLook();
      if(firstRun){
        chooseDeviceMode(choice);
        await api('first-layout',{device:choice}).catch(()=>{});
        setFirstLook(state=>state==='ask'?'done':state);
      }
      const undo = firstRun && !saved ? null : {workspace:old, revision:before.nativeRevision||0, look:before.notchLook,
        profiles:app.profiles, profileId:app.profileId, settings, savedPaletteId, baseline, heldLook};
      restoreWorkspace(next);
      setBaselinePending(true);
      setSettings(current=>withPalette({...current,...next.settings},paletteFor(next.settings)));
      setSavedPaletteId(paletteFor(next.settings).id);
      setHeldLook(null);
      setWorkspaceReplacementPrepared(false);
      setWebsiteLink(current=>current===link?null:current);
      setStatus('');
      setWebsiteUndo(undo);
      closeWelcomeAfterWebsite();
    } catch(error) {
      setWebsiteNote(error.message);
    } finally { setWebsiteBusy(false); }
  };
  const closeWelcomeAfterWebsite=()=>{
    setChoosingLook(false);
    writePreference('studio-welcome-seen','1');
    setFirstRun(false);
    setTutorialOpen(false);
    changeTab('Studio');
  };
  const undoWebsiteNotch=()=>run(async()=>{
    const undo=websiteUndo;
    await api('studio',{workspace:undo.workspace,replaceUnreadable:false,nativeRevision:undo.revision});
    await updateSimulatorPrefs({notchLook:undo.look});
    app.restoreProfiles(undo.profiles,undo.profileId);
    setSettings(undo.settings);
    setSavedPaletteId(undo.savedPaletteId);
    setBaseline(undo.baseline);
    setHeldLook(undo.heldLook);
    previewPalette(paletteFor(undo.settings).id);
    setWebsiteUndo(null);
  });
  const isOff = native && enabled!==null && (onNotch ? !notchOn : !enabled);
  const turnOn = <button type="button" className="turn-on" disabled={toggling||simulatorBusy} onClick={()=>onNotch?setNotchOn(true):setRunning(true)}>Turn On</button>;
  const statusText = typeof status === 'string' ? status : status?.text || '';
  const statusCanUndo = Boolean(status && typeof status === 'object' && status.canUndo && app.canUndo);
  const header = <>
    {isOff && !(onNotch && tab==='Studio') && <span className="off-note">{onNotch?'Notch':surface==='floating'?'Bar':'Touch Bar'} off{turnOn}</span>}
    <button type="button" className={canSave?'primary':'quiet'} disabled={!canSave} title={canSave?'Apply ⌘S':undefined} onClick={save}>{saving?'Saving…':canSave?'Apply':'Saved'}</button>
  </>;
  return <div className="studio-shell" data-light={palette.id==='daybreak'} data-motion={settings.motion} data-tab={tab}
    data-palette={palette.id} style={{...tokens,colorScheme:palette.id==='daybreak'?'light':'dark','--tint':glass.amount??glass.system}}>
    <RuntimePermissionsProvider accessibilityAccess={keyboardAccess} eventPostingAllowed={eventPostingAllowed}
      native={native} keepControlStrip={settings.keepControlStrip===true} updateKeepControlStrip={updateControlStrip}
      controlStripBusy={controlStripBusy} layoutCapacity={layoutCapacity} systemMonitorPreviews={systemMonitorPreviews}
      activeStudioGroupPath={activeStudioGroupPath} activeRuntimeProfile={active} activeRuntimeEnabled={enabled===true}
      previewScalePercent={settings.previewScalePercent ?? 100} updatePreviewScalePercent={updatePreviewScalePercent}>
      <AppContent tab={tab} tabs={TABS} onTab={changeTab} header={header} headerProps={{onMouseDown:dragWindow}}
        notchOff={isOff && onNotch ? <>Your notch is off, so there is nowhere to drag widgets yet.{turnOn}</> : null}
        trial={linkTrial || trial} look={shownLook} liveNotch={liveNotch} surface={surface} physicalTouchBar={surface==='touchbar'}
        deviceMode={deviceMode} showNotchFeatures={showNotchFeatures} onFeedback={setStatus}
        layouts={{icons:layoutIcons, activeProfile:native&&enabled?active:null, onAdd:addProfile, onEnable:enableProfile, onRemove:removeProfile,
          wings:{available:showNotchFeatures, open:wingsOpen, setOpen:setWingsOpen}}}>
        {workspaceLoadError && <div className="notice" role="alert">{workspaceLoadError} Import a backup in Settings before saving.</div>}
        {controlStripError && <div className="notice" role="alert">{controlStripError}</div>}
        {!firstRun && native && keyboardAccess===false && tab==='Studio' && !accessLater && <div className="notice" role="status">
          Buttons that press keys need Accessibility access.
          <button type="button" className="quiet" onClick={()=>changeTab('Settings')}>Review Access</button>
          <button type="button" className="quiet icon-button" aria-label="Not now" onClick={()=>setAccessLater(true)}><StudioIcon name="close" size={14}/></button>
        </div>}
        {tab==='Browse' && <BrowsePage deviceMode={deviceMode} showNotchFeatures={showNotchFeatures} look={shownLook}
          trialId={trial?.id} onTry={tryPreset} onKeep={()=>setTrial(null)} onUse={usePresetOnTrial} onShowNotchFeatures={()=>setShowNotchFeatures(true)}/>}
        {tab==='Tips' && <TipsPage deviceMode={deviceMode} look={shownLook} onNavigate={changeTab} onReplay={()=>setTutorialOpen(true)}/>}
        {tab==='Settings' && <SettingsPage version={appMetadata.version} native={native}
          palette={palette} savedPaletteId={savedPaletteId} onPalette={option=>{
            setSettings(current=>withPalette(current,option));
            previewPalette(option.id, true);
          }}
          glass={glass} onGlass={glassLink.choose} motion={settings.motion} onMotion={motion=>setSettings(current=>({...current,motion}))}
          notchOn={deviceMode==='touchbar'?simulator:notchOn} onNotch={setNotchOn} busy={simulatorBusy||toggling} ready={enabled!==null}
          prefs={{...simulatorPrefs,notchLook:shownLook}} onPrefs={patch=>{
            // A look picked here wins over one held for an import, and is an edit of its own.
            if(patch.notchLook){ setHeldLook(null); setWebsiteUndo(null); }
            updateSimulatorPrefs(patch);
          }} deviceMode={deviceMode} onDevice={chooseDeviceMode}
          enabled={enabled===true} onEnabled={setRunning} showNotchFeatures={showNotchFeatures} onShowNotchFeatures={setShowNotchFeatures}
          keepControlStrip={settings.keepControlStrip===true} controlStripBusy={controlStripBusy} onControlStrip={updateControlStrip}
          onControlStripSettings={()=>run(()=>api('control-strip-settings',{}))}
          nativeBarApps={nativeBarApps} onAddNativeApp={addNativeBarApp} onRemoveNativeApp={removeNativeBarApp}
          keyboardAccess={keyboardAccess} eventPostingAllowed={eventPostingAllowed}
          onReviewAccess={()=>run(()=>api('keyboard-permission',{}))} onRecheckAccess={recheckAccessibility}
          onExport={exportWorkspace} onImport={importWorkspace}/>}
      </AppContent>
    </RuntimePermissionsProvider>
    {statusText && <div className="studio-feedback glass" role="status"><span>{statusText}</span>
      {statusCanUndo && <button type="button" className="link" onClick={()=>{app.undo();setStatus('');}}>Undo</button>}
      <button type="button" className="quiet icon-button" aria-label="Dismiss message" onClick={()=>setStatus('')}><StudioIcon name="close" size={14}/></button></div>}
    {websiteUndo && !statusText && <div className="studio-feedback glass" role="status"><span>Your website notch is in use.</span>
      <button type="button" className="link" onClick={undoWebsiteNotch}>Undo</button>
      <button type="button" className="quiet icon-button" aria-label="Dismiss message" onClick={()=>setWebsiteUndo(null)}><StudioIcon name="close" size={14}/></button></div>}
    {starPrompt.visible && !showTutorial && !websiteLink && !websiteUndo && !statusText && !workspaceLoadError && !controlStripError && (
      <aside className="studio-feedback glass star-nudge" aria-label="Support Brim">
        <span>Enjoying Brim?</span>
        <a href={GITHUB_REPO_URL} onClick={dismissStarPromptForever}>Star on GitHub ↗</a>
        <button type="button" className="link" onClick={dismissStarPromptLater}>Later</button>
        <button type="button" className="link" aria-label="Don’t show star prompt again" onClick={dismissStarPromptForever}>Don’t Ask</button>
      </aside>
    )}
    {(showTutorial || websiteLink) && <WelcomeScreen deviceMode={deviceMode} look={shownLook} note={websiteNote}
      offerWebsite={firstRun && !tutorialOpen} question={websiteLink && {link:websiteLink, showing:liveNotch, setUp:!firstRun || baseline!==null,
        waiting:edited && baseline!==null, leftOut:leftOutNote(websiteLink.leftOut), busy:websiteBusy,
        onUse:answerWebsiteNotch, onNotNow:()=>{setWebsiteLink(null);setWebsiteNote('');}}}
      onClose={()=>{setWebsiteNote('');closeWelcome();}} onContinue={choice=>{
      setWebsiteNote('');
      const changes = choice!==deviceMode || firstRun;
      if (changes) chooseDeviceMode(choice);
      // Someone new starts on the layout for the Mac they say they have.
      if (native && firstRun) api('first-layout', {device:choice}).then(r => {
        if (r.startingItems && !editedRef.current && !websiteUsedRef.current) restoreWorkspace(startingWorkspace(r.startingItems));
      }).catch(() => {});
      if (wantsLookStep(firstLook, changes ? selectDeviceMode(choice).showNotchFeatures : showNotchFeatures)) {
        saveNewLook();
        setChoosingLook(true);
        return;
      }
      closeWelcome();
      changeTab('Studio');
    }} choosingLook={choosingLook} onLook={notchLook=>updateSimulatorPrefs({notchLook})} onDone={()=>{
      closeWelcome();
      changeTab('Studio');
    }}/>}
  </div>;
}
