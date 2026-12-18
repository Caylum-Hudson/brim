import {sessionButton} from '../../utils/launchSession';
import LibrarySearch from './LibrarySearch';
import {library,button,shortcut} from '../../utils/customWidgets';
import {useEffect, useState} from 'react';
import {useDraggable} from '@dnd-kit/core';
import {useApp} from '../../context/AppContext';
import {useRuntimePermissions} from '../../context/useRuntimePermissions';
import {controlPacks, hiddenControlPacks, normalizeControlPackPreferences, visibleControlPacks} from '../../data/controlPacks';
import {getControlStatus} from '../../data/controlAvailability';
import ControlIcon from '../ControlIcon/ControlIcon';
import './Palette.css';

export default function Palette() {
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
  const filter = packs => packs.map(pack => ({
    ...pack, controls: pack.label.toLowerCase().includes(search) ? pack.controls : pack.controls.filter(matches),
  })).filter(pack => pack.controls.length);
  const [custom] = useState(library);
  const mine = custom.enabled ? custom.widgets.filter(w=>('my widgets '+w.name+' '+shortcut(w)).toLowerCase().includes(search)) : [];
  const sessions = ['Study','Work'].filter(name =>
    (name.toLowerCase()+' mode session focus launch apps websites shortcuts do not disturb battery desktop space').includes(search));
  const groups = filter(visibleControlPacks(prefs));
  const hidden = filter(hiddenControlPacks(prefs));
  const favorites = controlPacks.filter(pack => prefs.installed.includes(pack.id)).flatMap(pack => pack.controls).filter(c => prefs.favorites.includes(c.key));
  const toggle = (field,key) => setPrefs(current => ({...current, [field]: current[field].includes(key)
    ? current[field].filter(id=>id!==key) : [...current[field],key]}));
  const renderGroup = (pack, isHidden=false) => (
    <WidgetGroup key={pack.id} pack={pack} hidden={isHidden} searching={Boolean(search)}
      onHide={pack.id==='favorites' ? null : ()=>toggle('hidden',pack.id)}
      favorites={prefs.favorites} onFavorite={key=>toggle('favorites',key)} onAdd={key=>addItem(key)}/>
  );
  return <div className="palette">
    <div className="palette-header">
      <div><h1>Widgets</h1><p>Drag an icon down to the preview, or click + to add it.</p></div>
      <LibrarySearch label="Search widgets" query={query} setQuery={setQuery}/>
    </div>
    <div className="palette-content">
      {mine.length>0 && <section className="widget-group">
        <div className="group-heading"><strong>My widgets</strong></div>
        <div className="widget-grid">{mine.map(w=><Widget key={w.name} section="custom"
          control={{key:'inputsource',label:w.name,tone:'blue',benefit:shortcut(w),status:'Accessibility required'}}
          template={button(w)} onAdd={()=>addItem('staticButton',button(w))}/>)}</div>
      </section>}
      {favorites.length>0 && !search && renderGroup({id:'favorites',label:'Favorites',controls:favorites})}
      {sessions.length>0 && <section className="widget-group">
        <div className="group-heading"><strong>Sessions</strong></div>
        <div className="widget-grid">{sessions.map(name=><Widget key={name} section="sessions"
          control={{key:name==='Study'?'pomodoro':'dock',label:name+' mode',tone:name==='Study'?'teal':'blue',
            benefit:'Launch apps, websites and an optional Apple Shortcut together.',status:'Built in'}}
          template={sessionButton(name)} onAdd={()=>addItem('staticButton',sessionButton(name))}/>)}</div>
      </section>}
      {groups.map(pack=>renderGroup(pack))}
      {hidden.length>0 && <details className="more-widgets" key={Boolean(search)} open={Boolean(search)}>
        <summary>More controls · {hidden.length} hidden {hidden.length===1?'pack':'packs'}</summary>
        {hidden.map(pack=>renderGroup(pack,true))}
      </details>}
      {!sessions.length && !mine.length && !groups.length && !hidden.length && (search || !favorites.length) && <p role="status" className="empty-state">{search?'No matching widgets. Try another name or check Browse.':'Add a widget pack in Browse to get started.'} {search && <button onClick={()=>setQuery('')}>Clear search</button>}</p>}
    </div>
  </div>;
}

function WidgetGroup({pack, hidden, searching, onHide, favorites, onFavorite, onAdd}) {
  const [expanded,setExpanded] = useState(true);
  const open = expanded || searching;
  const label = (hidden?'Show ':'Hide ')+pack.label+' pack';
  return <section className="widget-group">
    <div className="group-heading">
      <button className="plain" onClick={()=>setExpanded(!expanded)} aria-expanded={open} disabled={searching}>
        <svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path d={open?'M3 6l5 5 5-5':'M6 3l5 5-5 5'}/></svg>
        {pack.label} <span className="group-total">{pack.controls.length}</span>
      </button>
      {onHide && <button className="plain eye" onClick={onHide} aria-label={label} title={label}>
        <svg width="17" height="17" viewBox="0 0 24 24" aria-hidden="true"><path d="M2 12s3.5-6 10-6 10 6 10 6-3.5 6-10 6S2 12 2 12Z"/><circle cx="12" cy="12" r="3"/>{hidden && <path d="M4 4l16 16"/>}</svg>
      </button>}
    </div>
    {open && <div className="widget-grid">{pack.controls.map(control=>
      <Widget key={control.key} section={pack.id} control={control} favorite={favorites.includes(control.key)}
        onFavorite={()=>onFavorite(control.key)} onAdd={()=>onAdd(control.key)}/>)}</div>}
  </section>;
}

function Widget({template,control, section, favorite, onFavorite, onAdd}) {
  const {accessibilityAccess} = useRuntimePermissions();
  const {key,label,benefit,tone} = control;
  const {attributes,listeners,setNodeRef,isDragging} = useDraggable({
    id: template?'palette:'+section+':'+label+':'+key:'palette:'+section+':'+key,
    data:{type:'palette-item',elementType:template?'staticButton':key,template,label,iconKey:key},
  });
  const starLabel = favorite ? 'Remove '+label+' from favorites' : 'Add '+label+' to favorites';
  return <article data-tone={tone} className={'widget'+(isDragging?' dragging':'')} title={benefit+' '+getControlStatus(control,accessibilityAccess)}>
    <button className="widget-face" ref={setNodeRef} {...attributes} {...listeners}
      aria-label={'Drag '+label+' to the Touch Bar'} onClick={onAdd}>
      <ControlIcon type={key}/><span>{label}</span>
    </button>
    <button className="plain widget-plus" onClick={onAdd} aria-label={'Add '+label} title={'Add '+label}>+</button>
    {!template && <button className={'plain star'+(favorite?' starred':'')} onClick={onFavorite} aria-pressed={favorite} aria-label={starLabel} title={starLabel}>
      <svg width="15" height="15" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3l2.8 5.8 6.5.9-4.7 4.6 1.1 6.4-5.7-3-5.7 3 1.1-6.4-4.7-4.6 6.5-.9Z"/></svg>
    </button>}
  </article>;
}
