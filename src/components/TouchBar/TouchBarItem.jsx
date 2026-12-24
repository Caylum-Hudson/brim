import {useEffect, useState} from 'react';
import {validColor} from '../../utils/workspaceValidation.js';
import { useSortable } from '@dnd-kit/sortable';
import { CSS } from '@dnd-kit/utilities';
import { getElementDefinition } from '../../data/elementDefinitions';
import { getControlInfo } from '../../data/controlCatalog';
import WidgetSymbol from '../WidgetSymbol';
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

const NOTCH_ITEM_META = {
  notchProfile: { label: 'Profile', iconOnly: false },
  notchPin: { label: 'Pin', iconOnly: true },
  notchFileShelf: { label: 'Drop files', iconOnly: false },
  notchAirDrop: { label: 'AirDrop', iconOnly: false },
  notchScratchpad: { label: 'Note', iconOnly: false },
  notchMirror: { label: 'Mirror', iconOnly: false },
  notchClipboard: { label: 'Clips', iconOnly: false },
  notchMiniMedia: { label: 'Mini media', iconOnly: false },
  notchRecentTray: { label: 'Recent', iconOnly: false },
  notchAppVolume: { label: 'Mixer', iconOnly: false },
  notchKeepAwake: { label: 'Awake', iconOnly: false },
  notchRunawayAlert: { label: 'CPU Guard', iconOnly: false },
  notchMeetingMode: { label: 'Meet', iconOnly: false },
  notchColorPicker: { label: 'Color', iconOnly: false },
  notchConvert: { label: 'Convert', iconOnly: false },
};

function NotchItemIcon({ type }) {
  const props = {
    width: 13,
    height: 13,
    viewBox: '0 0 16 16',
    fill: 'none',
    stroke: 'currentColor',
    strokeWidth: 1.5,
    strokeLinecap: 'round',
    strokeLinejoin: 'round',
    'aria-hidden': true,
  };
  switch (type) {
    case 'notchProfile':
      return <ControlIcon type="notchProfile" className="touchbar-icon" />;
    case 'notchPin':
      return (
        <svg {...props}>
          <path d="M6 2.5h4l-.6 4 2.1 2v1.2H4.5V8.5l2.1-2L6 2.5z" />
          <path d="M8 9.7v4" />
        </svg>
      );
    case 'notchFileShelf':
      return (
        <svg {...props}>
          <path d="M2.5 9.25v3a1.5 1.5 0 0 0 1.5 1.5h8a1.5 1.5 0 0 0 1.5-1.5v-3" />
          <path d="M8 2.5v6.75" />
          <path d="m5.5 6.75 2.5 2.5 2.5-2.5" />
        </svg>
      );
    case 'notchAirDrop':
      return (
        <svg {...props}>
          <circle cx="8" cy="8.5" r="1.2" fill="currentColor" stroke="none" />
          <path d="M5.4 10.9a3.5 3.5 0 1 1 5.2 0" />
          <path d="M3.3 12.8a6 6 0 1 1 9.4 0" />
        </svg>
      );
    case 'notchScratchpad':
      return (
        <svg {...props}>
          <rect x="3" y="2.5" width="10" height="11" rx="2" />
          <path d="M5.75 6h4.5M5.75 8.5h4.5M5.75 11h2.75" />
        </svg>
      );
    case 'notchMirror':
      return (
        <svg {...props}>
          <rect x="2.25" y="4" width="11.5" height="8.5" rx="2" />
          <circle cx="8" cy="8.25" r="2.2" />
        </svg>
      );
    case 'notchClipboard':
      return (
        <svg {...props}>
          <rect x="3.25" y="3.5" width="9.5" height="10.25" rx="1.75" />
          <path d="M6 3.5v-.75a1 1 0 0 1 1-1h2a1 1 0 0 1 1 1v.75" />
          <path d="M5.75 7.5h4.5M5.75 10h3" />
        </svg>
      );
    case 'notchMiniMedia':
      return (
        <svg {...props}>
          <path d="M6.25 11.75V4.5l6.5-1.5v7.25" />
          <circle cx="4.75" cy="11.75" r="1.5" />
          <circle cx="11.25" cy="10.25" r="1.5" />
        </svg>
      );
    case 'notchRecentTray':
      return (
        <svg {...props}>
          <rect x="2.25" y="4.5" width="9.5" height="8" rx="1.5" />
          <path d="M4.75 4.5V3.5a1 1 0 0 1 1-1h7a1 1 0 0 1 1 1v6a1 1 0 0 1-1 1h-1" />
          <path d="m4.25 10.5 2-2 1.75 1.75 1.25-1.25 1.5 1.5" />
        </svg>
      );
    case 'notchAppVolume':
      return (
        <svg {...props}>
          <path d="M3 4.5h10M3 8h10M3 11.5h10" />
          <circle cx="6" cy="4.5" r="1.25" fill="currentColor" stroke="none" />
          <circle cx="10.5" cy="8" r="1.25" fill="currentColor" stroke="none" />
          <circle cx="7.5" cy="11.5" r="1.25" fill="currentColor" stroke="none" />
        </svg>
      );
    case 'notchKeepAwake':
      return (
        <svg {...props}>
          <path d="M3 6h7.5v4.5a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3V6Z" />
          <path d="M10.5 7h1.25a1.5 1.5 0 0 1 0 3H10.5" />
          <path d="M5 3.5c0-.6.5-.9.5-1.5M8 3.5c0-.6.5-.9.5-1.5" />
        </svg>
      );
    case 'notchRunawayAlert':
      return (
        <svg {...props}>
          <path d="M8.5 2.25c1.5 2 3.5 3.75 3.5 6.5a4 4 0 1 1-8 0c0-1.6.75-3 1.75-4 .1 1.1.75 1.75 1.5 1.75 0-1.75.5-3.25 1.25-4.25Z" />
        </svg>
      );
    case 'notchMeetingMode':
      return (
        <svg {...props}>
          <rect x="2" y="4.25" width="8.5" height="7.5" rx="1.6" />
          <path d="m10.5 6.75 3.5-2v6.5l-3.5-2" />
        </svg>
      );
    case 'notchColorPicker':
      return (
        <svg {...props}>
          <path d="m10.5 2.5 3 3-1.4 1.4-1-1-5.1 5.1H3.5V8.5l5.1-5.1-1-1L9 1l1.5 1.5Z" />
          <path d="M2.5 13.5 4.25 11.75" />
        </svg>
      );
    case 'notchConvert':
      return (
        <svg {...props}>
          <path d="M13 5.5H3m0 0 2.5-2.5M3 5.5 5.5 8" />
          <path d="M3 10.5h10m0 0L10.5 8M13 10.5 10.5 13" />
        </svg>
      );
    default:
      return null;
  }
}

