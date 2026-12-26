import {useRef, useState} from 'react';
import {getPermissionLabel} from '../../data/controlAvailability';
import {paletteTokens, palettes} from '../../utils/themeTokens.js';
import DeveloperMode from '../DeveloperMode';
import MiniNotch from '../Notch/MiniNotch';
import {KeyboardScene, SampleScene} from '../Notch/Scene';
import StudioIcon from '../StudioIcon';

const SECTIONS = ['Appearance', 'Notch', 'Touch Bar', 'Permissions', 'Backup'];
const LOOKS = [['glass', 'Glass'], ['dials', 'Dials'], ['blocks', 'Color Blocks'], ['classic', 'Classic']];
const SHAPES = [['auto', 'Automatic'], ['notch', 'Attached'], ['pill', 'Floating Pill']];
const HOTKEYS = [['optionShiftT', '⌥⇧T'], ['optionSpace', '⌥Space'], ['controlSpace', '⌃Space'], ['commandShiftB', '⌘⇧B'], ['off', 'None']];

function Row({label, note, children}) {
  return <label className="setting"><span>{label}{note && <small>{note}</small>}</span>{children}</label>;
}
const Switch = props => <input type="checkbox" role="switch" {...props}/>;
// Like the slider in System Settings: clear to tinted, following macOS until you move it.
function GlassSlider({glass: {amount, system}, onChange}) {
  const slider = useRef(null);
  const percent = Math.round((amount ?? system) * 100);
  const choose = next => onChange(Math.min(100, Math.max(0, next)) / 100);
  const keys = {ArrowLeft: -5, ArrowDown: -5, ArrowRight: 5, ArrowUp: 5};
  return <div className="setting"><span>Liquid Glass<small id="glass-note">For the notch, pop-ups and this window</small></span>
    <div className="glass-control">
      {amount !== null && <button type="button" className="quiet" onClick={() => { onChange(null); slider.current.focus(); }}>Match macOS</button>}
      <div className="glass-range">
        <input ref={slider} type="range" min="0" max="100" value={percent} style={{'--value': percent / 100}}
          aria-label="Liquid Glass" aria-describedby="glass-note" aria-valuetext={`${percent} percent tinted`}
          onChange={event => choose(Number(event.target.value))}
          onKeyDown={event => { if (keys[event.key]) { event.preventDefault(); choose(percent + keys[event.key]); } }}/>
        <span aria-hidden="true"><small>Clear</small><small>Tinted</small></span>
      </div>
    </div>
  </div>;
}
function Pictures({label, className = '', options, value, onChange, disabled, picture}) {
  return <div className={'pictures ' + className} role="group" aria-label={label}>
    {options.map(([id, name, note]) => <button type="button" key={id} aria-pressed={value === id} disabled={disabled} onClick={() => onChange(id)}>
      {picture(id)}<span className="picture-name">{value === id && <StudioIcon name="check" size={15}/>}{name}</span>{note && <small>{note}</small>}
    </button>)}
  </div>;
}

