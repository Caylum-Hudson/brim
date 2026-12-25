import {useState} from 'react';
import {keys,modifiers,library,storageKey,shortcut,valid} from '../utils/customWidgets';

const initial={name:'',key:'C',mods:['command']};
export default function DeveloperMode(){
  const [data,setData]=useState(library);
  const [draft,setDraft]=useState(initial);
  const [error,setError]=useState('');
  function save(next){
    try { localStorage.setItem(storageKey,JSON.stringify(next)); }
    catch { setError('Could not save this library on your Mac.'); return false; }
    setData(next);
    setError('');
    return true;
  }
  function create(e){
    e.preventDefault();
    const widget={...draft,name:draft.name.trim()};
    if(!valid(widget)) return setError('Enter a name and select at least one modifier.');
    if(data.widgets.some(w=>w.name.toLowerCase()===widget.name.toLowerCase())) return setError('Choose a different name.');
    if(save({...data,widgets:[...data.widgets,widget]})) setDraft(initial);
  }
  return <>
    <label className="setting"><span>Developer mode<small>Turn any keyboard shortcut into a widget. Buttons you’ve placed keep working if you turn this off.</small></span>
      <input type="checkbox" role="switch" checked={data.enabled} onChange={e=>save({...data,enabled:e.target.checked})}/></label>
    {data.enabled && <>
      <form className="shortcut-form" onSubmit={create}>
        <label>Button name<input placeholder="Copy" maxLength={12} value={draft.name}
          onChange={e=>setDraft({...draft,name:e.target.value})}/></label>
        <div className="shortcut-keys" role="group" aria-label="Shortcut">{Object.entries(modifiers).map(([m,symbol])=>
          <button type="button" key={m} aria-label={m} aria-pressed={draft.mods.includes(m)}
            onClick={()=>setDraft({...draft,mods:draft.mods.includes(m)?draft.mods.filter(x=>x!==m):[...draft.mods,m]})}>{symbol}</button>)}
          <select aria-label="Shortcut key" value={draft.key} onChange={e=>setDraft({...draft,key:e.target.value})}>
            {Object.keys(keys).map(k=><option key={k}>{k}</option>)}
          </select>
        </div>
        <button className="primary">Create {shortcut(draft)}</button>
      </form>
      {data.widgets.map(w=><div className="setting" key={w.name}>
        <span>{w.name}<small>{shortcut(w)}</small></span>
        <button type="button" className="quiet" onClick={()=>save({...data,widgets:data.widgets.filter(x=>x!==w)})}>Remove</button>
      </div>)}
      <p className="setting-note">Your buttons are in Studio under My Widgets. They need Accessibility access, use US key positions and stay on this Mac.</p>
    </>}
    {error && <p role="alert" className="layout-warning">{error}</p>}
  </>;
}
