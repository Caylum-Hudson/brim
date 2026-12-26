import WidgetSymbol from '../WidgetSymbol';

// The bar's Liquid Glass look draws system symbols, so these follow their shapes where the editor's own differ.
const line = (d, width = 1.8) => <path d={d} fill="none" stroke="currentColor" strokeWidth={width} strokeLinecap="round" strokeLinejoin="round"/>;
const solid = d => <path d={d} fillRule="evenodd"/>;
const note = <><ellipse cx="9" cy="17.8" rx="3.7" ry="3.1"/>{line('M11.9 17.5V4')}{solid('M11.5 3.8l6.2-1.4c.7-.2 1.3.3 1.3 1v2.8c0 .5-.3.9-.8 1l-6.700 1.6z')}</>;
const PAGE = 'M3 6.500a3 3 0 0 1 3-3h12a3 3 0 0 1 3 3v11a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3zM5 8.5v9a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-9z';
const GLYPHS = {
  music: note,
  notchMiniMedia: note,
  notchKeepAwake: <>
    {solid('M5.5 7.200C5.5 5.700 8 4.600 11 4.600s5.5 1.100 5.5 2.600V11c0 3.300-2.300 5.400-5.5 5.400S5.5 14.300 5.5 11zM7.2 7.200a3.800 1.100 0 1 0 7.600 0a3.800 1.100 0 1 0-7.600 0z')}
    {line('M17 8.300h1a2.300 2.300 0 0 1 0 4.6h-1.800', 1.7)}
    {solid('M1.800 15.800c.7-.7 1.800-1.100 3-1.300 1.300 2.200 3.600 3.500 6.2 3.500s4.900-1.300 6.200-3.5c1.300.2 2.4.6 3 1.300-.8 2.3-4.600 3.900-9.200 3.900s-8.400-1.600-9.2-3.900z')}
  </>,
  notchMirror: <>
    <circle cx="12" cy="9.3" r="7" fill="none" stroke="currentColor" strokeWidth="1.9"/>
    <circle cx="12" cy="9.3" r="2.9" fill="none" stroke="currentColor" strokeWidth="1.9"/>
    {line('M12 16.500v4M8 20.800h8', 1.9)}
  </>,
  notchAppVolume: <>
    {solid('M2.500 9.600c0-.7.500-1.100 1.100-1.100h2.800l4-3.6c.8-.7 1.900-.1 1.900.9v12.4c0 1-1.100 1.6-1.900.9l-4-3.6H3.6c-.6 0-1.1-.4-1.1-1.100z')}
    {line('M15.500 9.300a4 4 0 0 1 0 5.400M18.500 6.800a7.800 7.800 0 0 1 0 10.400')}
  </>,
  // AirPods Pro, what the bar shows for sound output.
  audioOutput: <>
    <ellipse cx="3.6" cy="9.2" rx="1.7" ry="2.6" opacity=".5"/><ellipse cx="20.4" cy="9.2" rx="1.7" ry="2.6" opacity=".5"/>
    <circle cx="7" cy="8" r="4.2"/><rect x="7.8" y="8" width="3.2" height="13" rx="1.6"/>
    <circle cx="17" cy="8" r="4.2"/><rect x="13" y="8" width="3.2" height="13" rx="1.6"/>
  </>,
  notchClipboard: <>
    {solid('M6 4h12a2.500 2.5 0 0 1 2.500 2.500v12.500a2.500 2.500 0 0 1-2.5 2.500H6a2.500 2.500 0 0 1-2.500-2.500V6.500A2.500 2.500 0 0 1 6 4zM7.500 4v3.800h9V4zM7.500 10.300h9v1.800h-9zM7.500 13.800h9v1.800h-9zM7.500 17.300h5.500v1.800H7.500z')}
    <rect x="8.7" y="2" width="6.6" height="4.4" rx="1.3"/>
  </>,
  notchScratchpad: <>{solid(PAGE)}<rect x="7" y="11" width="10" height="1.8" rx=".9"/><rect x="7" y="14.6" width="6.5" height="1.8" rx=".9"/></>,
  upnext: <>{solid(PAGE)}{[8.3, 12, 15.7].map(x => <g key={x}><circle cx={x} cy="11.8" r="1.2"/><circle cx={x} cy="15.4" r="1.2"/></g>)}</>,
  // The bar writes the time in digits, too small to read here, so this is its clock sign.
  timeButton: solid('M12 2.500a9.500 9.500 0 1 0 0 19a9.500 9.500 0 1 0 0-19zM11.100 6.500v6.200l4.600 2.700.9-1.5-3.7-2.2V6.500z'),
  notchConvert: line('M20 7.500H5M8.500 3.800 4.800 7.500l3.700 3.7M4 16.500h15M15.500 12.800l3.700 3.7-3.7 3.700', 2.1),
  micMute: <><rect x="8.5" y="2.5" width="7" height="12" rx="3.5"/>{line('M5.500 11a6.500 6.500 0 0 0 13 0M12 17.500v3.300M8.500 21h7')}</>,
  notchMeetingMode: <><rect x="2" y="6" width="13.5" height="12" rx="3"/>{solid('M16.800 10.4l3.800-2.9c.7-.5 1.400 0 1.4.8v7.4c0 .8-.7 1.3-1.4.8l-3.8-2.9z')}</>,
  notchColorPicker: <>
    <circle cx="17.6" cy="6.4" r="3.4"/>
    {line('M12.300 7.300l4.4 4.4', 2.4)}
    {line('M13 9.800 5.500 17.300 4.500 19.500l2.200-1 7.500-7.500', 1.6)}
  </>,
  windowSnap: <>
    <rect x="2.8" y="5" width="18.4" height="14" rx="3" fill="none" stroke="currentColor" strokeWidth="1.8"/>
    {solid('M5.800 5H12v14H5.800a3 3 0 0 1-3-3V8a3 3 0 0 1 3-3z')}
  </>,
  systemMonitor: <>
    <rect x="5.5" y="5.5" width="13" height="13" rx="2.5" fill="none" stroke="currentColor" strokeWidth="1.8"/>
    <rect x="9.3" y="9.3" width="5.4" height="5.4" rx="1" fill="none" stroke="currentColor" strokeWidth="1.5"/>
    {line('M9 2.500v2.5M12 2.500v2.5M15 2.500v2.5M9 19v2.5M12 19v2.5M15 19v2.5M2.500 9H5M2.500 12H5M2.500 15H5M19 9h2.500M19 12h2.500M19 15h2.500', 1.6)}
  </>,
  // A check in a shield, as it looks while no app is busy.
  notchRunawayAlert: solid('M12 2.500l8 3v6.300c0 4.600-3.300 8.200-8 9.700-4.700-1.500-8-5.100-8-9.7V5.500zM7.500 12.400l3.700 3.7 5.600-6.1-1.6-1.4-4.1 4.4-2.1-2.100z'),
  notchFileShelf: <>
    {solid('M2.500 13.600 5 8.600c.3-.6.900-1 1.500-1h2v1.900H6.9l-2 4h3.800c.5 0 .8.300 1 .7a2.500 2.500 0 0 0 4.600 0c.2-.4.500-.7 1-.7h3.800l-2-4h-1.6V7.600h2c.6 0 1.2.4 1.5 1l2.500 5V19a2.500 2.500 0 0 1-2.5 2.500H5A2.500 2.500 0 0 1 2.500 19z')}
    {line('M12 2.500v9M8.800 8.400 12 11.600l3.2-3.2', 2)}
  </>,
  notchAirDrop: <>
    {line('M5.600 19.700a10 10 0 1 1 12.800 0M7.800 17a6.500 6.500 0 1 1 8.4 0M10.100 14.3a3 3 0 1 1 3.8 0', 1.7)}
    <circle cx="12" cy="12" r="1.5"/>
  </>,
  // Filled to its level; the rest of it dim.
  battery: <>
    <path d="M4.500 6.500h14a3 3 0 0 1 3 3v5a3 3 0 0 1-3 3h-14a3 3 0 0 1-3-3v-5a3 3 0 0 1 3-3zM22.500 9.8a2.4 2.4 0 0 1 0 4.4z" opacity=".35"/>
    {solid('M4.500 6.500H17v11H4.5a3 3 0 0 1-3-3v-5a3 3 0 0 1 3-3z')}
  </>,
};

/** A widget's sign in the glass pictures. Whatever is not drawn here looks the same in the editor and on the bar. */
export default function GlassGlyph({name, size = '64%'}) {
  if (!GLYPHS[name]) return <WidgetSymbol name={name} size={size}/>;
  return <svg width={size} height={size} viewBox="0 0 24 24" fill="currentColor">{GLYPHS[name]}</svg>;
}
