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
  return <section>
    <label><strong>Developer mode</strong><input type="checkbox" checked={data.enabled}
      onChange={e=>save({...data,enabled:e.target.checked})}/></label>
    <p>Create shortcut widgets for the active app. Turning this off hides the library and keeps placed buttons working.</p>
    {data.enabled && <>
      <form onSubmit={create}>
        <label>Button name<input placeholder="Copy" maxLength={12} value={draft.name}
          onChange={e=>setDraft({...draft,name:e.target.value})}/></label>
        <div className="shortcut-keys">{Object.entries(modifiers).map(([m,symbol])=>
          <button type="button" key={m} aria-pressed={draft.mods.includes(m)}
            onClick={()=>setDraft({...draft,mods:draft.mods.includes(m)?draft.mods.filter(x=>x!==m):[...draft.mods,m]})}>
            {symbol} {m}</button>)}
          <select aria-label="Shortcut key" value={draft.key} onChange={e=>setDraft({...draft,key:e.target.value})}>
            {Object.keys(keys).map(k=><option key={k}>{k}</option>)}
          </select>
        </div>
        <button className="primary">Create widget · {shortcut(draft)}</button>
      </form>
      <p>Find saved buttons in Studio → My widgets. Shortcuts require Accessibility access and use US keyboard positions. Templates stay on this Mac.</p>
      {data.widgets.map(w=><div className="shortcut-row" key={w.name}>
        <strong>{w.name}</strong> <span>{shortcut(w)}</span>
        <button onClick={()=>save({...data,widgets:data.widgets.filter(x=>x!==w)})}>Remove from library</button>
      </div>)}
    </>}
    {error && <p role="alert">{error}</p>}
  </section>;
}
