import {useMemo, useState} from 'react';
import {controlPacks} from '../../data/controlPacks';
import {isControlSupportedForDevice} from '../../data/controlCatalog';
import {STARTER_PRESETS, getStarterPresetPreview} from '../../data/starterPresets';
import {usePackPreferences} from '../../hooks/usePackPreferences';
import {KeyboardScene, NotchScene} from '../Notch/Scene';
import WidgetSymbol from '../WidgetSymbol';

const PICTURED = {
  notch: ['notchFileShelf', 'notchClipboard', 'notchScratchpad'], 'sound-media': ['volume', 'music', 'notchAppVolume'],
  'display-keyboard': ['brightness', 'darkMode', 'notchColorPicker'], 'time-status': ['timeButton', 'weather', 'systemMonitor'],
  navigation: ['dock', 'windowSnap', 'quickShortcut'],
};
const ORDER = Object.keys(PICTURED);
const symbols = list => list.map(entry => entry.iconKey);

/** Starter setups to try on, and which widget packs show in Studio. */
export default function BrowsePage({deviceMode, showNotchFeatures, look, trialId, onTry, onKeep, onUse, onShowNotchFeatures}) {
  const [preferences, setPreferences] = usePackPreferences();
  const [openPack, setOpenPack] = useState(null);
  const onNotch = deviceMode === 'notch' && showNotchFeatures;
  const previews = useMemo(() => STARTER_PRESETS.map(preset => ({
    ...preset, preview: getStarterPresetPreview(preset.id, {deviceMode, showNotchFeatures}),
  })), [deviceMode, showNotchFeatures]);
  const trying = STARTER_PRESETS.find(preset => preset.id === trialId);
  const packs = controlPacks.filter(pack => showNotchFeatures || pack.id !== 'notch')
    .map(pack => ({...pack, controls: pack.controls.filter(control => isControlSupportedForDevice(control, {deviceMode, showNotchFeatures}))}))
    .filter(pack => pack.controls.length)
    .sort((a, b) => ORDER.indexOf(a.id) - ORDER.indexOf(b.id));
  const show = (id, on) => setPreferences(now => ({
    ...now,
    installed: on && !now.installed.includes(id) ? [...now.installed, id] : now.installed,
    hidden: on ? now.hidden.filter(entry => entry !== id) : [...now.hidden, id],
  }));
  return <>{trying && <div className="trying glass" role="status">
      <strong>Trying {trying.name}</strong>
      <button type="button" className="quiet" onClick={onKeep}>Keep Mine</button>
      <button type="button" className="primary" onClick={onUse}>Use {trying.name}</button>
    </div>}
  <main className="page browse-page">
    <h2>Starter setups</h2>
    <div className="starter-cards" role="group" aria-label="Starter setups">
      {previews.map(({id, name, tagline, touchBarTagline, preview}) => <button type="button" key={id} className="glass starter-card" aria-pressed={trialId === id}
        onClick={() => trialId === id ? onKeep() : onTry(id)}>
        {onNotch
          ? <NotchScene look={look} left={symbols(preview.leftWing).filter(key => key !== 'notchProfile')} main={symbols(preview.mainRow)} right={symbols(preview.rightWing)}/>
          : <KeyboardScene main={symbols(preview.mainRow)}/>}
        <strong>{name}</strong><span>{onNotch ? tagline : touchBarTagline}</span>
      </button>)}
    </div>
    <div className="page-heading"><h2>Widget packs</h2><p>Turn a pack off to hide it in Studio.</p></div>
    <div className="pack-cards">
      {packs.map(pack => {
        const on = preferences.installed.includes(pack.id) && !preferences.hidden.includes(pack.id);
        const open = openPack === pack.id;
        return <article key={pack.id} className="glass pack-card" data-pack={pack.id} data-off={!on || undefined}>
          <div className="pack-icons" aria-hidden="true">{PICTURED[pack.id].map(key => <span key={key} className="widget-icon"><WidgetSymbol name={key} size={28}/></span>)}</div>
          <div className="pack-foot">
            <div><strong>{pack.label}</strong>
              <button type="button" className="link" aria-expanded={open} aria-label={`${pack.controls.length} widgets in ${pack.label}`} onClick={() => setOpenPack(open ? null : pack.id)}>
                {open ? 'Show less' : `${pack.controls.length} widgets`}</button></div>
            <input type="checkbox" role="switch" checked={on} aria-label={`Show ${pack.label} in Studio`} onChange={event => show(pack.id, event.target.checked)}/>
          </div>
          {open && <ul>{pack.controls.map(control => <li key={control.key} title={control.benefit}><WidgetSymbol name={control.key} size={16}/>{control.label}</li>)}</ul>}
        </article>;
      })}
      {!showNotchFeatures && <article className="glass pack-card pack-hidden">
        <strong>Notch widgets are hidden</strong>
        <p>File Shelf, AirDrop, Camera Mirror and Meeting Mode need a notch on screen.</p>
        <button type="button" onClick={onShowNotchFeatures}>Show Notch Widgets</button>
      </article>}
    </div>
  </main></>;
}
