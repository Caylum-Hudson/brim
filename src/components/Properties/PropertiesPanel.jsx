import SessionProperties from './SessionProperties';
import AppLauncherProperties from './AppLauncherProperties';
import NewWidgetProperties from './NewWidgetProperties';
import {useId, useState} from 'react';
import { useApp } from '../../context/AppContext';
import { getElementDefinition } from '../../data/elementDefinitions';
import './Properties.css';
import {BAR_WIDTH,contentFitWidth,contentMinimumWidth,clampPosition,isPrecise,layoutContentScale,nextSpacedPosition,spacingGap} from '../../utils/positionLayout';
import {duplicateControl} from '../../utils/jsonGenerator';
import {SYSTEM_MONITOR_METRICS, selectedSystemMonitorMetrics} from '../../utils/systemMonitor';
import {systemMonitorWidthForSelection,widgetWidthForContent} from '../../utils/widgetSizing';
import {getControlInfo} from '../../data/controlCatalog';
import { getControlStatus, conflictsWithRestoredRow, RESTORED_ROW_OVERLAP_MESSAGE } from '../../data/controlAvailability';
import { useRuntimePermissions } from '../../context/useRuntimePermissions';
import {matchSystemMonitorRuntimePreviews} from '../../utils/systemMonitorRuntimePreview.js';

export default function PropertiesPanel({warning, dockPreferredWidth}) {
  const { items, getSelectedItem, addItem, updateItem: commitUpdate, removeItem, deselectItem, enterGroup, combineSystemMonitor, splitSystemMonitor, profiles, profileId, resolvePageId, groupPath } = useApp();
  const { accessibilityAccess, layoutCapacity, systemMonitorPreviews, activeStudioGroupPath, activeRuntimeProfile, activeRuntimeResolvePage, activeRuntimeEnabled } = useRuntimePermissions();
  const item = getSelectedItem();
  const liveMonitorPreview = item?.type === 'systemMonitor' && item.autoFitContent
    ? matchSystemMonitorRuntimePreviews({rows:systemMonitorPreviews,profiles,profileId,resolvePageId,groupPath,activeProfile:activeRuntimeProfile,activeResolvePage:activeRuntimeResolvePage,activeGroupPath:activeStudioGroupPath,runtimeEnabled:activeRuntimeEnabled}).get(item.id)
    : null;
  const definition = item ? getElementDefinition(item.type) : null;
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
  const configurable = hasTypeProperties || isSession;
  const duplicateSelected = () => {
    const copy = duplicateControl(item);
    if (isPrecise(items)) {
      const scaledCopyWidth = Math.ceil(contentFitWidth(copy) / contentScale);
      const x = nextSpacedPosition(items, scaledCopyWidth, spacingGap(items) ?? 4, { contentScale });
      if (x !== null) copy.studioPosition = x;
    }
    addItem(item.type, copy);
  };
  return <div key={item.id} className="properties-panel">
    <div className="properties-header">
      <h2>{control?.label || (item.type === 'staticButton' && item.title) || definition?.label || item.type}</h2>
    </div>
    <div className="properties-content">
      {warning && <p className="layout-warning" role="alert">{warning}</p>}
      {isSession &&
        <SessionProperties key={item.id} item={item} updateItem={updateItem}/>}
      {control && <p>{control.benefit}</p>}
      {needsKeyboardAccess &&
        <p className="layout-warning">Enable keyboard access in Settings for this shortcut.</p>}
      {hasTypeProperties && <TypeSpecificProperties item={item} updateItem={updateItem} enterGroup={enterGroup} splitSystemMonitor={splitSystemMonitor} contentScale={contentScale}/>}
        {['cpu','ramUsage','gpuUsage','cpuTemperature'].includes(item.type) && (
          <section className="property-section">
            <h3 className="property-section-title">System monitor</h3>
            <div className="property-section-content">
              <p className="placement-help">Combine metric widgets in this layout into one compact control. You can undo this change.</p>
              <button className="combine-monitor-button" onClick={() => combineSystemMonitor(item.id,{contentScale})}>Combine into System Monitor</button>
            </div>
          </section>
        )}

      <details open={!configurable}>
        <summary>Placement & size</summary>
          {placementWarning && <p role="alert" className="layout-warning">{placementWarning}</p>}
          <PropertyInput label="X position (0–1085)" type="number" value={item.studioPosition ?? ''} placeholder="Automatic" onChange={value=>updateItem(item.id,{studioPosition:value===''?undefined:clampPosition(value,fittedWidth)})}/>
          {Number.isFinite(item.studioPosition)&&<input aria-label="Position on Touch Bar" type="range" min="0" max={Math.max(0,BAR_WIDTH-fittedWidth)} step="1" value={Math.min(item.studioPosition,Math.max(0,BAR_WIDTH-fittedWidth))} onChange={e=>updateItem(item.id,{studioPosition:+e.target.value})}/>}
          <PropertyInput
            label="Width"
            type="number"
            value={item.autoFitContent && item.type === 'systemMonitor' ? '' : item.width || ''}
            onChange={(value) => {
              const width=value ? Math.min(1085,Math.max(24,Number(value))) : undefined;
              updateItem(item.id,{width,...(item.type === 'systemMonitor'?{autoFitContent:false}:{}),...(Number.isFinite(item.studioPosition)?{studioPosition:clampPosition(item.studioPosition,Math.max(width||64,scaledMinimumWidth))}:{})});
            }}
            placeholder={item.autoFitContent && item.type === 'systemMonitor' ? 'Live' : 'Auto'}
            action={canFitToContent ? <button type="button" className="fit-content-button" onClick={() => {
              if (item.type === 'systemMonitor') updateItem(item.id,{width:null,autoFitContent:true});
              else {
                const width=widgetWidthForContent(item,contentScale);
                updateItem(item.id,{width,...(Number.isFinite(item.studioPosition)?{studioPosition:clampPosition(item.studioPosition,width)}:{})});
              }
            }}>{item.type === 'systemMonitor' ? 'Fit live content' : 'Fit to content'}</button> : null}
          />
          {item.type === 'systemMonitor' && item.autoFitContent && <p className="placement-help" role="status">{liveMonitorPreview ? `Live on Touch Bar · ${Math.round(liveMonitorPreview.frameWidth)} pt current frame` : 'Illustrative preview · Live readings appear when this saved bar is active.'}</p>}
          {Number.isFinite(item.width) && item.width < fittedWidth && <p className="placement-help">Needs ~{Math.ceil(fittedWidth)} pt to avoid clipping.</p>}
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
      </details>
      <details>
        <summary>Button style</summary>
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
      <div className="prop-footer-danger">
        <button type="button" className="danger" onClick={()=>removeItem(item.id)}>Remove widget</button>
      </div>
      <div className="prop-footer-main">
        <button type="button" onClick={duplicateSelected}>Duplicate</button>
        <button type="button" className="primary" onClick={deselectItem}>Done</button>
      </div>
    </div>
  </div>;
}

