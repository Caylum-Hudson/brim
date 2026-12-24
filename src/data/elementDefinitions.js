// Complete MTMR Element Definitions
// Based on https://github.com/Toxblh/MTMR

function shortcut(key, label, keycode, modifiers) {
  return {
    key, label, type: 'staticButton', category: 'buttons',
    defaultProps: {
      title: '', width: 52, image: {studioSymbol: key},
      actions: [{trigger: 'singleTap', action: 'keyPress', keycode, modifiers}],
    },
  };
}

export const elementCategories = {
  buttons: {
    label: 'Buttons',
    description: 'Basic system buttons',
  },
  plugins: {
    label: 'Native Plugins',
    description: 'Built-in functionality plugins',
  },
  media: {
    label: 'Media Keys',
    description: 'Media playback controls',
  },
  custom: {
    label: 'Custom Elements',
    description: 'Scriptable and static buttons',
  },
  sliders: {
    label: 'Sliders',
    description: 'Interactive slider controls',
  },
  special: {
    label: 'Special',
    description: 'Groups, gestures, and special items',
  },
};

export const elementTypes = {
  // Basic Buttons
  escape: {
    type: 'escape',
    category: 'buttons',
    label: 'Escape',
    icon: 'esc',
    defaultTitle: 'esc',
    defaultProps: {
      width: 64,
      align: 'left',
    },
  },
  exitTouchbar: {
    type: 'exitTouchbar',
    category: 'buttons',
    label: 'Exit TouchBar',
    icon: '←',
    defaultTitle: '←',
    defaultProps: {
      align: 'left',
      bordered: false,
    },
  },
  brightnessUp: {
    type: 'brightnessUp',
    category: 'buttons',
    label: 'Brightness Up',
    icon: '☀️',
    defaultTitle: '',
    defaultProps: {
      width: 36,
    },
  },
  brightnessDown: {
    type: 'brightnessDown',
    category: 'buttons',
    label: 'Brightness Down',
    icon: '🔅',
    defaultTitle: '',
    defaultProps: {
      width: 36,
    },
  },
  illuminationUp: {
    type: 'illuminationUp',
    category: 'buttons',
    label: 'Keyboard Illumination Up',
    icon: '💡',
    defaultTitle: '',
    defaultProps: {
      width: 36,
    },
  },
  illuminationDown: {
    type: 'illuminationDown',
    category: 'buttons',
    label: 'Keyboard Illumination Down',
    icon: '🔅',
    defaultTitle: '',
    defaultProps: {
      width: 36,
    },
  },
  volumeUp: {
    type: 'volumeUp',
    category: 'buttons',
    label: 'Volume Up',
    icon: '🔊',
    defaultTitle: '',
    defaultProps: {
      width: 36,
    },
  },
  volumeDown: {
    type: 'volumeDown',
    category: 'buttons',
    label: 'Volume Down',
    icon: '🔉',
    defaultTitle: '',
    defaultProps: {
      width: 36,
    },
  },
  mute: {
    type: 'mute',
    category: 'buttons',
    label: 'Mute',
    icon: '🔇',
    defaultTitle: '',
    defaultProps: {
      width: 36,
    },
  },
  delete: {
    type: 'delete',
    category: 'buttons',
    label: 'Delete',
    icon: '⌦',
    defaultTitle: 'del',
    defaultProps: {},
  },
  sleep: {
    type: 'sleep',
    category: 'buttons',
    label: 'Sleep',
    icon: '☕️',
    defaultTitle: '',
    defaultProps: {
      width: 38,
    },
  },
  displaySleep: {
    type: 'displaySleep',
    category: 'buttons',
    label: 'Display Sleep',
    icon: '💤',
    defaultTitle: '💤',
    defaultProps: {},
  },

  // Native Plugins
  timeButton: {
    key: 'timeButton',
    type: 'timeButton',
    category: 'plugins',
    label: 'Time Button',
    icon: '🕐',
    defaultTitle: '',
    defaultProps: {
      formatTemplate: 'HH:mm',
      locale: 'en_US',
      timeZone: '',
    },
    properties: ['formatTemplate', 'locale', 'timeZone'],
  },
  dateButton: {
    key: 'dateButton',
    type: 'timeButton',
    category: 'plugins',
    label: 'Date Button',
    icon: '📅',
    defaultTitle: '',
    defaultProps: {
      formatTemplate: 'MMM d',
      locale: 'en_US',
      timeZone: '',
    },
    properties: ['formatTemplate', 'locale', 'timeZone'],
  },
  battery: {
    type: 'battery',
    category: 'plugins',
    label: 'Battery',
    icon: '🔋',
    defaultTitle: '',
    defaultProps: {},
  },
  cpu: {
    type: 'cpu',
    category: 'plugins',
    label: 'CPU',
    icon: '💻',
    defaultTitle: '',
    defaultProps: {},
  },
  ramUsage: {
    type: 'ramUsage',
    category: 'plugins',
    label: 'RAM Usage',
    icon: 'memorychip',
    defaultTitle: 'RAM —',
    defaultProps: {},
  },
  gpuUsage: {
    type: 'gpuUsage',
    category: 'plugins',
    label: 'GPU Usage',
    icon: 'display',
    defaultTitle: 'GPU —',
    defaultProps: {},
  },
  boardTemperature: {
    type: 'boardTemperature',
    category: 'plugins',
    label: 'Motherboard Temperature',
    icon: 'thermometer.medium',
    defaultTitle: 'Board —',
    defaultProps: {},
  },
  cpuTemperature: {
    type: 'cpuTemperature',
    category: 'plugins',
    label: 'CPU Temperature',
    icon: 'thermometer.medium',
    defaultTitle: 'CPU —',
    defaultProps: {},
  },
  systemMonitor: {
    type: 'systemMonitor',
    category: 'plugins',
    label: 'System Monitor',
    icon: 'speedometer',
    defaultTitle: '',
    defaultProps: { metrics: ['cpu', 'gpu', 'memory', 'temperature'] },
    properties: ['metrics'],
  },
  currency: {
    type: 'currency',
    category: 'plugins',
    label: 'Currency',
    icon: '💱',
    defaultTitle: '',
    defaultProps: {
      refreshInterval: 600,
      from: 'BTC',
      to: 'USD',
      full: false,
    },
    properties: ['refreshInterval', 'from', 'to', 'full'],
  },
  weather: {
    type: 'weather',
    category: 'plugins',
    label: 'Weather',
    icon: '🌤',
    defaultTitle: '',
    defaultProps: {
      refreshInterval: 600,
      units: 'imperial',
      icon_type: 'text',
      api_key: '',
    },
    properties: ['refreshInterval', 'units', 'icon_type', 'api_key'],
  },
  yandexWeather: {
    type: 'yandexWeather',
    category: 'plugins',
    label: 'Yandex Weather',
    icon: '🌡',
    defaultTitle: '',
    defaultProps: {
      refreshInterval: 600,
    },
    properties: ['refreshInterval'],
  },
  inputsource: {
    type: 'inputsource',
    category: 'plugins',
    label: 'Input Source',
    icon: '⌨',
    defaultTitle: '',
    defaultProps: {
      width: 44,
    },
  },
  music: {
    type: 'music',
    category: 'plugins',
    label: 'Music',
    icon: '🎵',
    defaultTitle: '',
    defaultProps: {
      width: 152,
      refreshInterval: 5,
      disableMarquee: false,
    },
    properties: ['refreshInterval', 'disableMarquee'],
  },
  dock: {
    type: 'dock',
    category: 'plugins',
    label: 'Dock',
    icon: '🖥',
    defaultTitle: '',
    defaultProps: {
      width: 200,
      autoResize: true,
    },
    properties: ['filter', 'autoResize'],
  },
  appButton: {
    type: 'appButton',
    category: 'plugins',
    label: 'App',
    icon: 'app.badge',
    defaultTitle: '',
    defaultProps: {
      bundleId: '',
      showLabel: false,
      width: 44,
    },
    properties: ['bundleId', 'showLabel'],
  },
  appBlock: {
    type: 'appBlock',
    category: 'plugins',
    label: 'App block',
    icon: 'rectangle.grid.2x2',
    defaultTitle: '',
    defaultProps: {
      apps: [],
      autoResize: true,
    },
    properties: ['apps', 'autoResize'],
  },
  windowSnap: {
    type: 'windowSnap',
    category: 'plugins',
    label: 'Window snap',
    icon: 'rectangle.split.2x1',
    defaultTitle: '',
    defaultProps: {
      mode: 'strip',
      width: 142,
    },
    properties: ['mode'],
  },
  micMute: {
    type: 'micMute',
    category: 'plugins',
    label: 'Mic mute',
    icon: 'mic.fill',
    defaultTitle: '',
    defaultProps: {
      width: 44,
    },
  },
  audioOutput: {
    type: 'audioOutput',
    category: 'plugins',
    label: 'Audio output',
    icon: 'airpodspro',
    defaultTitle: '',
    defaultProps: {
      width: 112,
    },
  },
  quickShortcut: {
    type: 'quickShortcut',
    category: 'plugins',
    label: 'Shortcut',
    icon: 'bolt.fill',
    defaultTitle: '',
    defaultProps: {
      shortcut: '',
      title: '',
    },
    properties: ['shortcut', 'title'],
  },
  notchProfile: {
    type: 'notchProfile',
    category: 'plugins',
    label: 'Profile pill',
    icon: 'person.crop.circle',
    defaultTitle: '',
    defaultProps: {
      width: 112,
    },
  },
  notchPin: {
    type: 'notchPin',
    category: 'plugins',
    label: 'Pin notch',
    icon: 'pin.fill',
    defaultTitle: '',
    defaultProps: {
      width: 38,
    },
  },
  notchFileShelf: {
    type: 'notchFileShelf',
    category: 'plugins',
    label: 'File shelf',
    icon: 'tray.and.arrow.down.fill',
    defaultTitle: '',
    defaultProps: {
      width: 168,
    },
  },
  notchAirDrop: {
    type: 'notchAirDrop',
    category: 'plugins',
    label: 'AirDrop',
    icon: 'antenna.radiowaves.left.and.right',
    defaultTitle: '',
    defaultProps: {
      width: 88,
    },
  },
  notchScratchpad: {
    type: 'notchScratchpad',
    category: 'plugins',
    label: 'Scratchpad',
    icon: 'note.text',
    defaultTitle: '',
    defaultProps: {
      width: 84,
    },
  },
  notchMirror: {
    type: 'notchMirror',
    category: 'plugins',
    label: 'Camera mirror',
    icon: 'web.camera.fill',
    defaultTitle: '',
    defaultProps: {
      width: 88,
    },
  },
  notchClipboard: {
    type: 'notchClipboard',
    category: 'plugins',
    label: 'Clipboard',
    icon: 'list.clipboard.fill',
    defaultTitle: '',
    defaultProps: {
      width: 88,
    },
  },
  notchMiniMedia: {
    type: 'notchMiniMedia',
    category: 'plugins',
    label: 'Mini media',
    icon: 'playpause.fill',
    defaultTitle: '',
    defaultProps: {
      width: 126,
    },
  },
  notchRecentTray: {
    type: 'notchRecentTray',
    category: 'plugins',
    label: 'Recent tray',
    icon: 'photo.stack',
    defaultTitle: '',
    defaultProps: {
      width: 96,
    },
  },
  notchAppVolume: {
    type: 'notchAppVolume',
    category: 'plugins',
    label: 'App mixer',
    icon: 'slider.horizontal.3',
    defaultTitle: '',
    defaultProps: {
      width: 88,
    },
  },
  notchKeepAwake: {
    type: 'notchKeepAwake',
    category: 'plugins',
    label: 'Keep awake',
    icon: 'cup.and.saucer.fill',
    defaultTitle: '',
    defaultProps: {
      width: 86,
    },
  },
  notchRunawayAlert: {
    type: 'notchRunawayAlert',
    category: 'plugins',
    label: 'CPU guard',
    icon: 'flame.fill',
    defaultTitle: '',
    defaultProps: {
      width: 86,
    },
  },
  notchMeetingMode: {
    type: 'notchMeetingMode',
    category: 'plugins',
    label: 'Meeting mode',
    icon: 'video.fill',
    defaultTitle: '',
    defaultProps: {
      width: 96,
    },
  },
  notchColorPicker: {
    type: 'notchColorPicker',
    category: 'plugins',
    label: 'Color picker',
    icon: 'eyedropper',
    defaultTitle: '',
    defaultProps: {
      width: 84,
      align: 'center',
    },
  },
  notchConvert: {
    type: 'notchConvert',
    category: 'plugins',
    label: 'Quick convert',
    icon: 'arrow.left.arrow.right',
    defaultTitle: '',
    defaultProps: {
      width: 92,
      align: 'center',
    },
  },
  nightShift: {
    type: 'nightShift',
    category: 'plugins',
    label: 'Night Shift',
    icon: '🌙',
    defaultTitle: '',
    defaultProps: {
      width: 38,
    },
  },
  dnd: {
    type: 'dnd',
    category: 'plugins',
    label: 'Do Not Disturb',
    icon: '🔕',
    defaultTitle: '',
    defaultProps: {
      width: 38,
    },
  },
  darkMode: {
    type: 'darkMode',
    category: 'plugins',
    label: 'Dark Mode',
    icon: '🌓',
    defaultTitle: '',
    defaultProps: {
      width: 38,
    },
  },
  pomodoro: {
    type: 'pomodoro',
    category: 'plugins',
    label: 'Pomodoro',
    icon: '🍅',
    defaultTitle: '',
    defaultProps: {
      workTime: 1500,
      restTime: 300,
    },
    properties: ['workTime', 'restTime'],
  },
  network: {
    type: 'network',
    category: 'plugins',
    label: 'Network',
    icon: '📶',
    defaultTitle: '',
    defaultProps: {
      flip: false,
      units: 'dynamic',
    },
    properties: ['flip', 'units'],
  },
  upnext: {
    type: 'upnext',
    category: 'plugins',
    label: 'Up Next (Calendar)',
    icon: '📅',
    defaultTitle: '',
    defaultProps: {
      width: 175,
      from: 0,
      to: 12,
      maxToShow: 3,
      autoResize: false,
    },
    properties: ['from', 'to', 'maxToShow', 'autoResize'],
  },

  // Media Keys
  previous: {
    type: 'previous',
    category: 'media',
    label: 'Previous Track',
    icon: '⏮',
    defaultTitle: '⏮',
    defaultProps: {},
  },
  play: {
    type: 'play',
    category: 'media',
    label: 'Play/Pause',
    icon: '▶️',
    defaultTitle: '▶',
    defaultProps: {},
  },
  next: {
    type: 'next',
    category: 'media',
    label: 'Next Track',
    icon: '⏭',
    defaultTitle: '⏭',
    defaultProps: {},
  },

  // Custom Elements
  staticButton: {
    type: 'staticButton',
    category: 'custom',
    label: 'Static Button',
    icon: '🔘',
    defaultTitle: 'Button',
    defaultProps: {
      title: 'Button',
    },
    properties: ['title'],
    supportsActions: true,
  },
  spotlight: shortcut('spotlight', 'Spotlight', 49, ['command']),
  captureArea: shortcut('captureArea', 'Capture area', 21, ['command', 'shift']),
  missionControl: shortcut('missionControl', 'Mission Control', 126, ['control']),
  appWindows: shortcut('appWindows', 'App windows', 125, ['control']),
  resolveColorDial: {
    type: 'resolveColorDial',
    category: 'sliders',
    label: 'Resolve Color Dial',
    icon: 'dial.low',
    defaultTitle: '',
    defaultProps: { parameter: 'lift', channel: 'Y', sensitivity: 'fine', width: 90, matchAppId: '^com\\.blackmagic-design\\.DaVinciResolve$' },
    properties: ['parameter', 'channel', 'sensitivity'],
  },
  resolveNumericDial: {
    type: 'resolveNumericDial',
    category: 'sliders',
    label: 'Resolve Adjustment Dial',
    icon: 'resolveNumericDial',
    defaultTitle: 'HDR',
    defaultProps: { title: 'HDR', step: 0.01, width: 110, matchAppId: '^com\\.blackmagic-design\\.DaVinciResolve$' },
    properties: ['title', 'step', 'binding'],
  },
  resolveTimelineJog: {
    type: 'resolveTimelineJog',
    category: 'sliders',
    label: 'Resolve Timeline Jog',
    icon: 'timeline.selection',
    defaultTitle: '',
    defaultProps: { sensitivity: 'fine', width: 140, matchAppId: '^com\\.blackmagic-design\\.DaVinciResolve$' },
    properties: ['sensitivity'],
  },
  appleScriptTitledButton: {
    type: 'appleScriptTitledButton',
    category: 'custom',
    label: 'AppleScript Button',
    icon: '📜',
    defaultTitle: 'Script',
    defaultProps: {
      source: {
        inline: '',
      },
      refreshInterval: 60,
      alternativeImages: {},
    },
    properties: ['source', 'refreshInterval', 'alternativeImages'],
    supportsActions: true,
  },
  shellScriptTitledButton: {
    type: 'shellScriptTitledButton',
    category: 'custom',
    label: 'Shell Script Button',
    icon: '💻',
    defaultTitle: 'Shell',
    defaultProps: {
      source: {
        inline: '',
      },
      refreshInterval: 60,
    },
    properties: ['source', 'refreshInterval'],
    supportsActions: true,
  },
  memoryButton: {
    key: 'memoryButton',
    type: 'shellScriptTitledButton',
    category: 'custom',
    label: 'Memory',
    icon: '🧠',
    defaultTitle: '',
    defaultProps: {
      source: {
        inline: 'memory_pressure | grep "System-wide memory free percentage" | sed "s/System-wide memory free percentage: //" | sed "s/%//" | xargs -I {} bash -c \'free={} && used=$((100-free)) && echo "🧠 ${used}%"\'',
      },
      refreshInterval: 5,
    },
    properties: ['source', 'refreshInterval'],
    supportsActions: true,
  },
  activeAppButton: {
    key: 'activeAppButton',
    type: 'appleScriptTitledButton',
    category: 'custom',
    label: 'Active App',
    icon: '📱',
    defaultTitle: '',
    defaultProps: {
      source: {
        inline: 'tell application "System Events" to get name of first process whose frontmost is true',
      },
      refreshInterval: 1,
    },
    properties: ['source', 'refreshInterval'],
    supportsActions: true,
  },

  // Sliders
  brightness: {
    type: 'brightness',
    category: 'sliders',
    label: 'Brightness Slider',
    icon: '☀️',
    defaultTitle: '☀',
    defaultProps: { width: 40 },
  },
  volume: {
    type: 'volume',
    category: 'sliders',
    label: 'Volume Slider',
    icon: '🔊',
    defaultTitle: '🔊',
    defaultProps: { width: 40 },
  },

  // Special Elements
  group: {
    type: 'group',
    category: 'special',
    label: 'Group',
    icon: '📦',
    defaultTitle: 'Group',
    defaultProps: {
      title: 'Group',
      items: [],
    },
    properties: ['title'],
    isContainer: true,
  },
  close: {
    type: 'close',
    category: 'special',
    label: 'Close Button',
    icon: '✕',
    defaultTitle: '✕',
    defaultProps: {},
  },
  swipe: {
    type: 'swipe',
    category: 'special',
    label: 'Swipe Gesture',
    icon: '👆',
    defaultTitle: 'Swipe',
    defaultProps: {
      fingers: 2,
      direction: 'right',
      minOffset: 10,
      sourceApple: null,
      sourceBash: null,
    },
    properties: ['fingers', 'direction', 'minOffset', 'sourceApple', 'sourceBash'],
  },
};

