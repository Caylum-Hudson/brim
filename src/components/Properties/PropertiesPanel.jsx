import SessionProperties from './SessionProperties';
import AppLauncherProperties from './AppLauncherProperties';
import NewWidgetProperties from './NewWidgetProperties';
import {useId, useState} from 'react';
import { useApp } from '../../context/AppContext';
import DisclosureChevron from '../DisclosureChevron';
import StudioIcon from '../StudioIcon';
import './Properties.css';
import {BAR_WIDTH,contentFitWidth,contentMinimumWidth,clampPosition,layoutContentScale} from '../../utils/positionLayout';
import {widgetName} from '../../utils/widgetSetup.js';
import {SYSTEM_MONITOR_METRICS, selectedSystemMonitorMetrics} from '../../utils/systemMonitor';
import {systemMonitorWidthForSelection,widgetWidthForContent} from '../../utils/widgetSizing';
import {getControlInfo} from '../../data/controlCatalog';
import { getControlStatus, conflictsWithRestoredRow, RESTORED_ROW_OVERLAP_MESSAGE } from '../../data/controlAvailability';
import { useRuntimePermissions } from '../../context/useRuntimePermissions';
import {matchSystemMonitorRuntimePreviews} from '../../utils/systemMonitorRuntimePreview.js';
import {appFilterProblem} from '../../utils/appFilter.js';