function PropertyInput({ label, type, value, onChange, placeholder, action, min, step }) {
  const [draft,setDraft] = useState(null);
  const id = useId();
  const numeric = type === 'number';
  function commit() {
    if (draft === null) return;
    if (draft === '' || Number.isFinite(Number(draft))) onChange(draft);
    setDraft(null);
  }
  return (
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
        />
        {action}
      </div>
    </div>
  );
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
              {selected.length > 1 ? 'Split into separate widgets' : 'Convert to standalone widget'}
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
        <details><summary>Custom format</summary>
          <PropertyInput
            label="Format Template"
            type="text"
            value={item.formatTemplate || ''}
            onChange={(value) => updateItem(item.id, { formatTemplate: value })}
            placeholder="HH:mm"
          />
          <PropertyInput
            label="Locale"
            type="text"
            value={item.locale || ''}
            onChange={(value) => updateItem(item.id, { locale: value })}
            placeholder="en_US"
          />
          <PropertyInput
            label="Time Zone"
            type="text"
            value={item.timeZone || ''}
            onChange={(value) => updateItem(item.id, { timeZone: value })}
            placeholder="UTC"
          />

        </details>
      </>;
    }
    case 'dock':
      return <>
        <PropertyToggle label="Fit apps automatically" value={item.autoResize!==false} onChange={autoResize=>updateItem(item.id,{autoResize})}/>
        <details><summary>Filter apps</summary>
          <PropertyInput label="App name pattern" type="text" value={item.filter || ''} placeholder="Safari|Music" onChange={filter=>updateItem(item.id,{filter})}/>
        </details>
      </>;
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
          <PropertyInput
            label="Work Time (minutes)"
            type="number"
            min="0.01"
            step="any"
            placeholder="25"
            value={item.workTime == null ? '' : Math.round(item.workTime / 60 * 1000000) / 1000000}
            onChange={(value) => updateItem(item.id, { workTime: value && Number(value) > 0 ? Number(value) * 60 : undefined })}
          />
          <PropertyInput
            label="Rest Time (minutes)"
            type="number"
            min="0.01"
            step="any"
            placeholder="5"
            value={item.restTime == null ? '' : Math.round(item.restTime / 60 * 1000000) / 1000000}
            onChange={(value) => updateItem(item.id, { restTime: value && Number(value) > 0 ? Number(value) * 60 : undefined })}
          />
        </>
      );

    case 'group':
      return (
        <>
          <PropertyInput
            label="Title"
            type="text"
            value={item.title || ''}
            onChange={(value) => updateItem(item.id, { title: value })}
            placeholder="Group name"
          />
          <button type="button" onClick={() => enterGroup(item.id)}>Open submenu</button>
        </>
      );

    default:
      return <p className="no-properties">No additional properties</p>;
  }
}
