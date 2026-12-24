import { elementTypes } from './elementDefinitions.js';

// The editor offers a small allowlist. Older files can still be decoded.
const keyPress = 'Accessibility required';
const lightKey = 'Accessibility required · Hardware dependent';
const hardware = 'Hardware dependent';
const builtIn = 'Built in';
export const TIER_1_KEYS = new Set([
  'notchFileShelf', 'notchClipboard', 'notchAirDrop', 'notchMeetingMode',
  'notchAppVolume', 'music', 'audioOutput', 'notchKeepAwake',
  'windowSnap', 'pomodoro', 'systemMonitor', 'timeButton',
]);

const TIER_3_KEYS = new Set([
  'mute', 'volumeDown', 'volumeUp', 'brightnessDown', 'brightnessUp',
  'illuminationDown', 'illuminationUp', 'sleep', 'cpu', 'ramUsage',
  'gpuUsage', 'cpuTemperature', 'inputsource', 'spotlight',
  'missionControl', 'appWindows', 'delete', 'exitTouchbar',
]);

const NOTCH_ONLY_KEYS = new Set(['notchAppVolume', 'notchKeepAwake', 'notchRunawayAlert']);
const TOUCHBAR_ONLY_KEYS = new Set(['escape', 'exitTouchbar']);

function getControlTier(key) {
  if (TIER_1_KEYS.has(key)) return 1;
  if (TIER_3_KEYS.has(key)) return 3;
  return 2;
}

function getControlPlatform(packId, key) {
  if (packId === 'notch' || NOTCH_ONLY_KEYS.has(key)) return 'notch';
  if (TOUCHBAR_ONLY_KEYS.has(key)) return 'touchbar';
  return 'both';
}

function pack(id, label, description, icon, tone, entries) {
  const controls = entries.map(([key, name, benefit, status = builtIn]) => ({
    ...elementTypes[key],
    key,
    label: name,
    benefit,
    status,
    tone,
    tier: getControlTier(key),
    platform: getControlPlatform(id, key),
  }));
  return { id, label, description, icon, tone, controls };
}

