import WidgetSymbol from '../WidgetSymbol';
import {sessionButton} from '../../utils/launchSession';
import LibrarySearch from './LibrarySearch';
import {library,button,shortcut} from '../../utils/customWidgets';
import {useEffect, useState} from 'react';
import {useDraggable} from '@dnd-kit/core';
import {useApp} from '../../context/AppContext';
import {useRuntimePermissions} from '../../context/useRuntimePermissions';
import {hiddenControlPacks, normalizeControlPackPreferences, visibleControlPacks} from '../../data/controlPacks';
import {isControlSupportedForDevice, isPrimaryLibraryControl} from '../../data/controlCatalog';
import {getControlStatus} from '../../data/controlAvailability';
import './Palette.css';

function DisclosureChevron() {
  return (
    <svg className="disclosure-chevron" width="12" height="12" viewBox="0 0 12 12" fill="none" aria-hidden="true">
      <path d="M4.5 2.5 8 6l-3.5 3.5" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round"/>
    </svg>
  );
}

const COMPACT_LABELS = {
  brightness: 'Brightness',
};

export default function Palette({layoutTools, onTutorial, deviceMode = 'notch', showNotchFeatures = true}) {
  const {addItem} = useApp();
  const [query, setQuery] = useState('');
  const [prefs, setPrefs] = useState(() => {
    try { return normalizeControlPackPreferences(JSON.parse(localStorage.getItem('mtmr-control-packs'))); }
    catch { return normalizeControlPackPreferences(null); }
  });
  useEffect(() => {
    try { localStorage.setItem('mtmr-control-packs', JSON.stringify(prefs)); }
    catch { console.warn('Could not save widget pack preferences.'); }
  }, [prefs]);
  const search = query.trim().toLowerCase();
  const matches = control => [control.key, control.label, control.benefit].some(text => text.toLowerCase().includes(search));
  const filterPackControls = packs => packs.map(pack => {
    const supported = pack.controls.filter(control => isControlSupportedForDevice(control, {deviceMode, showNotchFeatures}));
    return {
      ...pack,
      controls: pack.label.toLowerCase().includes(search) ? supported : supported.filter(matches),
    };
  }).filter(pack => pack.controls.length);
  const [custom] = useState(library);
  const mine = custom.enabled ? custom.widgets.filter(w=>('my widgets '+w.name+' '+shortcut(w)).toLowerCase().includes(search)) : [];
  const sessions = ['Study','Work'].filter(name =>
    (name.toLowerCase()+' mode session focus launch apps websites shortcuts do not disturb battery desktop space').includes(search));
  const allowPack = pack => showNotchFeatures || pack.id !== 'notch';
  const visibleGroups = filterPackControls(visibleControlPacks(prefs).filter(allowPack));
  const groups = visibleGroups.map(pack => ({
    ...pack,
    controls: pack.controls.filter(control => isPrimaryLibraryControl(control, {deviceMode, developerMode: custom.enabled})),
  })).filter(pack => pack.controls.length);
  const legacyControls = visibleGroups.flatMap(pack =>
    pack.controls
      .filter(control => !isPrimaryLibraryControl(control, {deviceMode, developerMode: custom.enabled}))
      .map(control => ({...control, packId: pack.id}))
  );
  const hidden = filterPackControls(hiddenControlPacks(prefs).filter(allowPack));
  const toggle = (field,key) => setPrefs(current => ({...current, [field]: current[field].includes(key)
    ? current[field].filter(id=>id!==key) : [...current[field],key]}));
  const renderGroup = (pack, isHidden=false) => (
    <WidgetGroup key={pack.id} pack={pack} hidden={isHidden} searching={Boolean(search)}
      onHide={()=>toggle('hidden',pack.id)}
      favorites={prefs.favorites} onFavorite={key=>toggle('favorites',key)} onAdd={key=>addItem(key)}/>
  );
  const notch = groups.find(pack=>pack.id==='notch');
  const firstRow = [
    ...sessions.map(name=>({
      key:name==='Study'?'pomodoro':'dock',label:name+' mode',tone:name==='Study'?'teal':'blue',
      benefit:'Launch apps, websites and an optional Apple Shortcut together.',status:'Built in',
      template:sessionButton(name),
    })),
    ...(notch?.controls || []),
  ];
  return <div className="palette">
    <div className="palette-header">
      {layoutTools}
      <LibrarySearch label="Search widgets" query={query} setQuery={setQuery}/>
      {onTutorial && <button type="button" className="plain help-toggle" onClick={onTutorial}
        aria-label="Open quick start tutorial" title="Quick start tutorial">
        <svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><circle cx="12" cy="12" r="10"/><path d="M9 9a3 3 0 1 1 5 2c-1 1-2 1-2 3m0 3v.1"/></svg>
      </button>}
    </div>
    <div className="palette-content">
      {mine.length>0 && <section className="widget-group">
        <div className="group-heading"><strong>My widgets</strong></div>
        <div className="widget-grid">{mine.map(w=><Widget key={w.name} section="custom"
          control={{key:'inputsource',label:w.name,tone:'blue',benefit:shortcut(w),status:'Accessibility required'}}
          template={button(w)} onAdd={()=>addItem('staticButton',button(w))}/>)}</div>
      </section>}
      {firstRow.length>0 && <WidgetGroup pack={{id:'quick',label:notch?'Sessions & notch':'Sessions',controls:firstRow}}
        onHide={notch ? ()=>toggle('hidden',notch.id) : undefined}
        searching={Boolean(search)} favorites={prefs.favorites} onFavorite={key=>toggle('favorites',key)}
        onAdd={(key,template)=>template?addItem('staticButton',template):addItem(key)}/>}
      {groups.filter(pack=>pack!==notch).map(pack=>renderGroup(pack))}
      {legacyControls.length>0 && <details className="more-widgets" key={'legacy-'+Boolean(search)} open={Boolean(search)}>
        <summary><DisclosureChevron/>Hardware &amp; legacy keys <span className="group-total">{legacyControls.length}</span></summary>
        <section className="widget-group" data-pack="legacy">
          <div className="widget-grid">{legacyControls.map(control=>
            <Widget key={control.key} section={control.packId} control={control} favorite={prefs.favorites.includes(control.key)}
              onFavorite={()=>toggle('favorites',control.key)} onAdd={()=>addItem(control.key)}/>)}</div>
        </section>
      </details>}
      {hidden.length>0 && <details className="more-widgets" key={'hidden-'+Boolean(search)} open={Boolean(search)}>
        <summary><DisclosureChevron/>More controls <span className="group-total">{hidden.length}</span></summary>
        {hidden.map(pack=>renderGroup(pack,true))}
      </details>}
      {!sessions.length && !mine.length && !groups.length && !legacyControls.length && !hidden.length && <p role="status" className="empty-state">{search?'No matching widgets. Try another name or check Browse.':'Add a widget pack in Browse to get started.'} {search && <button onClick={()=>setQuery('')}>Clear search</button>}</p>}
    </div>
  </div>;
}