// Get display content for an item based on its type
function getItemDisplay(item, definition) {
  const type = item.type;
  const notchMeta = Object.hasOwn(NOTCH_ITEM_META, type) ? NOTCH_ITEM_META[type] : null;

  // Handle items with custom images
  if (item.image?.base64) {
    return { type: 'image', content: `data:image/png;base64,${item.image.base64}` };
  }

  // Handle items with custom titles (preserve icon+label rendering for appButton, quickShortcut, and notch* items)
  if (item.title && item.title.trim() && type !== 'appButton' && type !== 'quickShortcut' && !notchMeta) {
    return { type: 'text', content: item.title };
  }

  if (notchMeta) {
    const customTitle = item.title?.trim();
    return {
      type: 'notch',
      notchType: type,
      iconOnly: notchMeta.iconOnly && !customTitle,
      content: customTitle || notchMeta.label,
    };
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

export default function TouchBarItem({ item, isSelected, onSelect, onContextMenu, dragScale = 1, inNotchWing = false }) {
  const {native} = useRuntimePermissions();
  const definition = getElementDefinition(item.type);
  const notchMeta = Object.hasOwn(NOTCH_ITEM_META, item.type) ? NOTCH_ITEM_META[item.type] : null;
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

  if (!definition && !notchMeta) {
    return (
      <div
        ref={setNodeRef}
        style={style}
        className={`touchbar-item unknown ${inNotchWing ? 'in-notch-wing' : ''} ${isSelected ? 'selected' : ''}`}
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
    inNotchWing ? 'in-notch-wing' : '',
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
    width: !inNotchWing && Number.isFinite(item.width) ? `${item.width}px` : undefined,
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

    // Notch wing module display
    if (display.type === 'notch') {
      return (
        <>
          <span className="notch-item-icon"><NotchItemIcon type={display.notchType} /></span>
          {!display.iconOnly && <span className="touchbar-item-title">{display.content}</span>}
        </>
      );
    }

    // Icon display
    if (display.type === 'icon') {
      if (['previous','play','next'].includes(display.controlType)) {
        return <span className="media-legend"><WidgetSymbol name={display.controlType} size={16}/></span>;
      }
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
        : item.type === 'battery' ? 'Battery percentage appears on the physical Touch Bar' : ['cpu', 'ramUsage', 'gpuUsage', 'boardTemperature', 'cpuTemperature'].includes(item.type) ? 'Illustrative preview only' : notchMeta?.iconOnly ? (item.title?.trim() || notchMeta.label) : undefined}
      {...attributes}
      {...listeners}
      onKeyDown={handleKeyDown}
      aria-label={`${getControlInfo(item.type,item)?.label || definition?.label || notchMeta?.label || item.type}${item.title ? `: ${item.title}` : item.type === 'systemMonitor' ? `: ${selectedSystemMonitorMetrics(item).join(', ') || 'icon only'}` : ''} — ${item.type === 'systemMonitor' && item.runtimePreview ? 'live readings from the current Touch Bar' : 'editor preview'}`}
    >
      {renderContent()}
      {isSelected && <div className="selection-indicator" />}
    </div>
  );
}