export const controlCatalog = [
  pack('sound-media', 'Sound & media', 'Change the volume, switch outputs, mute your mic or control playback.', 'music', 'violet', [
    ['volume', 'Volume slider', 'Tap to open a full-width slider.', hardware],
    ['mute', 'Mute', 'Turn sound off or back on.', keyPress],
    ['micMute', 'Mic mute', 'Toggle your Mac microphone mute with a live red indicator.', hardware],
    ['audioOutput', 'Audio output', 'See your active output & AirPods battery, and tap for a 1-click output picker.', hardware],
    ['notchAppVolume', 'App mixer', 'Adjust Master volume, Spotify/Music/VLC sliders, and mute individual audio apps.', hardware],
    ['music', 'Now Playing', 'See the current Spotify or Apple Music track and control playback.'],
    ['volumeDown', 'Volume down', 'Lower the volume one step.', keyPress],
    ['volumeUp', 'Volume up', 'Raise the volume one step.', keyPress],
    ['previous', 'Previous track', 'Go back one track.', keyPress],
    ['play', 'Play / pause', 'Pause or resume playback.', keyPress],
    ['next', 'Next track', 'Skip to the next track.', keyPress],
  ]),
  pack('display-keyboard', 'Display & keyboard', 'Adjust your screen, appearance, Focus and keyboard lighting.', 'brightness', 'amber', [
    ['brightness', 'Brightness slider', 'Tap to adjust the built-in display.', hardware],
    ['brightnessDown', 'Dim screen', 'Lower the display brightness.', lightKey],
    ['brightnessUp', 'Brighten screen', 'Raise the display brightness.', lightKey],
    ['illuminationDown', 'Dim keyboard', 'Lower the keyboard backlight.', lightKey],
    ['illuminationUp', 'Brighten keyboard', 'Raise the keyboard backlight.', lightKey],
    ['darkMode', 'Dark mode', 'Switch macOS between Light and Dark appearance.'],
    ['nightShift', 'Night Shift', 'Toggle warmer display colors for night work.', hardware],
    ['dnd', 'Do Not Disturb', 'Silence notifications quickly from your bar.'],
    ['sleep', 'Sleep', 'Put your Mac to sleep in one tap.'],
    ['notchKeepAwake', 'Keep awake', 'Prevent Mac sleep for 30m, 1h, 2h, or indefinitely without installing Caffeine.'],
    ['notchColorPicker', 'Color picker', 'Sample any pixel on screen with the native macOS loupe and copy HEX, RGB, or HSL.'],
  ]),
  pack('time-status', 'Time & status', 'Keep a clock, calendar, weather, focus timer or Mac readings in view.', 'timeButton', 'teal', [
    ['timeButton', 'Clock', 'Show the current time.'],
    ['dateButton', 'Date', 'Show today’s date.'],
    ['upnext', 'Up next', 'Show your next upcoming Calendar event.'],
    ['weather', 'Weather', 'Show live local or city weather (no API key needed).'],
    ['pomodoro', 'Focus timer', 'Start a timed session or break. Time keeps counting through sleep and app changes.'],
    ['battery', 'Battery', 'See battery status.'],
    ['systemMonitor', 'System Monitor', 'Choose CPU, GPU, memory and temperature readings in one widget.', hardware],
    ['cpu', 'CPU', 'Show live CPU usage percentage.', hardware],
    ['notchRunawayAlert', 'CPU guard', 'Spot runaway apps (>85% CPU) on open and quit or force-quit them in one click.'],
    ['ramUsage', 'Memory', 'Show live memory usage percentage.', hardware],
    ['gpuUsage', 'GPU', 'Show live GPU usage percentage.', hardware],
    ['cpuTemperature', 'Temperature', 'Show live CPU temperature.', hardware],
    ['network', 'Network speed', 'Show live download and upload transfer speeds.'],
    ['inputsource', 'Input source', 'See your active keyboard input.'],
    ['notchConvert', 'Quick convert', 'Convert timezones, units, currencies, and quick math right from the bar.'],
  ]),
  pack('navigation', 'Navigation', 'Open apps, snap windows, run Shortcuts and reach common keys.', 'dock', 'blue', [
    ['dock', 'Dock', 'Open apps from your Mac’s Dock with unread notification badges.'],
    ['appButton', 'App', 'Pin any single Mac app as its own button with unread badge.'],
    ['appBlock', 'App block', 'Group a custom set of Mac apps into one compact strip.'],
    ['windowSnap', 'Window snap', 'Snap the active window to left half, right half, maximize or center.', keyPress],
    ['quickShortcut', 'Shortcut', 'Pin any Apple Shortcut as a one-tap button.'],
    ['spotlight', 'Spotlight', 'Search apps and files with ⌘ Space.', keyPress],
    ['captureArea', 'Capture area', 'Select part of the screen for a screenshot with ⇧ ⌘ 4.', keyPress],
    ['missionControl', 'Mission Control', 'See all open windows with ⌃ ↑.', keyPress],
    ['appWindows', 'App windows', 'See this app’s windows with ⌃ ↓.', keyPress],
    ['group', 'Group', 'Open a second row of widgets.'],
    ['escape', 'Escape', 'Send the Escape key.', keyPress],
    ['delete', 'Forward delete', 'Delete the next character.', keyPress],
    ['exitTouchbar', 'Dismiss bar', 'Dismiss the custom Touch Bar.'],
  ]),
  pack('notch', 'Notch & Shelf', 'File drop shelf, AirDrop, scratchpad, camera mirror and quick controls for the Notch Drop-Down.', 'notchFileShelf', 'violet', [
    ['notchProfile', 'Profile pill', 'Show your active profile badge and switch profiles from the notch.'],
    ['notchPin', 'Pin notch', 'Keep the Notch Drop-Down pinned open while you work.'],
    ['notchFileShelf', 'File shelf', 'Drop files to stage, browse recent files, shrink & strip EXIF, merge PDFs, zip, or grab text (OCR).'],
    ['notchAirDrop', 'AirDrop', 'Share staged files or drop items directly to AirDrop.'],
    ['notchScratchpad', 'Scratchpad', 'Jot quick notes and send them to Apple Notes, Reminders, or Daily Markdown.'],
    ['notchMirror', 'Camera mirror', 'Preview your camera feed in a quick pop-down mirror.'],
    ['notchClipboard', 'Clipboard', 'Search 20 clips (images, hex colors, links), pin snippets, and paste plain text.'],
    ['notchMeetingMode', 'Meeting mode', '1-click Zoom/Meet/Teams join from macOS Calendar, live mic status, and Screen-Share Safe Mode.'],
    ['notchMiniMedia', 'Mini media', 'Compact play/pause and track controls inside the notch.'],
  ]),
];

export function isControlSupportedForDevice(control, { deviceMode = 'notch', showNotchFeatures = true } = {}) {
  if (control.platform === 'notch' && !showNotchFeatures) return false;
  if (control.platform === 'touchbar' && deviceMode === 'notch') return false;
  return true;
}

export function isPrimaryLibraryControl(control, { deviceMode = 'notch', developerMode = false } = {}) {
  return Boolean(
    developerMode
    || control.tier <= 2
    || (deviceMode === 'touchbar' && control.platform === 'touchbar'),
  );
}

const controls = new Map(controlCatalog.flatMap(group => group.controls.map(control => [control.key, control])));
export function getControlInfo(key, item) {
  if (key === 'timeButton' && /[dMyE]/.test(item?.formatTemplate || '')) return controls.get('dateButton');
  return controls.get(item?.image?.studioSymbol) || controls.get(key) || null;
}