function WidgetGroup({pack, hidden, searching, onHide, favorites, onFavorite, onAdd}) {
  const [expanded,setExpanded] = useState(true);
  const open = expanded || searching;
  const sorted = [...pack.controls].sort((a,b)=>Number(favorites.includes(b.key)&&!b.template)-Number(favorites.includes(a.key)&&!a.template));
  const label = (hidden?'Show ':'Hide ')+(pack.id==='quick'?'Notch & Shelf':pack.label)+' pack';
  return <section className="widget-group" data-pack={pack.id}>
    <div className="group-heading">
      <button type="button" className="plain" onClick={()=>setExpanded(!expanded)} aria-expanded={open} disabled={searching}>
        <DisclosureChevron/>
        {pack.label} <span className="group-total">{pack.controls.length}</span>
      </button>
      <span className="key-ruler" aria-hidden="true"/>
      {onHide && <button type="button" className="plain eye" onClick={onHide} aria-label={label} title={label}>
        <svg width="17" height="17" viewBox="0 0 24 24" aria-hidden="true"><path d="M2 12s3.5-6 10-6 10 6 10 6-3.5 6-10 6S2 12 2 12Z"/><circle cx="12" cy="12" r="3"/>{hidden && <path d="M4 4l16 16"/>}</svg>
      </button>}
    </div>
    {open && <div className="widget-grid">{sorted.map(control=>
      <Widget key={control.key} section={pack.id} control={control} template={control.template} favorite={favorites.includes(control.key)}
        onFavorite={()=>onFavorite(control.key)} onAdd={()=>onAdd(control.key,control.template)}/>)}</div>}
  </section>;
}

function Widget({template,control, section, favorite, onFavorite, onAdd}) {
  const {accessibilityAccess} = useRuntimePermissions();
  const {key,label,benefit,tone} = control;
  const visibleLabel = COMPACT_LABELS[key] || label;
  const {attributes,listeners,setNodeRef,isDragging} = useDraggable({
    id: template?'palette:'+section+':'+label+':'+key:'palette:'+section+':'+key,
    data:{type:'palette-item',elementType:template?'staticButton':key,template,label,iconKey:key},
  });
  const starLabel = favorite ? 'Remove '+label+' from favorites' : 'Add '+label+' to favorites';
  return <article data-tone={tone} className={'widget'+(isDragging?' dragging':'')} title={label+' — '+benefit+' '+getControlStatus(control,accessibilityAccess)}>
    <button type="button" className="widget-face palette-keycap-btn" ref={setNodeRef} {...attributes} {...listeners}
      aria-label={`Add ${label}`} onClick={onAdd}>
      <span className="keycap">
        <WidgetSymbol name={control.template ? (key==='pomodoro'?'study':'work') : key}/>
      </span>
      <span className="key-label">{visibleLabel}</span>
    </button>
    {!template && <button type="button" className={'plain star palette-fav-btn'+(favorite?' starred':'')} onClick={onFavorite} aria-pressed={favorite} aria-label={starLabel} title={starLabel}>
      <svg width="14" height="14" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3l2.8 5.8 6.5.9-4.7 4.6 1.1 6.4-5.7-3-5.7 3 1.1-6.4-4.7-4.6 6.5-.9Z"/></svg>
    </button>}
  </article>;
}