export default function PropertiesPanel({warning, dockPreferredWidth, onNotch, look, onRemove, onDuplicate, onPreviewSlider}) {
  const { items, getSelectedItem, updateItem: commitUpdate, enterGroup, combineSystemMonitor, splitSystemMonitor, profiles, profileId, resolvePageId, groupPath } = useApp();
  const { accessibilityAccess, layoutCapacity, systemMonitorPreviews, activeStudioGroupPath, activeRuntimeProfile, activeRuntimeResolvePage, activeRuntimeEnabled } = useRuntimePermissions();
  const item = getSelectedItem();
  const liveMonitorPreview = item?.type === 'systemMonitor' && item.autoFitContent
    ? matchSystemMonitorRuntimePreviews({rows:systemMonitorPreviews,profiles,profileId,resolvePageId,groupPath,activeProfile:activeRuntimeProfile,activeResolvePage:activeRuntimeResolvePage,activeGroupPath:activeStudioGroupPath,runtimeEnabled:activeRuntimeEnabled}).get(item.id)
    : null;
  const control = item ? getControlInfo(item.type, item) : null;
  const contentScale = layoutContentScale(layoutCapacity, {
    submenu: groupPath.length > 0,
  }) || 1;
  const liveItem = item && liveMonitorPreview ? { ...item, runtimePreview: liveMonitorPreview } : item;
  const fittedWidth = liveItem ? Math.ceil(contentFitWidth(liveItem) / contentScale) : 0;
  const scaledMinimumWidth = liveItem ? Math.ceil(contentMinimumWidth(liveItem) / contentScale) : 0;
  const canFitToContent = item && ['timeButton','systemMonitor'].includes(item.type);

  const [placementWarning, setPlacementWarning] = useState('');
  function updateItem(id, updates) {
    const options = {contentScale, dockPreferredWidth};
    if (conflictsWithRestoredRow(items, id, updates, options)) {
      setPlacementWarning(RESTORED_ROW_OVERLAP_MESSAGE);
      return;
    }
    setPlacementWarning('');
    commitUpdate(id, updates, options);
  }
  if (!item) return null;
  const needsKeyboardAccess = accessibilityAccess === false && (
    (control && getControlStatus(control, false).includes('not granted')) ||
    item.actions?.some(action => action.action === 'keyPress')
  );
  const isSession = item.actions?.[0]?.action === 'launchSession';
  const hasTypeProperties = ['systemMonitor','timeButton','pomodoro','dock','group','appButton','appBlock','windowSnap','quickShortcut','weather','network','music','upnext','micMute','audioOutput','darkMode','dnd','nightShift','sleep'].includes(item.type);
  const pieces = onNotch && look !== 'classic';
  return <div key={item.id} className="properties-panel">
    <h2>{widgetName(item)}</h2>
    {control && !isSession && <p className="properties-benefit">{control.benefit}</p>}
    {warning && <p className="layout-warning" role="alert">{warning}</p>}
    {needsKeyboardAccess && <p className="layout-warning">This needs keyboard access. Turn it on in Settings › Permissions.</p>}
    <div className="property-rows">
      {isSession && <SessionProperties key={item.id} item={item} updateItem={updateItem}/>}
      {hasTypeProperties && <TypeSpecificProperties item={item} updateItem={updateItem} enterGroup={enterGroup} splitSystemMonitor={splitSystemMonitor} contentScale={contentScale}/>}
      {['cpu','ramUsage','gpuUsage','cpuTemperature'].includes(item.type) &&
        <button type="button" className="property-button" onClick={() => combineSystemMonitor(item.id,{contentScale})}>Combine Readings into System Monitor</button>}
      {onPreviewSlider && ['volume','brightness'].includes(item.type) &&
        <button type="button" className="property-button" onClick={() => onPreviewSlider(item.id)}>Preview the Full Slider</button>}
      <details className="property-more">
        <summary>More<DisclosureChevron/></summary>
        {pieces && <p className="placement-help">The notch sizes and spaces widgets for you. Position, width and alignment apply to the Classic look and the Touch Bar.</p>}
        {placementWarning && <p role="alert" className="layout-warning">{placementWarning}</p>}
        <PropertyInput label="Position" type="number" value={item.studioPosition ?? ''} placeholder="Automatic" onChange={value=>updateItem(item.id,{studioPosition:value===''?undefined:clampPosition(value,fittedWidth)})}/>
        {Number.isFinite(item.studioPosition)&&<input aria-label="Position on the bar" type="range" min="0" max={Math.max(0,BAR_WIDTH-fittedWidth)} step="1" value={Math.min(item.studioPosition,Math.max(0,BAR_WIDTH-fittedWidth))} onChange={e=>updateItem(item.id,{studioPosition:+e.target.value})}/>}
        <PropertyInput
          label="Width"
          type="number"
          value={item.autoFitContent && item.type === 'systemMonitor' ? '' : item.width || ''}
          onChange={(value) => {
            const width=value ? Math.min(1085,Math.max(24,Number(value))) : undefined;
            updateItem(item.id,{width,...(item.type === 'systemMonitor'?{autoFitContent:false}:{}),...(Number.isFinite(item.studioPosition)?{studioPosition:clampPosition(item.studioPosition,Math.max(width||64,scaledMinimumWidth))}:{})});
          }}
          placeholder={item.autoFitContent && item.type === 'systemMonitor' ? 'Live' : 'Automatic'}
          action={canFitToContent ? <button type="button" className="fit-content-button" onClick={() => {
            if (item.type === 'systemMonitor') updateItem(item.id,{width:null,autoFitContent:true});
            else {
              const width=widgetWidthForContent(item,contentScale);
              updateItem(item.id,{width,...(Number.isFinite(item.studioPosition)?{studioPosition:clampPosition(item.studioPosition,width)}:{})});
            }
          }}>Fit</button> : null}
        />
        {item.type === 'systemMonitor' && item.autoFitContent && <p className="placement-help" role="status">{liveMonitorPreview ? `Showing live readings, ${Math.round(liveMonitorPreview.frameWidth)} pt wide.` : 'Example only. Live readings appear once this layout is in use.'}</p>}
        {Number.isFinite(item.width) && item.width < fittedWidth && <p className="placement-help">Needs about {Math.ceil(fittedWidth)} pt to show everything.</p>}
        <PropertySelect
          label="Alignment"
          value={item.align || 'center'}
          options={[
            { value: 'left', label: 'Left' },
            { value: 'center', label: 'Center' },
            { value: 'right', label: 'Right' },
          ]}
          onChange={(value) => updateItem(item.id, { align: value })}
        />
        <PropertyToggle
          label="Bordered"
          value={item.bordered ?? (item.type !== 'timeButton')}
          onChange={(value) => updateItem(item.id, { bordered: value })}
        />
        <PropertyInput
          label="Background"
          action={item.background && <button type="button" onClick={()=>updateItem(item.id,{background:undefined})}>Clear</button>}
          type="color"
          value={item.background || '#000000'}
          onChange={(value) => updateItem(item.id, { background: value || undefined })}
        />
      </details>
    </div>
    <div className="properties-actions">
      <button type="button" className="danger" onClick={()=>onRemove(item.id)}>Remove</button>
      <button type="button" onClick={()=>onDuplicate(item.id)}>Duplicate</button>
    </div>
  </div>;
}

