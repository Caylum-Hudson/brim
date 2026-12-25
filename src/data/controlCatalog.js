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
  pack('sound-media', 'Sound & Media', 'Change the volume, switch outputs, mute your mic or control playback.', 'music', 'violet', [
    ['volume', 'Volume Slider', 'Tap to open a full-width slider.', hardware],
    ['mute', 'Mute', 'Turn sound off or back on.', keyPress],
    ['micMute', 'Mic Mute', 'Mute your Mac’s microphone. Turns red while it is muted.', hardware],
    ['audioOutput', 'Sound Output', 'See which speakers or headphones are in use, check AirPods battery and switch between them.', hardware],
    ['notchAppVolume', 'App Mixer', 'Set the volume of each app separately, or mute just one.', hardware],
    ['music', 'Now Playing', 'See the current Spotify or Apple Music track and control playback.'],
    ['volumeDown', 'Volume Down', 'Lower the volume one step.', keyPress],
    ['volumeUp', 'Volume Up', 'Raise the volume one step.', keyPress],
    ['previous', 'Previous Track', 'Go back one track.', keyPress],
    ['play', 'Play/Pause', 'Pause or resume playback.', keyPress],
    ['next', 'Next Track', 'Skip to the next track.', keyPress],
  ]),
  pack('display-keyboard', 'Display & Keyboard', 'Adjust your screen, appearance, Focus and keyboard lighting.', 'brightness', 'amber', [
    ['brightness', 'Brightness Slider', 'Tap to adjust the built-in display.', hardware],
    ['brightnessDown', 'Dim Screen', 'Lower the display brightness.', lightKey],
    ['brightnessUp', 'Brighten Screen', 'Raise the display brightness.', lightKey],
    ['illuminationDown', 'Dim Keyboard', 'Lower the keyboard backlight.', lightKey],
    ['illuminationUp', 'Brighten Keyboard', 'Raise the keyboard backlight.', lightKey],
    ['darkMode', 'Dark Mode', 'Switch macOS between Light and Dark appearance.'],
    ['nightShift', 'Night Shift', 'Turn Night Shift’s warmer colors on or off.', hardware],
    ['dnd', 'Do Not Disturb', 'Open Focus settings to turn Do Not Disturb on or off.'],
    ['sleep', 'Sleep', 'Put your Mac to sleep in one tap.'],
    ['notchKeepAwake', 'Keep Awake', 'Stop your Mac from sleeping for 30 minutes, an hour, two hours or until you turn it off.'],
    ['notchColorPicker', 'Color Picker', 'Pick any color on your screen and copy it as HEX, RGB or HSL.'],
  ]),
  pack('time-status', 'Time & Status', 'Keep a clock, calendar, weather, focus timer or Mac readings in view.', 'timeButton', 'teal', [
    ['timeButton', 'Clock', 'Show the current time.'],
    ['dateButton', 'Date', 'Show today’s date.'],
    ['upnext', 'Up Next', 'Show your next Calendar event.'],
    ['weather', 'Weather', 'Show the weather where you are, or in any city.'],
    ['pomodoro', 'Focus Timer', 'Start a timed session or break. Time keeps counting through sleep and app changes.'],
    ['battery', 'Battery', 'See battery status.'],
    ['systemMonitor', 'System Monitor', 'Choose CPU, GPU, memory and temperature readings in one widget.', hardware],
    ['cpu', 'CPU', 'Show how busy the processor is.', hardware],
    ['notchRunawayAlert', 'CPU Guard', 'See when an app is slowing your Mac down, and quit it.'],
    ['ramUsage', 'Memory', 'Show how much memory is in use.', hardware],
    ['gpuUsage', 'GPU', 'Show how busy the graphics processor is.', hardware],
    ['cpuTemperature', 'Temperature', 'Show how warm the processor is.', hardware],
    ['network', 'Network Speed', 'Show download and upload speeds.'],
    ['inputsource', 'Input Source', 'See which keyboard language is active.'],
    ['notchConvert', 'Quick Convert', 'Convert time zones, units and currencies, or do quick math.'],
  ]),
  pack('navigation', 'Navigation', 'Open apps, snap windows, run Shortcuts and reach common keys.', 'dock', 'blue', [
    ['dock', 'Dock', 'Open the apps in your Mac’s Dock and see their unread badges.'],
    ['appButton', 'App', 'Open one app of your choice and see its unread badge.'],
    ['appBlock', 'App Block', 'Keep a few apps together in one compact strip.'],
    ['windowSnap', 'Window Snap', 'Move the front window to the left, right or center, or fill the screen.', keyPress],
    ['quickShortcut', 'Shortcut', 'Run one of your Apple Shortcuts.'],
    ['spotlight', 'Spotlight', 'Search apps and files with ⌘ Space.', keyPress],
    ['captureArea', 'Capture Area', 'Select part of the screen for a screenshot with ⇧ ⌘ 4.', keyPress],
    ['missionControl', 'Mission Control', 'See all open windows with ⌃ ↑.', keyPress],
    ['appWindows', 'App Windows', 'See this app’s windows with ⌃ ↓.', keyPress],
    ['group', 'Group', 'Open a second row of widgets.'],
    ['escape', 'Escape', 'Send the Escape key.', keyPress],
    ['delete', 'Forward Delete', 'Delete the next character.', keyPress],
    ['exitTouchbar', 'Dismiss Bar', 'Dismiss the custom Touch Bar.'],
  ]),
  pack('notch', 'Notch & Shelf', 'Keep files, notes and copied items within reach, right beside the camera.', 'notchFileShelf', 'violet', [
    ['notchProfile', 'Profile', 'See which layout is in use and switch to another.'],
    ['notchPin', 'Pin Notch', 'Keep the notch open while you work.'],
    ['notchFileShelf', 'File Shelf', 'Hold files while you work, then shrink images, merge PDFs, zip files or copy the text in a picture.'],
    ['notchAirDrop', 'AirDrop', 'Send files from the shelf, or drop files here to share them.'],
    ['notchScratchpad', 'Scratchpad', 'Write quick notes and send them to Notes, Reminders or a text file.'],
    ['notchMirror', 'Camera Mirror', 'Check how you look on camera.'],
    ['notchClipboard', 'Clipboard', 'Find anything you copied recently, and pin the things you use often.'],
    ['notchMeetingMode', 'Meeting Mode', 'Join your next call from Calendar, check your mic and hide Desktop icons before you share your screen.'],
    ['notchMiniMedia', 'Mini Media', 'Small play, pause and skip buttons.'],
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
