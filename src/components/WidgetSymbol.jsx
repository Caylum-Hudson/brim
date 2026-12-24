import StudioIcon from './StudioIcon';
import ControlIcon from './ControlIcon/ControlIcon';

// All key legends share a 24-unit grid. Hardware previews still use native art.
const speaker = 'M3 9h4l5-4v14l-5-4H3Z';
const sun = 'M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.5 1.5m11 11L19 19M5 19l1.5-1.5m11-11L19 5';
const calendar = 'M3 5h18v16H3ZM3 10h18M8 3v4m8-4v4';
const chip = 'M5 5h14v14H5ZM9 2v3m6-3v3M9 19v3m6-3v3M2 9h3m-3 6h3m14-6h3m-3 6h3';
const symbols = {
  volume:speaker+'M16 9q3 3 0 6m3-9q5 6 0 12',
  mute:speaker+'M16 10l5 5m0-5-5 5',
  micMute:'M9 6a3 3 0 0 1 6 0v5M5 11a7 7 0 0 0 12 4M9 10v1a3 3 0 0 0 4 3m-1 4v3m-4 0h8M3 3l18 18',
  audioOutput:'M4 14v-3a8 8 0 0 1 16 0v3M4 13h4v7H5q-2 0-2-2v-3q0-2 1-2Zm16 0h-4v7h3q2 0 2-2v-3q0-2-1-2Z',
  music:'M9 17V6l11-3v12M9 10l11-3M9 17a3 2.5 0 1 1-6 0 3 2.5 0 1 1 6 0m11-2a3 2.5 0 1 1-6 0 3 2.5 0 1 1 6 0',
  volumeDown:speaker+'M16 12h5',
  volumeUp:speaker+'M16 12h6m-3-3v6',
  previous:'M5 5v14m14-14L8 12l11 7Z',
  play:'M4 5v14l10-7ZM17 6v12m4-12v12',
  next:'M19 5v14M5 5l11 7-11 7Z',
  brightness:sun+'M17 12a5 5 0 1 1-10 0 5 5 0 1 1 10 0',
  brightnessDown:sun+'M9.5 12h5',
  brightnessUp:sun+'M9 12h6m-3-3v6',
  illuminationDown:'M3 15h18v4H3Zm4-7 1 2m9-2-1 2m-4-4v3',
  illuminationUp:'M3 15h18v4H3ZM5 6l3 4m11-4-3 4m-4-7v6M2 11l2 1m18-1-2 1',
  darkMode:'M12 3a9 9 0 1 1 0 18 9 9 0 1 1 0-18ZM12 3v18m3-15v12m3-10v8',
  nightShift:'M20 14A9 9 0 0 1 10 4a9 9 0 1 0 10 10ZM17 3v6m-3-3h6',
  dnd:'M3 3l18 18M8 5q8-5 10 5v3M6 9q0 5-3 8h14m-7 3q2 2 4 0',
  sleep:'M19 15A9 9 0 0 1 9 5a8.5 8.5 0 1 0 10 10Zm-5-11h6l-6 6h6',
  timeButton:'M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0ZM12 6v6l-4 2',
  dateButton:calendar+'M8 14h.1m4 0h.1m4 0h.1M8 17h.1m4 0h.1',
  upnext:'M10 20H3V5h17v5M3 10h8M8 3v4m7-4v4M22 17a5 5 0 1 1-10 0 5 5 0 1 1 10 0m-5-3v3l2 1',
  weather:'M6 19a4 4 0 0 1 0-8 6 6 0 0 1 11 1 3.5 3.5 0 0 1 0 7ZM14 6a4 4 0 0 1 6 4M18 2v1m4 1-1 1',
  pomodoro:'M20 14a8 8 0 1 1-16 0 8 8 0 1 1 16 0ZM10 2h4m-2 0v4m6 2 2-2m-8 8 3-4',
  battery:'M2 7h17v10H2Zm20 3v4M5 10v4m3-4v4m3-4v4',
  systemMonitor:'M3 18a10 10 0 1 1 18 0ZM12 15l5-6M6 12h1m5-6v1',
  cpu:chip+'M9 9h6v6H9Z',
  ramUsage:'M2 6h20v11H2ZM6 10v3m4-3v3m4-3v3m4-3v3M6 17v2m4-2v2m4-2v2m4-2v2',
  gpuUsage:'M2 4h20v13H2Zm10 13v3m-5 0h10',
  cpuTemperature:'M8 14V5a3 3 0 0 1 6 0v9a5 5 0 1 1-6 0Zm3-5v9m7-13h2m-2 4h1m-1 4h2',
  network:'M7 20V4L3 8m4-4 4 4m6-4v16l4-4m-4 4-4-4',
  inputsource:'M2 5h20v14H2ZM6 9h.1m4 0h.1m4 0h.1m4 0h.1M6 12h.1m4 0h.1m4 0h.1m4 0h.1M8 15h8',
  dock:'M2 8h20v9H2Zm5 0v9m5-9v9m5-9v9',
  appButton:'M4 4h16v16H4ZM9 15l6-6m-5 0h5v5',
  appBlock:'M4 4h16v16H4ZM4 4l16 16',
  windowSnap:'M2 5h20v14H2ZM12 5v14M5 12h4m-2-2 2 2-2 2',
  quickShortcut:'M13 2 4 14h7l-1 8 10-13h-8Z',
  spotlight:'M17 10a7 7 0 1 1-14 0 7 7 0 1 1 14 0Zm-2 5 6 6',
  captureArea:'M3 8V3h5m8 0h5v5m0 8v5h-5m-8 0H3v-5m5-4h8m-4-4v8',
  missionControl:'M3 4h18v6H3Zm0 10h7v6H3Zm11 0h7v6h-7Z',
  appWindows:'M3 4h14v4H8v8H3Zm5 4h13v12H8Z',
  group:'M2 5h8l2 3h10v11H2ZM2 10h20',
  escape:'M5 12V5h7M5 5l12 12M3 16q3 7 12 5a9 9 0 0 0 1-17',
  delete:'M2 12l6-7h14v14H8ZM11 9l6 6m0-6-6 6',
  exitTouchbar:'M3 4h18v8H3Zm5 12 4 4 4-4',
  notchPin:'M8 3h8l-1 7 4 4H5l4-4ZM12 14v7',
  notchFileShelf:'M3 12v8h18v-8M12 3v12m-4-4 4 4 4-4',
  notchAirDrop:'M5 17a9 9 0 1 1 14 0M8 15a5.5 5.5 0 1 1 8 0m-4 0-4 6h8Zm0-4v.2',
  notchScratchpad:'M4 4h16v12l-4 4H4ZM4 9h16m0 7h-4v4',
  notchMirror:'M19 10a7 7 0 1 1-14 0 7 7 0 1 1 14 0ZM12 17v4m-4 0h8m-8-11 3-3',
  notchClipboard:'M8 5H5v16h14V5h-3M9 3h6v4H9Zm0 9h6m-6 4h4',
  notchRecentTray:'M3 7h14v12H3Zm4-3h12a2 2 0 0 1 2 2v10M5 16l3.5-3.5L11 15l2-2 3 3',
  notchAppVolume:'M4 6h16M4 12h16M4 18h16M9 4v4m6 2v4m-5 2v4',
  notchKeepAwake:'M4 9h12v6a5 5 0 0 1-5 5H9a5 5 0 0 1-5-5V9Zm12 1h2a2.5 2.5 0 0 1 0 5h-2M8 5c0-1 1-1.5 1-2.5M12 5c0-1 1-1.5 1-2.5',
  notchRunawayAlert:'M12.5 3c2.5 3 5.5 5.5 5.5 9.5a6 6 0 1 1-12 0c0-2.4 1.2-4.5 2.8-6 .2 1.6 1.2 2.5 2.2 2.5 0-2.6.8-4.5 1.5-6Z',
  notchMeetingMode:'M3 7h12a2 2 0 0 1 2 2v6a2 2 0 0 1-2 2H3a2 2 0 0 1-2-2V9a2 2 0 0 1 2-2Zm14 3.5 6-3.5v10l-6-3.5',
  notchColorPicker:'M19 5a2.83 2.83 0 0 0-4 0l-1.5 1.5-1.5-1.5-1.4 1.4 1.5 1.5-6.6 6.6V18h3.5l6.6-6.6 1.5 1.5 1.4-1.4-1.5-1.5L19 9a2.83 2.83 0 0 0 0-4ZM3 21l2.5-2.5',
  notchConvert:'M20 8H4m0 0 4-4M4 8l4 4M4 16h16m0 0-4-4m4 4-4 4',
};
export default function WidgetSymbol({name,size=22}) {
  if (name === 'study' || name === 'work') return <StudioIcon name={name} size={size}/>;
  if (name === 'notchProfile') return <svg width={size} height={size} viewBox="0 0 100 100" aria-hidden="true">
    <path fill="currentColor" stroke="none" fillRule="evenodd" d="M5 70Q5 65 13 63Q24 60 24 49L24 35Q24 22 36 23Q48 24 57 19Q68 14 72 27L78 43Q82 52 92 49Q97 48 96 54C93 71 7 86 5 70ZM47 38a8 8 0 1 0 16 0a8 8 0 1 0-16 0Z"/>
  </svg>;
  const path = symbols[name === 'notchMiniMedia' ? 'play' : name];
  if (!path) return <ControlIcon type={name}/>;
  return <svg width={size} height={size} viewBox="0 0 24 24" aria-hidden="true"><path d={path}/></svg>;
}