/** Minutes with minus and plus, or typed. */
function PropertyStepper({ label, seconds, fallback, onChange }) {
  const [draft, setDraft] = useState(null);
  const id = useId();
  const minutes = seconds == null ? fallback : Math.round(seconds / 60 * 1000000) / 1000000;
  const change = value => onChange(Math.max(1, Math.min(600, value)) * 60);
  function commit() {
    if (draft === null) return;
    if (draft === '') onChange(undefined);
    else if (Number(draft) > 0) onChange(Number(draft) * 60);
    setDraft(null);
  }
  return (
    <div className="property-field">
      <label htmlFor={id} className="property-label">{label}</label>
      <span className="stepper">
        <button type="button" aria-label={`Less ${label.toLowerCase()} time`} disabled={minutes <= 1} onClick={() => change(Math.ceil(minutes) - (minutes > 5 ? 5 : 1))}><StudioIcon name="minus" size={13}/></button>
        <input id={id} type="number" min="0.01" step="any" aria-label={`${label} time in minutes`} value={draft ?? minutes}
          onChange={event => setDraft(event.target.value)} onBlur={commit}
          onKeyDown={event => {
            if (event.key === 'Enter') event.currentTarget.blur();
            if (event.key === 'Escape' && draft !== null) { event.preventDefault(); event.stopPropagation(); setDraft(null); }
          }}/>
        <span>min</span>
        <button type="button" aria-label={`More ${label.toLowerCase()} time`} onClick={() => change(Math.floor(minutes) + (minutes >= 5 ? 5 : 1))}><StudioIcon name="plus" size={13}/></button>
      </span>
    </div>
  );
}

function PropertyInput({ label, type, value, onChange, placeholder, action, min, step, error }) {
  const [draft,setDraft] = useState(null);
  const id = useId();
  const errorId = `${id}-error`;
  const numeric = type === 'number';
  function commit() {
    if (draft === null) return;
    if (draft === '' || Number.isFinite(Number(draft))) onChange(draft);
    setDraft(null);
  }
  return (<>
    <div className="property-field">
      <label htmlFor={id} className="property-label">{label}</label>
      <div className={action ? 'property-input-row with-action' : 'property-input-row'}>
        <input
          id={id} aria-label={label}
          type={type}
          value={draft ?? value}
          onChange={e => numeric ? setDraft(e.target.value) : onChange(e.target.value)}
          onBlur={commit}
          onKeyDown={e => {
            if (numeric && e.key === 'Enter') e.currentTarget.blur();
            if (numeric && e.key === 'Escape') setDraft(null);
          }}
          placeholder={placeholder}
          min={min}
          step={step}
          className="property-input"
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? errorId : undefined}
        />
        {action}
      </div>
    </div>
    {error && <p id={errorId} className="layout-warning" role="status">{error}</p>}
  </>);
}

function PropertySelect({ label, value, options, onChange }) {
  const id = useId();
  return (
    <div className="property-field">
      <label htmlFor={id} className="property-label">{label}</label>
      <select id={id} aria-label={label}
        value={value}
        onChange={(e) => onChange(e.target.value)}
        className="property-select"
      >
        {options.map((opt) => (
          <option key={opt.value} value={opt.value}>
            {opt.label}
          </option>
        ))}
      </select>
    </div>
  );
}

function PropertyToggle({ label, value, onChange }) {
  const id = useId();
  return (
    <div className="property-field property-toggle">
      <label htmlFor={id} className="property-label">{label}</label>
      <button
        id={id}
        type="button"
        role="switch"
        aria-checked={value}
        aria-label={label}
        className={`prop-switch ${value ? 'is-on' : ''}`}
        onClick={() => onChange(!value)}
      >
        <span className="prop-switch-thumb" aria-hidden="true" />
      </button>
    </div>
  );
}


function DockProperties({item, updateItem}) {
  const problem = appFilterProblem(item.filter);
  // Open already when a saved pattern needs fixing.
  const [startsOpen] = useState(Boolean(problem));
  return <>
    <PropertyToggle label="Fit apps automatically" value={item.autoResize!==false} onChange={autoResize=>updateItem(item.id,{autoResize})}/>
    <details className="property-more" open={startsOpen || undefined}><summary>Filter apps<DisclosureChevron/></summary>
      <PropertyInput label="App name pattern" type="text" value={item.filter || ''} placeholder="Safari|Music" error={problem} onChange={filter=>updateItem(item.id,{filter})}/>
    </details>
  </>;
}