// Common properties that all elements can have
export const commonProperties = {
  width: {
    type: 'number',
    label: 'Width',
    description: 'Button width in pixels',
    min: 20,
    max: 500,
    default: null,
  },
  align: {
    type: 'select',
    label: 'Alignment',
    description: 'Horizontal alignment',
    options: [
      { value: 'left', label: 'Left' },
      { value: 'center', label: 'Center' },
      { value: 'right', label: 'Right' },
    ],
    default: 'center',
  },
  bordered: {
    type: 'boolean',
    label: 'Bordered',
    description: 'Show border around button',
    default: true,
  },
  background: {
    type: 'color',
    label: 'Background Color',
    description: 'Button background color (hex)',
    default: null,
  },
  title: {
    type: 'string',
    label: 'Title',
    description: 'Button text',
    default: '',
  },
  image: {
    type: 'image',
    label: 'Image',
    description: 'Button icon (base64 or file path)',
    default: null,
  },
  matchAppId: {
    type: 'string',
    label: 'Match App ID',
    description: 'Show only when this app is active (regex)',
    default: null,
  },
};

// Action triggers
export const actionTriggers = [
  { value: 'singleTap', label: 'Single Tap' },
  { value: 'doubleTap', label: 'Double Tap' },
  { value: 'tripleTap', label: 'Triple Tap' },
  { value: 'longTap', label: 'Long Tap' },
];

