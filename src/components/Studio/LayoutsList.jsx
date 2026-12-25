import {useEffect, useRef, useState} from 'react';
import {useApp} from '../../context/AppContext';
import StudioIcon from '../StudioIcon';

/** Every layout by name. Click one to edit it. */
export default function LayoutsList({icons, activeProfile, onAdd, onEnable, onRemove}) {
  const {profiles, profileId, switchProfile} = useApp();
  // The list scrolls and would cut its menu off, so the menu opens beside the list instead.
  const [menuAt, setMenuAt] = useState(null);
  const triggerRef = useRef(null);
  const menuRef = useRef(null);
  // Only for the layout it was opened on: switching to another one closes it.
  const menuOpen = menuAt?.id === profileId;
  useEffect(() => {
    if (!menuOpen) return undefined;
    const close = event => {
      if (event.type === 'keydown') {
        if (event.key !== 'Escape') return;
        event.preventDefault();
        triggerRef.current?.focus();
      } else if (event.type === 'pointerdown' && [menuRef, triggerRef].some(ref => ref.current?.contains(event.target))) return;
      setMenuAt(null);
    };
    const events = ['pointerdown', 'keydown', 'resize'];
    events.forEach(name => window.addEventListener(name, close));
    return () => events.forEach(name => window.removeEventListener(name, close));
  }, [menuOpen]);
  const toggleMenu = event => {
    const button = event.currentTarget.getBoundingClientRect();
    setMenuAt(menuOpen ? null : {id: profileId, left: Math.min(button.left, window.innerWidth - 340), top: Math.min(button.bottom + 6, window.innerHeight - 130)});
  };
  const current = profiles[profileId];
  // Default first, then the apps by name.
  const sorted = Object.entries(profiles).sort(([a, one], [b, two]) => (b === 'default') - (a === 'default') || String(one.name).localeCompare(String(two.name)));
  const name = (id, profile) => id === 'default' ? 'Default' : profile.name;
  return <section className="layouts" aria-label="Layouts">
    <h1>Layouts</h1>
    <div className="layout-list" onScroll={() => setMenuAt(null)}>
      {sorted.map(([id, profile]) => <div className="layout-row" key={id} data-current={id === profileId || undefined}>
        <button type="button" className="layout-choice" aria-pressed={id === profileId} onClick={() => { setMenuAt(null); switchProfile(id); }}>
          {icons[id] && <img src={icons[id]} width="18" height="18" alt=""/>}
          <span className="layout-name">
            <span>{name(id, profile)}</span>
            {(profile.enabled === false || (activeProfile && activeProfile === id && id !== profileId)) &&
              <small>{profile.enabled === false ? 'Off' : 'In use now'}</small>}
          </span>
        </button>
        {id === profileId && id !== 'default' && <button type="button" ref={triggerRef} className="layout-more quiet icon-button"
          aria-label={`Options for ${profile.name}`} aria-haspopup="dialog" aria-expanded={menuOpen} onClick={toggleMenu}><StudioIcon name="more"/></button>}
      </div>)}
    </div>
    <button type="button" className="layout-add quiet" onClick={onAdd}><StudioIcon name="plus"/>Add a Layout for an App</button>
    {menuOpen && profileId !== 'default' && <div className="popover glass layout-menu" ref={menuRef} role="dialog" aria-label={`Options for ${current.name}`} style={{left: menuAt.left, top: menuAt.top}}>
      <label className="switch-row">Use when {current.name} is open
        <input autoFocus type="checkbox" role="switch" checked={current.enabled !== false} onChange={event => onEnable(event.target.checked)}/>
      </label>
      <button type="button" className="quiet danger" onClick={() => { setMenuAt(null); onRemove(); }}>Delete Layout</button>
    </div>}
  </section>;
}