function TypeSpecificProperties({item, updateItem, enterGroup, splitSystemMonitor, contentScale}) {
  switch (item.type) {
    case 'systemMonitor': {
      const selected = selectedSystemMonitorMetrics(item);
      const labels = {cpu:'CPU usage',gpu:'GPU usage',memory:'Memory usage',temperature:'CPU temperature'};
      return (
        <fieldset className="system-monitor-options">
          <legend>Show readings</legend>
          {SYSTEM_MONITOR_METRICS.map(metric => (
            <label key={metric}>
              <input type="checkbox" checked={selected.includes(metric)} onChange={event => {
                const next = event.target.checked ? [...selected, metric] : selected.filter(value => value !== metric);
                const metrics = SYSTEM_MONITOR_METRICS.filter(value => next.includes(value));
                const width = systemMonitorWidthForSelection(metrics,contentScale);
                updateItem(item.id, {metrics,...(item.autoFitContent?{width:null}:{width}),...(!item.autoFitContent&&Number.isFinite(item.studioPosition) ? {studioPosition:clampPosition(item.studioPosition,width)} : {})});
              }} />
              <span>{labels[metric]}</span>
            </label>
          ))}
          <p className="placement-help">Readings stay in CPU, GPU, Memory, Temperature order. Clear every box to show the icon alone.</p>
          {selected.length > 0 && (
            <button type="button" className="combine-monitor-button" onClick={() => splitSystemMonitor(item.id, {contentScale})}>
              {selected.length > 1 ? 'Split into separate widgets' : 'Turn into its own widget'}
            </button>
          )}
        </fieldset>
      );
    }


    case 'timeButton': {
      const formats = [
        {label:'24-hour clock · 14:30',value:'HH:mm'},
        {label:'12-hour clock · 2:30 pm',value:'h:mm a'},
        {label:'Month first · Mar 15',value:'MMM d'},
        {label:'Day first · 15 Mar',value:'d MMM'},
        {label:'Weekday · Mon 15',value:'EEE d'},
        {label:'Date and time · 15 Mar 14:30',value:'d MMM HH:mm'},
      ];
      const current = item.formatTemplate || 'HH:mm';
      if (!formats.some(f=>f.value===current)) formats.push({label:current,value:current});
      return <>
        <PropertySelect label="Display" value={current} options={formats} onChange={formatTemplate=>updateItem(item.id,{formatTemplate})}/>
        <details className="property-more"><summary>Custom format<DisclosureChevron/></summary>
          <PropertyInput
            label="Time format"
            type="text"
            value={item.formatTemplate || ''}
            onChange={(value) => updateItem(item.id, { formatTemplate: value })}
            placeholder="HH:mm"
          />
          <PropertyInput
            label="Language and region"
            type="text"
            value={item.locale || ''}
            onChange={(value) => updateItem(item.id, { locale: value })}
            placeholder="en_US"
          />
          <PropertyInput
            label="Time zone"
            type="text"
            value={item.timeZone || ''}
            onChange={(value) => updateItem(item.id, { timeZone: value })}
            placeholder="UTC"
          />

        </details>
      </>;
    }
    case 'dock':
      return <DockProperties key={item.id} item={item} updateItem={updateItem} />;
    case 'appButton':
    case 'appBlock':
      return <AppLauncherProperties key={item.id} item={item} updateItem={updateItem} />;
    case 'windowSnap':
    case 'quickShortcut':
    case 'weather':
    case 'network':
    case 'music':
    case 'upnext':
    case 'micMute':
    case 'audioOutput':
    case 'darkMode':
    case 'dnd':
    case 'nightShift':
    case 'sleep':
      return <NewWidgetProperties key={item.id} item={item} updateItem={updateItem} />;
    case 'pomodoro':
      return (
        <>
          <PropertyStepper label="Work" seconds={item.workTime} fallback={25} onChange={workTime => updateItem(item.id, { workTime })}/>
          <PropertyStepper label="Break" seconds={item.restTime} fallback={5} onChange={restTime => updateItem(item.id, { restTime })}/>
        </>
      );

    case 'group':
      return (
        <>
          <PropertyInput
            label="Name"
            type="text"
            value={item.title || ''}
            onChange={(value) => updateItem(item.id, { title: value })}
            placeholder="Group name"
          />
          <button type="button" className="property-button" onClick={() => enterGroup(item.id)}>Open Group</button>
        </>
      );

    default:
      return null;
  }
}