// Action types
export const actionTypes = {
  hidKey: {
    type: 'hidKey',
    label: 'HID Key',
    properties: ['keycode'],
  },
  keyPress: {
    type: 'keyPress',
    label: 'Key Press',
    properties: ['keycode'],
  },
  appleScript: {
    type: 'appleScript',
    label: 'AppleScript',
    properties: ['actionAppleScript'],
  },
  shellScript: {
    type: 'shellScript',
    label: 'Shell Script',
    properties: ['executablePath', 'shellArguments'],
  },
  openUrl: {
    type: 'openUrl',
    label: 'Open URL',
    properties: ['url'],
  },
};

// Get elements by category
export const getElementsByCategory = (category) => {
  return Object.values(elementTypes).filter((el) => el.category === category);
};

// Get element definition by type
export const getElementDefinition = (type) => {
  // First try direct lookup by key (e.g., elementTypes['cpu'])
  if (elementTypes[type]) {
    return elementTypes[type];
  }
  // If not found, search by type property (for items loaded from MTMR)
  return Object.values(elementTypes).find((el) => el.type === type) || null;
};

// Get element definition by key (for palette items with unique keys like dateButton)
export const getElementDefinitionByKey = (key) => {
  return Object.values(elementTypes).find((el) => el.key === key) || null;
};

// Create a new element with default properties
export const createElement = (typeOrKey, overrides = {}) => {
  // First try to find by key (for palette items like dateButton)
  let definition = getElementDefinitionByKey(typeOrKey);
  
  // If not found by key, try by type
  if (!definition) {
    definition = elementTypes[typeOrKey];
  }
  
  // For unknown types (e.g., from community presets), create a generic element
  // that preserves all original properties
  if (!definition) {
    return {
      id: `item-${Date.now()}-${Math.random().toString(36).slice(2, 11)}`,
      type: typeOrKey,
      ...overrides,
    };
  }

  return {
    id: `item-${Date.now()}-${Math.random().toString(36).slice(2, 11)}`,
    type: definition.type,
    ...structuredClone(definition.defaultProps),
    ...overrides,
  };
};
