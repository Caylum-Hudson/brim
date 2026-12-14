import { elementTypes } from './elementDefinitions.js';

// The editor offers a small allowlist. Older files can still be decoded.
const keyPress = 'Accessibility required';
const lightKey = 'Accessibility required · Hardware dependent';
const hardware = 'Hardware dependent';
const builtIn = 'Built in';
function pack(id, label, description, icon, tone, entries) {
  const controls = entries.map(([key, name, benefit, status = builtIn]) => ({
    ...elementTypes[key], key, label: name, benefit, status, tone,
  }));
  return { id, label, description, icon, tone, controls };
}

export const controlCatalog = [
  pack('sound-media', 'Sound & media', 'Change the volume or skip a track without leaving your app.', 'music', 'violet', [
    ['volume', 'Volume slider', 'Tap to open a full-width slider.', hardware],
    ['mute', 'Mute', 'Turn sound off or back on.', keyPress],
    ['volumeDown', 'Volume down', 'Lower the volume one step.', keyPress],
    ['volumeUp', 'Volume up', 'Raise the volume one step.', keyPress],
    ['previous', 'Previous track', 'Go back one track.', keyPress],
    ['play', 'Play / pause', 'Pause or resume playback.', keyPress],
    ['next', 'Next track', 'Skip to the next track.', keyPress],
  ]),
  pack('display-keyboard', 'Display & keyboard', 'Adjust your screen and keyboard lighting.', 'brightness', 'amber', [
    ['brightness', 'Brightness slider', 'Tap to adjust the built-in display.', hardware],
    ['brightnessDown', 'Dim screen', 'Lower the display brightness.', lightKey],
    ['brightnessUp', 'Brighten screen', 'Raise the display brightness.', lightKey],
    ['illuminationDown', 'Dim keyboard', 'Lower the keyboard backlight.', lightKey],
    ['illuminationUp', 'Brighten keyboard', 'Raise the keyboard backlight.', lightKey],
  ]),
  pack('time-status', 'Time & status', 'Keep a clock, a focus timer or Mac readings in view.', 'timeButton', 'teal', [
    ['timeButton', 'Clock', 'Show the current time.'],
    ['dateButton', 'Date', 'Show today’s date.'],
    ['pomodoro', 'Focus timer', 'Start a timed session or break. Time keeps counting through sleep and app changes.'],
    ['battery', 'Battery', 'See battery status.'],
    ['systemMonitor', 'System Monitor', 'Choose CPU, GPU, memory and temperature readings.', hardware],
    ['inputsource', 'Input source', 'See your active keyboard input.'],
  ]),
  pack('navigation', 'Navigation', 'Open apps, group your widgets and reach common keys.', 'dock', 'blue', [
    ['dock', 'Dock', 'Open apps from your Mac’s Dock.'],
    ['spotlight', 'Spotlight', 'Search apps and files with ⌘ Space.', keyPress],
    ['captureArea', 'Capture area', 'Select part of the screen for a screenshot with ⇧ ⌘ 4.', keyPress],
    ['missionControl', 'Mission Control', 'See all open windows with ⌃ ↑.', keyPress],
    ['appWindows', 'App windows', 'See this app’s windows with ⌃ ↓.', keyPress],
    ['group', 'Group', 'Open a second row of widgets.'],
    ['escape', 'Escape', 'Send the Escape key.', keyPress],
    ['delete', 'Forward delete', 'Delete the next character.', keyPress],
    ['exitTouchbar', 'Dismiss bar', 'Dismiss the custom Touch Bar.'],
  ]),
];

const controls = new Map(controlCatalog.flatMap(group => group.controls.map(control => [control.key, control])));
export function getControlInfo(key, item) {
  if (key === 'timeButton' && /[dMyE]/.test(item?.formatTemplate || '')) return controls.get('dateButton');
  return controls.get(item?.image?.studioSymbol) || controls.get(key) || null;
}