export default function SettingsPage({
  version, native, palette, savedPaletteId, onPalette, glass, onGlass, motion, onMotion,
  notchOn, onNotch, busy, ready, prefs, onPrefs, deviceMode, onDevice, enabled, onEnabled, showNotchFeatures, onShowNotchFeatures,
  keepControlStrip, controlStripBusy, onControlStrip, onControlStripSettings, nativeBarApps, onAddNativeApp, onRemoveNativeApp,
  keyboardAccess, eventPostingAllowed, onReviewAccess, onRecheckAccess, onExport, onImport,
}) {
  const [current, setCurrent] = useState(SECTIONS[0]);
  const pageRef = useRef(null);
  const importRef = useRef(null);
  const jumping = useRef(null);
  const go = name => {
    setCurrent(name);
    // Scrolling there passes other sections, which must not light up on the way.
    clearTimeout(jumping.current);
    jumping.current = setTimeout(() => { jumping.current = null; }, 700);
    pageRef.current.querySelector(`[data-section="${name}"]`)?.scrollIntoView({block: 'start', behavior: motion === 'off' || matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth'});
  };
  const follow = event => {
    if (jumping.current) return;
    const page = event.currentTarget;
    const top = page.getBoundingClientRect().top + 90;
    const passed = [...page.querySelectorAll('[data-section]')].filter(node => node.getBoundingClientRect().top <= top);
    const atEnd = page.scrollTop + page.clientHeight >= page.scrollHeight - 4 && page.scrollTop > 0;
    setCurrent(atEnd ? SECTIONS.at(-1) : passed.at(-1)?.dataset.section || SECTIONS[0]);
  };
  const isNotch = prefs.mode === 'notch';
  return <main className="settings-page">
    <nav className="settings-nav" aria-label="Settings sections">
      <h1>Settings</h1>
      {SECTIONS.map(name => <button type="button" key={name} aria-current={current === name ? 'true' : undefined} onClick={() => go(name)}><StudioIcon name={name} size={19}/>{name}</button>)}
      <small>Brim {version}</small>
    </nav>
    <div className="settings-scroll" ref={pageRef} onScroll={follow}>
      <section className="glass" data-section="Appearance" aria-label="Appearance">
        <div className="section-head"><h2>Appearance</h2>{palette.id !== savedPaletteId && <span className="note-pill" role="status">Previewing {palette.name}</span>}</div>
        <div className="pictures theme-presets" role="group" aria-label="Colors">
          {palettes.map(option => <button type="button" key={option.id} aria-pressed={palette.id === option.id} onClick={() => onPalette(option)}>
            <span data-palette={option.id} style={paletteTokens(option)}><SampleScene look={prefs.notchLook}/></span>
            <span className="picture-name">{palette.id === option.id && <StudioIcon name="check" size={15}/>}{option.name}</span>
          </button>)}
        </div>
        <GlassSlider glass={glass} onChange={onGlass}/>
        <Row label="Subtle animation"><Switch checked={motion !== 'off'} onChange={event => onMotion(event.target.checked ? 'subtle' : 'off')}/></Row>
      </section>

      <section className="glass" data-section="Notch" aria-label="Notch">
        <div className="section-head"><h2>Notch</h2>{native && <Switch aria-label="Notch" checked={notchOn} disabled={busy || !ready} onChange={event => onNotch(event.target.checked)}/>}</div>
        {!native ? <p className="setting-note">Open Brim on your Mac to change how the notch looks and opens.</p> : !notchOn
          ? <p className="setting-note">The notch is off. Your layouts are saved for when you turn it on.</p> : <>
          {isNotch && <>
            <h3>Look</h3>
            <Pictures label="Look" className="looks" options={LOOKS} value={prefs.notchLook} disabled={busy} onChange={notchLook => onPrefs({notchLook})}
              picture={look => <SampleScene look={look} few/>}/>
            <h3>Shape</h3>
            <Pictures label="Shape" className="shapes" options={SHAPES} value={prefs.notchStyle} disabled={busy} onChange={notchStyle => onPrefs({notchStyle})}
              picture={shape => <span className="shape-picture" data-shape={shape} data-look={prefs.notchLook} aria-hidden="true"><b/>{(shape === 'auto' ? [0, 1] : [0]).map(screen => <i key={screen}>
                {prefs.notchLook === 'glass' && <MiniNotch icons look="glass" left={['notchPin', 'notchKeepAwake']} main={['pomodoro']}/>}
              </i>)}</span>}/>
            <p className="setting-note">Automatic is Attached on your MacBook’s own screen and Floating Pill on any other screen.</p>
          </>}
          <Row label="Show widgets"><select value={prefs.mode} disabled={busy} onChange={event => onPrefs({mode: event.target.value})}>
            <option value="notch">Under the camera</option><option value="bottom">On a bar above the Dock</option>
          </select></Row>
          {isNotch && <>
            <Row label="Opens when you"><select value={prefs.trigger} disabled={busy} onChange={event => onPrefs({trigger: event.target.value})}>
              <option value="hover">Move up, click or use the shortcut</option><option value="click">Click or use the shortcut</option><option value="hotkey">Use the shortcut</option>
            </select></Row>
            <Row label="Shortcut"><select value={prefs.hotkey} disabled={busy} onChange={event => onPrefs({hotkey: event.target.value})}>
              {HOTKEYS.map(([id, name]) => <option key={id} value={id}>{name}</option>)}
            </select></Row>
            <Row label="Close after a click"><Switch checked={prefs.hideAfterTap} disabled={busy} onChange={event => onPrefs({hideAfterTap: event.target.checked})}/></Row>
            <Row label="Hide in full screen" note="Stays out of the way of games and videos"><Switch checked={prefs.hideInFullScreen} disabled={busy} onChange={event => onPrefs({hideInFullScreen: event.target.checked})}/></Row>
          </>}
        </>}
      </section>

      <section className="glass" data-section="Touch Bar" aria-label="Touch Bar">
        <div className="section-head"><h2>Touch Bar (beta)</h2>{native && deviceMode === 'touchbar' && <Switch aria-label="Touch Bar" checked={enabled} disabled={busy || !ready} onChange={event => onEnabled(event.target.checked)}/>}</div>
        <p className="setting-note">Beta: it works, but this version hasn’t been tested on a real Touch Bar Mac, so expect rough edges.</p>
        <Pictures label="This Mac has" className="devices settings-device-grid" options={[['notch', 'Mac with a notch'], ['touchbar', 'Mac with a Touch Bar (beta)']]} value={deviceMode} onChange={onDevice}
          picture={id => id === 'notch' ? <SampleScene look={prefs.notchLook}/> : <KeyboardScene main={['escape', 'music', 'pomodoro', 'battery', 'brightness', 'volume']}/>}/>
        {deviceMode === 'touchbar' && <>
          <Row label="Show notch widgets" note="Edit what sits in the notch too"><Switch checked={showNotchFeatures} onChange={event => onShowNotchFeatures(event.target.checked)}/></Row>
          <Row label="Keep Apple’s Control Strip" note="Brightness, volume and Siri stay at the right edge in every layout"><Switch checked={keepControlStrip} disabled={controlStripBusy} onChange={event => onControlStrip(event.target.checked)}/></Row>
          {native && <div className="setting"><span>Control Strip buttons</span><button type="button" className="quiet" onClick={onControlStripSettings}>Open Keyboard Settings…</button></div>}
          <h3>Apps that keep their own Touch Bar</h3>
          {native ? <>
            {nativeBarApps.map(entry => <div className="setting" key={entry.bundleId}><span>{entry.name}</span>
              <button type="button" className="quiet" onClick={() => onRemoveNativeApp(entry.bundleId)}>Remove</button></div>)}
            {!nativeBarApps.length && <p className="setting-note">None yet. Brim shows your layout in every app.</p>}
            <button type="button" className="quiet" onClick={onAddNativeApp}>Choose App…</button>
          </> : <p className="setting-note">Open Brim on your Mac to choose apps.</p>}
        </>}
      </section>

      <section className="glass" data-section="Permissions" aria-label="Permissions">
        <div className="section-head"><h2>Permissions</h2></div>
        <div className="setting"><span>Accessibility<small>Lets buttons press keys, play media and move windows</small></span><strong data-granted={keyboardAccess === true || undefined}>{getPermissionLabel(keyboardAccess)}</strong></div>
        <div className="setting"><span>Keyboard events</span><strong data-granted={eventPostingAllowed === true || undefined}>{getPermissionLabel(eventPostingAllowed)}</strong></div>
        {native && <div className="setting-actions">
          <button type="button" className="quiet" onClick={onReviewAccess}>Open Accessibility Settings…</button>
          <button type="button" className="quiet" onClick={onRecheckAccess}>Check Again</button>
        </div>}
        <h3>Shortcut buttons</h3>
        <DeveloperMode/>
      </section>

      <section className="glass" data-section="Backup" aria-label="Backup">
        <div className="section-head"><h2>Backup</h2></div>
        <p className="setting-note">Save your layouts and colors to a file, or bring them in from another Mac. Starred widgets and hidden packs stay on this Mac.</p>
        <div className="setting-actions">
          <button type="button" className="quiet" onClick={onExport}>Export…</button>
          <button type="button" className="quiet" onClick={() => importRef.current.click()}>Import…</button>
        </div>
        <input ref={importRef} hidden type="file" accept=".json" aria-label="Backup file" onChange={onImport}/>
      </section>
    </div>
  </main>;
}
