import { createElement } from './elementDefinitions.js';
import { getControlInfo } from './controlCatalog.js';
import { sessionButton } from '../utils/launchSession.js';

export const STARTER_PRESETS = [
  {
    id: 'minimalist',
    name: 'Minimalist',
    tagline: 'Files, media, audio, and clock — clean everyday essentials.',
    touchBarTagline: 'Media, audio output, battery, and clock — clean everyday essentials.',
    badge: 'Zero permissions',
    icons: ['notchFileShelf', 'music', 'audioOutput', 'timeButton'],
    touchBarIcons: ['music', 'audioOutput', 'battery', 'timeButton'],
  },
  {
    id: 'student',
    name: 'Study',
    tagline: 'Study opens Notes, plus a focus timer, scratchpad, and quick conversion.',
    touchBarTagline: 'Study opens Notes, plus a focus timer, media, and Do Not Disturb.',
    badge: 'Focus & notes',
    icons: ['study', 'pomodoro', 'notchScratchpad', 'notchConvert'],
    touchBarIcons: ['study', 'pomodoro', 'music', 'dnd'],
  },
  {
    id: 'calls',
    name: 'Calls & Remote Work',
    tagline: 'Work opens Calendar, plus meeting mode, mic mute and app mixer.',
    touchBarTagline: 'Mic mute, volume slider, audio output, and upcoming events.',
    badge: 'Meetings & audio',
    icons: ['notchMeetingMode', 'micMute', 'notchAppVolume', 'audioOutput'],
    touchBarIcons: ['micMute', 'volume', 'audioOutput', 'upnext'],
  },
  {
    id: 'creator',
    name: 'Creator',
    tagline: 'Window snapping, color picker, system monitor, and CPU guard.',
    touchBarTagline: 'Window snapping, color picker, sliders, and system monitor.',
    badge: 'Pro controls',
    icons: ['windowSnap', 'notchColorPicker', 'systemMonitor', 'notchRunawayAlert'],
    touchBarIcons: ['windowSnap', 'notchColorPicker', 'volume', 'systemMonitor'],
  },
];

