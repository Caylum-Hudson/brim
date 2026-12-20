import {useEffect, useState} from 'react';
import {validColor} from '../../utils/workspaceValidation.js';
import { useSortable } from '@dnd-kit/sortable';
import { CSS } from '@dnd-kit/utilities';
import { getElementDefinition } from '../../data/elementDefinitions';
import { getControlInfo } from '../../data/controlCatalog';
import ControlIcon from '../ControlIcon/ControlIcon';
import {fitDockIcons} from '../../utils/positionLayout';
import {formatTimePreview} from '../../utils/widgetSizing';
import {selectedSystemMonitorMetrics, systemMonitorPreview} from '../../utils/systemMonitor';
import {useRuntimePermissions} from '../../context/useRuntimePermissions';
import './TouchBar.css';

const appIconCache = new Map();

function useAppIconInfos(bundleIds, native) {
  const key = bundleIds.join('|');
  const [tick, setTick] = useState(0);
  useEffect(() => {
    if (!native || !bundleIds.length) return undefined;
    let cancelled = false;
    const missing = bundleIds.filter(id => id && !appIconCache.has(id));
    if (!missing.length) return undefined;
    Promise.all(missing.map(async id => {
      try {
        const res = await fetch('/api/profile-icon?bundleId=' + encodeURIComponent(id));
        const data = await res.json();
        if (res.ok && data?.success) appIconCache.set(id, {name: data.name || id, iconData: data.iconData || ''});
        else appIconCache.set(id, {name: id.split('.').pop() || id, iconData: ''});
      } catch {
        appIconCache.set(id, {name: id.split('.').pop() || id, iconData: ''});
      }
    })).then(() => {
      if (!cancelled) setTick(t => t + 1);
    });
    return () => { cancelled = true; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, native]);
  void tick;
  return bundleIds.map(id => ({bundleId: id, ...(appIconCache.get(id) || {name: id.split('.').pop() || id, iconData: ''})}));
}

// Get display content for an item based on its type
function getItemDisplay(item, definition) {
  const type = item.type;

  // Handle items with custom images
  if (item.image?.base64) {
    return { type: 'image', content: `data:image/png;base64,${item.image.base64}` };
  }

  // Handle items with custom titles (preserve icon+label rendering for appButton and quickShortcut)
  if (item.title && item.title.trim() && type !== 'appButton' && type !== 'quickShortcut') {
    return { type: 'text', content: item.title };
  }

  if (item.image?.studioSymbol) return {type:'icon', controlType:item.image.studioSymbol};

  // Type-specific displays
  switch (type) {
    case 'escape':
      return { type: 'text', content: 'esc' };
    case 'exitTouchbar':
      return { type: 'icon', controlType: type };
    case 'brightnessUp':
      return { type: 'icon', controlType: type };
    case 'brightnessDown':
      return { type: 'icon', controlType: type };
    case 'brightness':
      return { type: 'icon', controlType: type };
    case 'illuminationUp':
      return { type: 'icon', controlType: type };
    case 'illuminationDown':
      return { type: 'icon', controlType: type };
    case 'volumeUp':
      return { type: 'icon', controlType: type };
    case 'volumeDown':
      return { type: 'icon', controlType: type };
    case 'volume':
      return { type: 'icon', controlType: type };
    case 'mute':
      return { type: 'icon', controlType: type };
    case 'delete':
      return { type: 'text', content: 'del' };
    case 'sleep':
      return { type: 'icon', controlType: type };
    case 'displaySleep':
      return { type: 'icon', controlType: type };
    case 'previous':
      return { type: 'icon', controlType: type };
    case 'play':
      return { type: 'icon', controlType: type };
    case 'next':
      return { type: 'icon', controlType: type };
    case 'battery':
      return { type: 'text', content: '—%' };
    case 'timeButton':
      return { type: 'text', content: formatTimePreview(item.formatTemplate || 'HH:mm', item.timeZone) };
    case 'weather':
    case 'yandexWeather':
      return { type: 'sample', controlType: type, content: 'Weather' };
    case 'cpu':
      return { type: 'sample', controlType: type, content: '100%' };
    case 'ramUsage':
      return { type: 'sample', controlType: type, content: '100%' };
    case 'gpuUsage':
      return { type: 'sample', controlType: type, content: '100%' };
    case 'boardTemperature':
      return { type: 'sample', controlType: type, content: 'Board —' };
    case 'cpuTemperature':
      return { type: 'sample', controlType: type, content: '130°C' };
    case 'systemMonitor':
      return { type: 'sample', controlType: type, content: systemMonitorPreview(item).join(' · ') };
    case 'currency':
      return { type: 'text', content: `${item.from || 'BTC'}→${item.to || 'USD'}` };
    case 'music':
      return { type: 'sample', controlType: type, content: 'Song — Artist' };
    case 'dock':
      return { type: 'dock' };
    case 'appButton':
      return { type: 'appButton' };
    case 'appBlock':
      return { type: 'appBlock' };
    case 'windowSnap':
      return item.mode && item.mode !== 'strip'
        ? { type: 'icon', controlType: 'windowSnap' }
        : { type: 'sample', controlType: 'windowSnap', content: 'Snap' };
    case 'micMute':
      return { type: 'icon', controlType: 'micMute' };
    case 'audioOutput':
      return { type: 'sample', controlType: 'audioOutput', content: 'Output' };
    case 'quickShortcut':
      return { type: 'sample', controlType: 'quickShortcut', content: item.title?.trim() || item.shortcut?.trim() || 'Shortcut' };
    case 'nightShift':
      return { type: 'icon', controlType: type };
    case 'dnd':
      return { type: 'icon', controlType: type };
    case 'darkMode':
      return { type: 'icon', controlType: type };
    case 'pomodoro':
      return { type: 'sample', controlType: type, content: 'Focus' };
    case 'network':
      return { type: 'sample', controlType: type, content: 'Network' };
    case 'inputsource':
      return { type: 'icon', controlType: type };
    case 'upnext':
      return { type: 'sample', controlType: type, content: 'Up next · 10:30' };
    case 'close':
      return { type: 'icon', controlType: type };
    case 'group':
      return { type: 'group', content: item.title || 'Group', count: item.items?.length || 0 };
    case 'swipe':
      return { type: 'icon', controlType: type };
    case 'staticButton':
    case 'appleScriptTitledButton':
    case 'shellScriptTitledButton':
      return { type: 'text', content: item.title || definition?.defaultTitle || 'Button' };
    default:
      return { type: 'text', content: definition?.defaultTitle || type };
  }
}

export default function TouchBarItem({ item, isSelected, onSelect, onContextMenu, dragScale = 1 }) {
  const {native} = useRuntimePermissions();
  const definition = getElementDefinition(item.type);
  const previewBundleIds = item.type === 'appButton'
    ? (item.bundleId?.trim() ? [item.bundleId.trim()] : [])
    : item.type === 'appBlock' && Array.isArray(item.apps)
      ? item.apps.filter(id => typeof id === 'string' && id.trim()).map(id => id.trim())
      : [];
  const appInfos = useAppIconInfos(previewBundleIds, native);

  const {
    attributes,
    listeners,
    setNodeRef,
    transform,
    transition,
    isDragging,
  } = useSortable({ id: item.id });

  const handleKeyDown = (e) => {
    if (e.key === 'Enter' && !e.shiftKey && !isDragging) {
      e.preventDefault();
      onSelect();
      return;
    }
    listeners?.onKeyDown?.(e);
  };

  const style = {
    transform: CSS.Transform.toString(transform ? {...transform, x:transform.x / dragScale, y:transform.y / dragScale} : transform),
    transition,
    opacity: isDragging ? 0.5 : 1,
  };

  if (!definition) {
    return (
      <div
        ref={setNodeRef}
        style={style}
        className={`touchbar-item unknown ${isSelected ? 'selected' : ''}`}
        onClick={onSelect}
        onContextMenu={onContextMenu}
        {...attributes}
        {...listeners}
        onKeyDown={handleKeyDown}
      >
        <span className="touchbar-item-title">Unknown: {item.type}</span>
      </div>
    );
  }

  // Get display info
  const display = getItemDisplay(item, definition);

  // Determine if this is a slider type
  const isSlider = display.type === 'slider';

  // Determine if this is a group
  const isGroup = item.type === 'group';

  // Build class names
  const classNames = [
    'touchbar-item',
    `type-${item.type}`,
    isSelected ? 'selected' : '',
    isDragging ? 'dragging' : '',
    (item.bordered ?? (item.type !== 'timeButton')) === false ? 'no-border' : '',
    item.align ? `align-${item.align}` : '',
    isSlider ? 'slider' : '',
    isGroup ? 'group' : '',
    item.type === 'dock' && item.autoResize !== false ? 'auto-resized' : '',
  ].filter(Boolean).join(' ');

  // Inline styles for custom properties
  const itemStyle = {
    ...style,
    width: Number.isFinite(item.width) ? `${item.width}px` : undefined,
    backgroundColor: validColor(item.background) ? item.background : undefined,
  };

  // Render content based on display type
  const renderContent = () => {
    // Image display
    if (display.type === 'image') {
      return (
        <div className="touchbar-item-image">
          <img src={display.content} alt="" />
        </div>
      );
    }

    // Slider display
    if (display.type === 'slider') {
      return (
        <>
          <ControlIcon type={display.controlType} className="slider-icon" />
          <div className="slider-indicator">
            <div className="slider-track"></div>
          </div>
        </>
      );
    }

    // Dynamic values are illustrative labels, never fabricated live readings.
    if (display.type === 'sample') {
      return (
        <>
          <ControlIcon type={display.controlType} className="touchbar-icon" />
          <span className="touchbar-item-title">{display.content}</span>
        </>
      );
    }

    // Group display
    if (display.type === 'group') {
      return (
        <>
          <span className="touchbar-item-title">{display.content}</span>
          {display.count > 0 && (
            <span className="group-count">{display.count}</span>
          )}
        </>
      );
    }

    // Single App display
    if (display.type === 'appButton') {
      const info = appInfos[0];
      if (!info) {
        return (
          <>
            <ControlIcon type="appButton" className="touchbar-icon" />
            {item.showLabel && <span className="touchbar-item-title">App</span>}
          </>
        );
      }
      const label = item.title?.trim() || info.name;
      return (
        <>
          {info.iconData
            ? <img src={info.iconData} alt={label} style={{width: 24, height: 24, borderRadius: 5, flexShrink: 0}} />
            : <ControlIcon type="appButton" className="touchbar-icon" />}
          {item.showLabel && <span className="touchbar-item-title">{label}</span>}
        </>
      );
    }

    // App Block display
    if (display.type === 'appBlock') {
      if (!appInfos.length) {
        return (
          <>
            <ControlIcon type="appBlock" className="touchbar-icon" />
            <span className="touchbar-item-title">App block</span>
          </>
        );
      }
      const {iconSize: fittedIconSize, itemSpacing: fittedItemSpacing} = fitDockIcons(
        Number.isFinite(item.width) ? item.width : 140,
        appInfos.length,
        28,
        2,
      );
      return (
        <div className="dock-preview" style={{gap: fittedItemSpacing}}>
          {appInfos.map((app, index) => (
            <span key={app.bundleId || `block-app-${index}`} className="dock-app"
              title={app.name} style={{width: fittedIconSize}}>
              {app.iconData
                ? <img src={app.iconData} alt={app.name} />
                : <ControlIcon type="appButton" className="touchbar-icon" />}
            </span>
          ))}
        </div>
      );
    }

    // Dock display
    if (display.type === 'dock') {
      const apps = item.dockApps || [];
      if (!apps.length) return <span className="touchbar-item-title">Dock</span>;
      const iconSize = Number(item.dockIconSize) || 32;
      const {iconSize: fittedIconSize, itemSpacing: fittedItemSpacing} = fitDockIcons(
        Number.isFinite(item.width) ? item.width : 200,
        apps.length,
        iconSize,
        Number.isFinite(Number(item.dockItemSpacing)) ? Number(item.dockItemSpacing) : 1,
      );
      return (
        <div className="dock-preview" style={{gap: fittedItemSpacing}}>
          {apps.map((app, index) => (
            <span key={app.bundleId || `dock-app-${index}`} className={`dock-app${app.running ? ' active' : ''}`}
              title={app.name} style={{width: fittedIconSize}}>
              <img src={app.iconData} alt={app.name}/>
            </span>
          ))}
        </div>
      );
    }

    // Icon display
    if (display.type === 'icon') {
      return <ControlIcon type={display.controlType} className="touchbar-icon" />;
    }

    // Default text display
    return <span className="touchbar-item-title">{display.content}</span>;
  };

  return (
    <div
      ref={setNodeRef}
      style={itemStyle}
      className={classNames}
      onClick={onSelect}
      onContextMenu={onContextMenu}
      title={item.type === 'systemMonitor'
        ? `${item.runtimePreview ? 'Live readings from the current Touch Bar' : 'Illustrative preview only'}; selected readings: ${selectedSystemMonitorMetrics(item).map(metric => ({cpu:'CPU usage',gpu:'GPU usage',memory:'Memory usage',temperature:'CPU temperature'})[metric]).join(', ') || 'none'}`
        : item.type === 'battery' ? 'Battery percentage appears on the physical Touch Bar' : ['cpu', 'ramUsage', 'gpuUsage', 'boardTemperature', 'cpuTemperature'].includes(item.type) ? 'Illustrative preview only' : undefined}
      {...attributes}
      {...listeners}
      onKeyDown={handleKeyDown}
      aria-label={`${getControlInfo(item.type,item)?.label || definition.label}${item.title ? `: ${item.title}` : item.type === 'systemMonitor' ? `: ${selectedSystemMonitorMetrics(item).join(', ') || 'icon only'}` : ''} — ${item.type === 'systemMonitor' && item.runtimePreview ? 'live readings from the current Touch Bar' : 'editor preview'}`}
    >
      {renderContent()}
      {isSelected && <div className="selection-indicator" />}
    </div>
  );
}