const BUILDERS = {
  minimalist(includeNotch) {
    if (includeNotch) {
      return [
        createElement('notchProfile', { notchZone: 'leftWing', width: 106 }),
        createElement('notchFileShelf', { notchZone: 'leftWing', width: 168 }),
        createElement('notchAirDrop', { notchZone: 'rightWing', width: 84 }),
        createElement('notchClipboard', { notchZone: 'rightWing', width: 88 }),
        createElement('music', { align: 'left', width: 152 }),
        createElement('audioOutput', { align: 'center', width: 112 }),
        createElement('notchKeepAwake', { align: 'center', width: 86 }),
        createElement('battery', { align: 'right' }),
        createElement('timeButton', { align: 'right', formatTemplate: 'HH:mm' }),
      ];
    }
    return [
      createElement('escape', { align: 'left', width: 64 }),
      createElement('music', { align: 'left', width: 152 }),
      createElement('audioOutput', { align: 'center', width: 112 }),
      createElement('battery', { align: 'right' }),
      createElement('timeButton', { align: 'right', formatTemplate: 'HH:mm' }),
    ];
  },

  student(includeNotch) {
    if (includeNotch) {
      return [
        createElement('notchProfile', { notchZone: 'leftWing', width: 106 }),
        createElement('notchPin', { notchZone: 'leftWing', width: 36 }),
        createElement('notchFileShelf', { notchZone: 'leftWing', width: 168 }),
        createElement('notchScratchpad', { notchZone: 'rightWing', width: 84 }),
        createElement('notchAirDrop', { notchZone: 'rightWing', width: 84 }),
        createElement('notchClipboard', { notchZone: 'rightWing', width: 88 }),
        createElement('staticButton', { ...sessionButton('Study', ['com.apple.Notes']), align: 'left', width: 88 }),
        createElement('pomodoro', { align: 'left' }),
        createElement('music', { align: 'center', width: 152 }),
        createElement('notchKeepAwake', { align: 'center', width: 86 }),
        createElement('notchConvert', { align: 'right', width: 88 }),
        createElement('battery', { align: 'right' }),
        createElement('timeButton', { align: 'right', formatTemplate: 'HH:mm' }),
      ];
    }
    return [
      createElement('escape', { align: 'left', width: 64 }),
      createElement('staticButton', { ...sessionButton('Study', ['com.apple.Notes']), align: 'left', width: 88 }),
      createElement('pomodoro', { align: 'left' }),
      createElement('music', { align: 'center', width: 152 }),
      createElement('dnd', { align: 'right' }),
      createElement('timeButton', { align: 'right', formatTemplate: 'HH:mm' }),
    ];
  },

  calls(includeNotch) {
    if (includeNotch) {
      return [
        createElement('notchProfile', { notchZone: 'leftWing', width: 106 }),
        createElement('notchPin', { notchZone: 'leftWing', width: 36 }),
        createElement('notchFileShelf', { notchZone: 'leftWing', width: 168 }),
        createElement('notchAirDrop', { notchZone: 'rightWing', width: 84 }),
        createElement('notchMeetingMode', { notchZone: 'rightWing', width: 96 }),
        createElement('notchClipboard', { notchZone: 'rightWing', width: 88 }),
        createElement('staticButton', { ...sessionButton('Work', ['com.apple.iCal']), align: 'left', width: 84 }),
        createElement('micMute', { align: 'left', width: 44 }),
        createElement('notchAppVolume', { align: 'center', width: 88 }),
        createElement('audioOutput', { align: 'center', width: 112 }),
        createElement('upnext', { align: 'center', width: 148 }),
        createElement('notchKeepAwake', { align: 'right', width: 86 }),
        createElement('timeButton', { align: 'right', formatTemplate: 'HH:mm' }),
      ];
    }
    return [
      createElement('escape', { align: 'left', width: 64 }),
      createElement('micMute', { align: 'left', width: 44 }),
      createElement('volume', { align: 'center', width: 44 }),
      createElement('audioOutput', { align: 'center', width: 112 }),
      createElement('upnext', { align: 'center', width: 148 }),
      createElement('timeButton', { align: 'right', formatTemplate: 'HH:mm' }),
    ];
  },

  creator(includeNotch) {
    if (includeNotch) {
      return [
        createElement('notchProfile', { notchZone: 'leftWing', width: 106 }),
        createElement('notchPin', { notchZone: 'leftWing', width: 36 }),
        createElement('notchFileShelf', { notchZone: 'leftWing', width: 168 }),
        createElement('notchAirDrop', { notchZone: 'rightWing', width: 84 }),
        createElement('notchClipboard', { notchZone: 'rightWing', width: 88 }),
        createElement('notchMiniMedia', { notchZone: 'rightWing', width: 126 }),
        createElement('windowSnap', { align: 'left', mode: 'strip', width: 142 }),
        createElement('notchColorPicker', { align: 'left', width: 84 }),
        createElement('notchAppVolume', { align: 'center', width: 88 }),
        createElement('systemMonitor', { align: 'center', metrics: ['cpu', 'memory', 'temperature'] }),
        createElement('notchRunawayAlert', { align: 'right', width: 86 }),
        createElement('notchKeepAwake', { align: 'right', width: 86 }),
      ];
    }
    return [
      createElement('escape', { align: 'left', width: 64 }),
      createElement('windowSnap', { align: 'left', mode: 'strip', width: 142 }),
      createElement('notchColorPicker', { align: 'center', width: 84 }),
      createElement('volume', { align: 'center', width: 44 }),
      createElement('brightness', { align: 'center', width: 44 }),
      createElement('systemMonitor', { align: 'right', metrics: ['cpu', 'memory', 'temperature'] }),
      createElement('timeButton', { align: 'right', formatTemplate: 'HH:mm' }),
    ];
  },
};

export function buildStarterPresetItems(
  presetId,
  { deviceMode = 'notch', showNotchFeatures = true } = {},
) {
  const includeNotch = deviceMode === 'notch' && showNotchFeatures;
  const builder = BUILDERS[presetId] || BUILDERS.minimalist;
  return builder(includeNotch);
}

function previewEntryForItem(item) {
  const isSession = item.type === 'staticButton' && item.actions?.[0]?.action === 'launchSession';
  if (isSession) {
    const label = item.title?.trim() || 'Session';
    return {
      type: item.type,
      iconKey: label.toLowerCase().includes('study') ? 'study' : 'work',
      label,
    };
  }
  const info = getControlInfo(item.type, item);
  return {
    type: item.type,
    iconKey: item.type,
    label: info?.label || item.title?.trim() || item.type.replace(/^notch/, ''),
  };
}

export function getStarterPresetPreview(
  presetId,
  { deviceMode = 'notch', showNotchFeatures = true } = {},
) {
  const items = buildStarterPresetItems(presetId, { deviceMode, showNotchFeatures });
  const leftWing = items.filter((item) => item.notchZone === 'leftWing').map(previewEntryForItem);
  const rightWing = items.filter((item) => item.notchZone === 'rightWing').map(previewEntryForItem);
  const mainRow = items.filter((item) => !item.notchZone).map(previewEntryForItem);
  return {
    leftWing,
    rightWing,
    mainRow,
    totalCount: items.length,
    hasWings: leftWing.length > 0 || rightWing.length > 0,
  };
}
