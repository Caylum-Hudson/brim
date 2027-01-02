/* Brim's notch, drawn for the web from the app's own measurements (NotchTile.swift, NotchGlass.swift
   and NotchPieces.swift). One unit is one point on the Mac's screen, 1352 x 878. It draws any layout
   in any look, runs the widgets, and answers Brim's editor in docs/try as the Mac would. */
(() => {
const {flat, glass: glyphs, names, setups, palettes} = window.BRIM, FONT = '-apple-system,BlinkMacSystemFont,"SF Pro Text",Inter,"Segoe UI",system-ui,sans-serif';
const WIDE = 1352, MID = 676, CAMERA = 165.4, ROOM = 1300;
const LOOKS = {glass: 'Glass', dials: 'Dials', blocks: 'Color Blocks', classic: 'Classic'};
const $ = id => document.getElementById(id), clamp = (v, a, b) => Math.min(b, Math.max(a, v)), copy = value => JSON.parse(JSON.stringify(value));
const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; };
const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/"/g, '&quot;');
const read = (key, other) => { try { return JSON.parse(localStorage.getItem(key)) ?? other; } catch { return other; } };
const write = (key, value) => { try { localStorage.setItem(key, JSON.stringify(value)); } catch { /* private browsing */ } };

// ---- Words and symbols
const pen = document.createElement('canvas').getContext('2d'), widths = new Map();
const wide = (text, size, weight = 600) => { const key = weight + '|' + size + '|' + text; if (!widths.has(key)) { pen.font = `${weight} ${size}px ${FONT}`; widths.set(key, Math.ceil(pen.measureText(text).width)); } return widths.get(key); };
const cut = (text, size, weight, room) => { if (wide(text, size, weight) <= room + 1) return text; let t = text; while (t.length > 1 && wide(t + '…', size, weight) > room) t = t.slice(0, -1); return t.trimEnd() + '…'; };
const words = (text, x, y, room, size, weight, fill, anchor = 'start') => room > 4 && text ? `<text x="${anchor === 'middle' ? x + room / 2 : x}" y="${y}" font-size="${size}" font-weight="${weight}" fill="${fill}" text-anchor="${anchor}">${esc(cut(String(text), size, weight, room))}</text>` : '';
const EXTRA = {
  weather: '<g opacity=".72"><circle cx="16.6" cy="8.4" r="3.5"/><path fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" d="M16.6 1.6v1.3M11.8 3.6l.9.9M21.4 3.6l-.9.9M23.4 8.4h-1.3M21.4 13.2l-.9-.9"/></g><path d="M6 20.4a4.3 4.3 0 0 1-.6-8.6 5.7 5.7 0 0 1 11 1.500 3.6 3.6 0 0 1-.6 7.100z"/>',
  playing: '<rect x="4.5" y="3" width="5.5" height="18" rx="1.8"/><rect x="14" y="3" width="5.5" height="18" rx="1.8"/>',
  paused: '<path d="M6 4.300c0-1.3 1.4-2 2.5-1.400l12 7.600c1 .7 1 2.2 0 2.900l-12 7.700c-1.1.7-2.5 0-2.5-1.400z"/>',
  back: '<path d="M12 5.800v12.400c0 1-1.1 1.5-1.9.9L1.9 13c-.7-.5-.7-1.5 0-2l8.2-6.100c.8-.6 1.9-.1 1.9.9zM23 5.800v12.400c0 1-1.1 1.5-1.9.9L12.9 13c-.7-.5-.7-1.5 0-2l8.2-6.100c.8-.6 1.9-.1 1.9.9z"/>',
  ahead: '<path d="M12 5.800v12.400c0 1 1.1 1.5 1.9.9l8.2-6.100c.7-.5.7-1.5 0-2l-8.2-6.100c-.8-.6-1.9-.1-1.9.9zM1 5.800v12.400c0 1 1.1 1.5 1.9.9l8.2-6.100c.7-.5.7-1.5 0-2L2.9 4.900C2.1 4.3 1 4.8 1 5.800z"/>',
  quiet: '<path d="M5 9.500c0-.6.5-1 1-1h3.200l5-4.300c.8-.7 2-.1 2 .9v13.800c0 1-1.2 1.6-2 .9l-5-4.300H6c-.5 0-1-.4-1-1z"/>',
  loud: '<path d="M1 9.500c0-.6.5-1 1-1h2.700l4.2-3.900c.8-.7 1.9-.1 1.9.9v13c0 1-1.1 1.6-1.9.9l-4.2-3.900H2c-.5 0-1-.4-1-1z"/><path fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" d="M14 9.300a4 4 0 0 1 0 5.400M17 6.800a7.8 7.8 0 0 1 0 10.400M20 4.400a11.5 11.5 0 0 1 0 15.2"/>',
  dim: '<circle cx="12" cy="12" r="4"/><path fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" d="M12 4.800v.1M12 19.100v.1M4.8 12h.1M19.1 12h.1M6.9 6.900l.1.1M17 17l.1.1M6.9 17.100l.1-.1M17 7l.1-.1"/>',
  muted: '<g fill="currentColor"><rect x="8.5" y="2.5" width="7" height="12" rx="3.5"/></g><path fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" d="M5.5 11a6.5 6.5 0 0 0 13 0M12 17.500v3.300M8.5 21h7M3.5 3l17 18"/>',
  plus: '<path fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" d="M12 5v14M5 12h14"/>',
  chevron: '<path fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" d="m15 5-7 7 7 7"/>',
  check: '<path fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" d="m5 12.5 4.5 4.500L19 6.5"/>',
  find: '<path fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" d="M17 10.500a6.5 6.5 0 1 1-13 0 6.5 6.5 0 1 1 13 0Zm-1.8 4.700L20 20"/>',
  copies: '<path fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round" d="M9 3.500h6l4 4V15a2 2 0 0 1-2 2H9a2 2 0 0 1-2-2V5.500a2 2 0 0 1 2-2zM7 7.500H6a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h7a2 2 0 0 0 2-2V17"/>',
  recent: '<path fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" d="M4.2 9.500a8.2 8.2 0 1 1-.2 4M2 7.500l2 3 3.2-1.800M12 8v4.500l3 1.6"/>',
  headphones: '<path fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" d="M4 15v-3a8 8 0 0 1 16 0v3"/><rect x="3" y="13.5" width="4.5" height="7" rx="1.8"/><rect x="16.5" y="13.5" width="4.5" height="7" rx="1.8"/>',
  left: '<rect x="2" y="4" width="20" height="16" rx="3.5" opacity=".4"/><path d="M5.5 4H12v16H5.500A3.5 3.5 0 0 1 2 16.500v-9A3.5 3.5 0 0 1 5.5 4z"/>',
  right: '<rect x="2" y="4" width="20" height="16" rx="3.5" opacity=".4"/><path d="M12 4h6.500A3.5 3.5 0 0 1 22 7.500v9a3.5 3.5 0 0 1-3.5 3.500H12z"/>',
  full: '<rect x="2" y="4" width="20" height="16" rx="3.5"/>', center: '<rect x="2" y="4" width="20" height="16" rx="3.5" opacity=".4"/><rect x="7" y="7.5" width="10" height="9" rx="2"/>',
};
const shapeOf = (name, glass) => EXTRA[name] || glass && glyphs[name] || flat[name] || '';
const icon = (name, cx, cy, size, color, glass = false) => `<g transform="translate(${cx - size / 2} ${cy - size / 2}) scale(${size / 24})" fill="${color}" color="${color}">${shapeOf(name, glass)}</g>`;
const svgIcon = (name, size = 14, glass = true) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">${shapeOf(name, glass)}</svg>`;

// ---- What is going on on this Mac
const SONGS = [['Moon Harbor', 'The Paper Lanterns', 214, 0], ['Slow Tide', 'Ana Vale', 187, 1], ['Copper Sky', 'North & Third', 241, 2]];
const now = () => Date.now(), minutes = s => Math.floor(s / 60) + ':' + String(Math.floor(s % 60)).padStart(2, '0');
const world = {
  song: 0, at: 90, playing: true, volume: 55, brightness: 72, dark: false, night: false, pin: false, micOff: false, keepAwake: null, timer: {end: now() + 1062e3, total: 1500, rest: false},
  output: 0, mixer: [70, 45, 80], safe: false, files: [], pads: read('brim-try-notes', ['Book the window table\nSend Mina the photos', '', '']), pad: 0, format: 0, colors: ['#FF6A45', '#2D5BFF', '#83F5D6'],
  clips: ['The useful notch.', 'https://github.com/Caylum-Hudson/brim', '#2D5BFF', '14 Harbor Street, Pier 3'].map(text => ({text, pinned: false})),
};
const OUTPUTS = [['MacBook Pro Speakers', 'loud'], ['Headphones', 'headphones', '80%']], MIXED = ['Music', 'Browser', 'Video call'];
const APPS = {'com.apple.Safari': ['Safari', '#1e8bff'], 'com.apple.Notes': ['Notes', '#f7c844'], 'com.apple.iCal': ['Calendar', '#f2554b'], 'com.apple.Music': ['Music', '#fa3c5a'], 'com.apple.mail': ['Mail', '#3aa0ff'], 'com.spotify.client': ['Spotify', '#1ed760'], 'com.figma.Desktop': ['Figma', '#a259ff'], 'com.tinyspeck.slackmacgap': ['Slack', '#7c2f7d']};
const appName = id => APPS[id]?.[0] || (id || '').split('.').pop() || 'App';
const appPicture = id => { const [name, color] = APPS[id] || [appName(id), '#7f8a99']; return `<rect width="32" height="32" rx="8" fill="${color}"/><text x="16" y="22" font-size="17" font-weight="700" fill="#fff" text-anchor="middle">${esc(name[0].toUpperCase())}</text>`; };
const drift = seed => .5 + .5 * Math.sin(now() / 4100 + seed) * Math.cos(now() / 9700 + seed * 3);
const load = {cpu: () => 14 + 22 * drift(1), gpuUsage: () => 8 + 18 * drift(2), ramUsage: () => 61 + 3 * drift(3), cpuTemperature: () => 46 + 6 * drift(4)};

// ---- What each widget says about itself (NotchReadout.swift)
const IDENTITY = {battery: ['Battery', 'accent'], cpu: ['CPU', 'sky'], ramUsage: ['Memory', 'violet'], gpuUsage: ['GPU', 'accent'], cpuTemperature: ['CPU Temp', 'coral'], sleep: ['Sleep', 'violet'], weather: ['Weather', 'amber'], inputsource: ['Input', 'sky'], music: ['Music', 'pink'], notchMiniMedia: ['Music', 'pink'], group: ['Group', 'accent'], nightShift: ['Night Shift', 'amber'], dnd: ['Focus Mode', 'violet'], pomodoro: ['Focus', 'amber'], network: ['Network', 'sky'], darkMode: ['Dark Mode', 'violet'], audioOutput: ['Sound', 'violet'], quickShortcut: ['Shortcut', 'amber'], appButton: ['App', 'accent'], notchProfile: ['Default', 'accent'], notchFileShelf: ['Shelf', 'accent'], notchAirDrop: ['AirDrop', 'accent'], notchScratchpad: ['Note', 'amber'], notchMirror: ['Mirror', 'sky'], notchClipboard: ['Clips', 'accent'], notchAppVolume: ['Volume', 'violet'], notchKeepAwake: ['Awake', 'coral'], notchRunawayAlert: ['Busy Apps', 'accent'], notchMeetingMode: ['Meeting', 'sky'], notchColorPicker: ['Color', 'pink'], notchConvert: ['Convert', 'accent']};
const left = until => Math.max(0, Math.ceil((until - now()) / 1000));
const clock = item => { const f = item.formatTemplate || 'HH:mm', d = new Date(), o = {}; if (/[HhKk]/.test(f)) { o.hour = 'numeric'; o.minute = '2-digit'; o.hourCycle = /H/.test(f) ? 'h23' : 'h12'; if (/s/.test(f)) o.second = '2-digit'; } if (/E/.test(f)) o.weekday = 'short'; if (/M/.test(f)) o.month = 'short'; if (/d/.test(f)) o.day = 'numeric'; if (item.timeZone) o.timeZone = item.timeZone; try { return new Intl.DateTimeFormat('en-US', o).format(d).replace(/^24:/, '00:'); } catch { return ''; } };
function readout(item) {
  const type = item.type, symbol = item.image?.studioSymbol, base = IDENTITY[type], r = {type, symbol: symbol || type, name: item.title?.trim() || base?.[0] || '', tint: base?.[1] || 'accent', kind: 'action', fill: item.background || null, spoken: ''};
  const say = value => { r.spoken = value; return r; }, gauge = (value, progress) => { r.kind = 'gauge'; r.value = String(value); r.progress = progress; return say(value); }, value = v => { r.kind = 'value'; r.value = String(v); return say(v); };
  switch (type) {
    case 'music': case 'notchMiniMedia': { const [title, artist, length, art] = SONGS[world.song]; return say(`${title} by ${artist}`), Object.assign(r, {kind: 'media', title, artist, art, progress: world.at / length, symbol: 'music'}); }
    case 'volume': return Object.assign(r, {kind: 'slider', name: 'Sound', value: world.volume, key: 'volume', low: 'quiet', high: 'loud'});
    case 'brightness': return Object.assign(r, {kind: 'slider', name: 'Display', value: world.brightness, key: 'brightness', low: 'dim', high: 'brightness'});
    case 'pomodoro': { const t = world.timer; r.glass = 'timer'; if (!t) return gauge(minutes((item.workTime || 1500)), 0); r.name = t.rest ? 'Break' : 'Focus'; return gauge(minutes(left(t.end)), left(t.end) / t.total); }
    case 'notchKeepAwake': { r.glass = 'timer'; const a = world.keepAwake; if (!a) { r.kind = 'toggle'; r.on = false; return say('Off'); } if (!a.end) { r.kind = 'toggle'; r.on = true; return say('On'); } return gauge(Math.max(1, Math.ceil(left(a.end) / 60)) + 'm', left(a.end) / a.total); }
    case 'weather': r.note = 'Sunny'; return value(item.units === 'metric' ? '18°' : '64°');
    case 'battery': r.glass = 'battery'; r.note = '4:36 left'; return gauge(82, .82);
    case 'timeButton': { const time = /[Hhms]/.test(item.formatTemplate || 'HH:mm'); r.glass = 'clock'; r.tint = 'sky'; r.symbol = time ? 'timeButton' : 'dateButton'; if (!item.title?.trim()) r.name = time ? new Intl.DateTimeFormat('en-US', {weekday: 'short', day: 'numeric', month: 'short'}).format(new Date()) : 'Date'; r.isDate = !time; return value(clock(item)); }
    case 'cpu': case 'ramUsage': case 'gpuUsage': { const v = Math.round(load[type]()); return gauge(v, v / 100); }
    case 'cpuTemperature': { const v = Math.round(load.cpuTemperature()); return gauge(v + '°', v / 100); }
    case 'systemMonitor': { const all = {cpu: ['cpu', 'CPU'], gpu: ['gpuUsage', 'GPU'], memory: ['ramUsage', 'MEM'], temperature: ['cpuTemperature', 'TEMP']}; r.kind = 'gauges'; r.list = (item.metrics || ['cpu']).filter(m => all[m]).map(m => { const v = Math.round(load[all[m][0]]()); return {symbol: all[m][0], name: all[m][1], value: String(v), progress: v / 100}; }); r.name = 'Monitor'; return say(r.list.map(g => g.name + ' ' + g.value).join(', ')); }
    case 'network': { const n = x => (x * 9.4 + .2).toFixed(1) + ' MB/s'; r.kind = 'rows'; r.rows = [['down', n(drift(5))], ['up', n(drift(6) * .3)]]; return say(r.rows.map(x => x[1]).join(', ')); }
    case 'darkMode': r.kind = 'toggle'; r.on = world.dark; return say(r.on ? 'On' : 'Off');
    case 'nightShift': r.kind = 'toggle'; r.on = world.night; return say(r.on ? 'On' : 'Off');
    case 'notchPin': r.kind = 'toggle'; r.on = world.pin; r.name = r.on ? 'Pinned' : 'Pin'; return say(r.on ? 'On' : 'Off');
    case 'micMute': r.kind = 'toggle'; r.on = world.micOff; r.name = r.on ? 'Muted' : 'Mic On'; r.tint = r.on ? 'red' : 'accent'; if (r.on) r.symbol = 'muted'; return r;
    case 'dnd': r.glass = 'focus'; return r;
    case 'audioOutput': r.glass = 'output'; r.name = 'Sound'; return value(OUTPUTS[world.output][0]);
    case 'notchAppVolume': r.symbol = 'notchAppVolume'; return gauge(world.volume, world.volume / 100);
    case 'notchFileShelf': r.kind = 'files'; r.files = world.files; return say(world.files.length + (world.files.length === 1 ? ' item' : ' items'));
    case 'notchClipboard': return world.clips.length ? value(world.clips.length) : r;
    case 'notchScratchpad': { r.glass = 'button'; const line = world.pads[world.pad].split('\n').find(x => x.trim()); return line ? value(line.replace(/^- \[.\] /, '').slice(0, 40)) : r; }
    case 'notchColorPicker': r.glass = 'button'; r.swatch = world.colors[0]; return world.colors[0] ? value(world.colors[0]) : r;
    case 'notchRunawayAlert': r.glass = 'alert'; return value('Calm');
    case 'notchMeetingMode': r.symbol = 'dateButton'; r.name = 'Team call'; return value('45m');
    case 'upnext': r.symbol = 'dateButton'; r.tint = 'sky'; r.name = '11:30 AM'; return value('Team call');
    case 'inputsource': return value('US');
    case 'notchProfile': r.name = 'Default'; return r;
    case 'dock': return Object.assign(r, {kind: 'apps', name: 'Dock', apps: Object.keys(APPS).slice(0, 6)});
    case 'appBlock': return Object.assign(r, {kind: 'apps', name: 'App Block', apps: item.apps?.length ? item.apps : Object.keys(APPS).slice(0, 3)});
    case 'appButton': r.app = item.bundleId || 'com.apple.Safari'; r.name = item.showLabel === false ? '' : item.title?.trim() || appName(r.app); return r;
    case 'windowSnap': return item.mode && item.mode !== 'strip' ? Object.assign(r, {name: 'Snap', symbol: {leftHalf: 'left', rightHalf: 'right', maximize: 'full', center: 'center'}[item.mode]}) : Object.assign(r, {kind: 'strip', name: 'Window Snap', parts: ['left', 'center', 'right', 'full']});
    case 'quickShortcut': r.name = item.title?.trim() || item.shortcut || 'Shortcut'; return r;
    case 'staticButton': { const session = item.actions?.some(a => a.action === 'launchSession'); if (!symbol) r.symbol = session ? (/work/i.test(r.name) ? 'work' : 'study') : ''; return r; }
    default: r.name = r.name || (base ? base[0] : ''); return r;
  }
}
// The full name, for people who can't see the picture.
const called = (item, r) => names[item.image?.studioSymbol] || (item.type === 'timeButton' && r.isDate ? 'Date' : names[item.type]) || r.name || 'Widget';

// ---- How wide (NotchTile.size, NotchGlass.size)
const span = n => n * 64 + (n - 1) * 12;
const plain = r => { const t = r.value; return /^\d+$/.test(t) ? t + (r.type === 'weather' ? '°' : '%') : t; };
function module(r) { // Which Liquid Glass module a readout becomes.
  const capsule = (title, status, more) => ({m: 'capsule', title, status, ...more}), button = more => ({m: 'button', ...more});
  switch (r.kind) {
    case 'media': return {m: 'media'};
    case 'slider': case 'apps': case 'strip': return {m: r.kind};
    case 'toggle': return button({on: r.on, tint: r.tint === 'red' ? '#ff453a' : null});
    case 'gauge': return r.glass === 'battery' ? capsule(plain(r), r.note) : r.glass === 'timer' ? capsule(r.value, r.name, {progress: r.progress, count: r.progress > 0}) : capsule(plain(r), r.name, {progress: r.progress});
    case 'gauges': return {m: 'gauges'};
    case 'value': if (r.glass === 'button' || r.glass === 'alert') return button({swatch: r.swatch}); if (r.glass === 'clock') return {m: 'label', title: r.value, status: r.isDate ? '' : r.name}; if (r.glass === 'output') return capsule(r.value, 'Sound Output'); return capsule(r.value, r.note || r.name);
    case 'rows': return {m: 'capsule', title: '↓ ' + r.rows[0][1], status: '↑ ' + r.rows[1][1], symbol: 'network'};
    case 'files': return r.files.length ? {m: 'files'} : button();
    default: if (r.glass === 'focus') return capsule('Focus', 'Settings', {tint: '#6d7cff'}); return r.symbol && shapeOf(r.symbol) || r.app ? button() : {m: 'label', title: r.name, status: ''};
  }
}
function sizeOf(r, look) {
  const fixed = (w, mini = false) => ({w, min: w, mini, steps: []});
  if (look === 'glass') {
    const m = module(r), capsule = (rank, w = span(2)) => ({w, min: 64, steps: [[64, rank]]});
    switch (m.m) {
      case 'media': return {w: span(4), min: 64, steps: [[span(3), 5], [span(2), 6], [64, 7]]};
      case 'slider': return r.key === 'volume' ? {w: span(4), min: span(3), steps: [[span(3), -1]]} : fixed(span(3));
      case 'capsule': return capsule(r.kind === 'rows' ? 0 : r.kind === 'gauge' ? 1 : r.glass === 'output' ? 4 : 2);
      case 'gauges': return capsule(1, span(r.list.length > 2 ? 3 : r.list.length));
      case 'files': return capsule(3);
      case 'label': return m.status ? capsule(2) : fixed(wide(m.title, 12) <= 50 ? 64 : span(2));
      case 'apps': return {w: r.apps.length * 40 + 24, min: span(2), steps: r.apps.length * 40 + 24 > span(3) ? [[span(3), 8]] : []};
      case 'strip': return fixed(span(2));
      default: return fixed(64);
    }
  }
  if (look === 'classic') { const label = classicWords(r); return r.kind === 'slider' ? fixed(96) : r.kind === 'apps' ? fixed(r.apps.length * 30 + 8) : r.kind === 'strip' ? fixed(124) : fixed(Math.min(150, Math.max(34, (label ? wide(label, 12.5) + 18 : 14) + (shapeOf(r.symbol) || r.app ? 20 : 0)))); }
  const blocks = look === 'blocks', pad = blocks ? 10 : 6, action = () => { const label = r.name ? wide(r.name, 11, 500) + 5 : 0; return {w: Math.min(118, 15 + label + 18), min: Math.min(78, 15 + label + 14), mini: true, steps: []}; };
  switch (r.kind) {
    case 'media': { const w = clamp(Math.max(wide(r.title, 13.5), wide(r.artist, 11, 500)), 72, 110); return {w: 65 + w + pad, min: 65 + 78 + pad, steps: []}; }
    case 'slider': return fixed(110);
    case 'apps': return {w: r.apps.length * 34 + 10, min: Math.min(150, r.apps.length * 34 + 10), steps: []};
    case 'strip': return fixed(140);
    case 'gauge': { if (!blocks) return fixed(56); const n = wide(r.value, valueSize(r.value)) + 20; return {w: Math.min(96, Math.max(50, n, 34 + wide(r.name, 11, 500))), min: Math.max(48, n), steps: []}; }
    case 'gauges': return fixed(Math.max(1, r.list.length) * (blocks ? 44 : 55) + (blocks ? 12 : 1));
    case 'value': { const n = wide(r.value, valueSize(r.value)) + pad * 2; return {w: Math.min(128, Math.max(50, n, 34 + wide(r.name, 11, 500))), min: Math.min(96, Math.max(46, n)), steps: []}; }
    case 'rows': return fixed(19 + 70 + pad * 2);
    case 'files': return r.files.length ? fixed(28 + (r.files.length - 1) * 14 + 16 + wide(String(r.files.length), 20) + pad * 2) : {w: 74, min: 56, steps: []};
    default: return action();
  }
}
const valueSize = v => v.length > 9 ? 13 : v.length > 6 ? 15.5 : 19;
const classicWords = r => r.kind === 'media' ? r.title : r.kind === 'gauge' ? plain(r) : r.kind === 'value' ? r.value : r.kind === 'gauges' ? r.list.map(g => g.value + '%').join('  ') : r.kind === 'rows' ? r.rows[0][1] : r.kind === 'files' ? (r.files.length ? String(r.files.length) : 'Drop files') : r.name;

// ---- Drawing. Every tile is one picture in points, so it is as sharp as the screen allows.
const WHITE = 'rgba(255,255,255,.97)', SOFT = 'rgba(255,255,255,.7)', INK = '#0b1416';
let palette = palettes[0];
const COLORS = {coral: '#ffa98f', sky: '#9ed0ff', red: '#ff8f85', pink: '#ffa6d1'};
const tinted = tint => tint === 'accent' ? palette.rim : tint === 'violet' ? (palette.id === 'iris' ? '#9ee7d4' : '#c9b0ff') : tint === 'amber' ? (palette.id === 'daybreak' ? '#ffe08f' : '#ffd18a') : COLORS[tint];
const isLight = hex => { const n = parseInt(hex.slice(1, 7), 16); return (.2126 * (n >> 16) + .7152 * (n >> 8 & 255) + .0722 * (n & 255)) / 255 > .45; };
const rect = (x, y, w, h, r, fill) => `<rect x="${x}" y="${y}" width="${Math.max(0, w)}" height="${h}" rx="${r}" fill="${fill}"/>`;
const art = (n, x, y, side, r) => `<svg x="${x}" y="${y}" width="${side}" height="${side}" viewBox="0 0 200 200"><g clip-path="inset(0 round ${r * 200 / side}px)"><rect width="200" height="200" rx="${r * 200 / side}" fill="url(#art${n})"/>${n === 0 ? '<circle cx="100" cy="88" r="38" fill="#ffe6b3" opacity=".95"/><path d="M0 134C70 82 120 174 200 142V200H0z" fill="#291752"/>' : n === 1 ? '<path d="M0 96c50-34 90 30 200-14v118H0z" fill="#fff" opacity=".25"/><path d="M0 134c60-30 110 30 200-10v76H0z" fill="#fff" opacity=".35"/>' : '<circle cx="66" cy="70" r="22" fill="#fff" opacity=".9"/><path d="m0 200 78-92 42 46 30-30 50 76z" fill="#3a1408" opacity=".75"/>'}</g></svg>`;
const ring = (cx, cy, r, value, width, track = 'rgba(255,255,255,.2)') => `<circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="${track}" stroke-width="${width}"/>${value > .004 ? `<circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="#fff" stroke-width="${width}" stroke-linecap="round" pathLength="100" stroke-dasharray="${value * 100} 100" transform="rotate(-90 ${cx} ${cy})"/>` : ''}`;
const arc = (cx, cy, r, from, sweep, width, color) => { const p = a => [cx + r * Math.cos(a * Math.PI / 180), cy + r * Math.sin(a * Math.PI / 180)], [x1, y1] = p(from), [x2, y2] = p(from + sweep); return `<path d="M${x1} ${y1}A${r} ${r} 0 ${sweep > 180 ? 1 : 0} 1 ${x2} ${y2}" fill="none" stroke="${color}" stroke-width="${width}" stroke-linecap="round"/>`; };
const sheets = (files, x, y, step, w, h) => files.slice(-3).map((name, i) => `<g transform="rotate(${[-9, 4, -2][i]} ${x + i * step + w / 2} ${y + h / 2})"><svg x="${x + i * step}" y="${y}" width="${w}" height="${h}" viewBox="0 0 27 34" preserveAspectRatio="none"><rect width="27" height="34" rx="4" fill="#fff"/><image href="assets/home/${name}.webp" x="-12" width="51" height="34" preserveAspectRatio="xMidYMid slice" clip-path="inset(0 12px round 3.5px)"/></svg></g>`).join('');
const app = (id, x, y, side) => `<svg x="${x}" y="${y}" width="${side}" height="${side}" viewBox="0 0 32 32">${appPicture(id)}</svg>`;

function drawGlass(r, w) {
  const h = 64, m = module(r), circle = w < 100, sym = m.symbol || r.symbol;
  if (m.m === 'capsule') {
    if (circle && m.count) return ring(32, 32, 24.75, m.progress, 2.5) + words(m.title, 4, 36.75, 56, wide(m.title, 11.7) <= 41 ? 11.7 : 10, 600, WHITE, 'middle');
    if (circle && m.progress != null) return drawGauge({symbol: sym, name: r.name.slice(0, 4), value: m.title, progress: m.progress}, 32);
    if (circle) { const number = /\d/.test(m.title) && wide(m.title, 11) <= 50; return number ? icon(sym, 32, 25, 20, '#fff', true) + words(m.title, 4, 49, 56, 11, 600, WHITE, 'middle') : icon(sym, 32, 32, 27, '#fff', true); }
    const head = m.progress != null ? ring(32, 32, 16.25, m.progress, 3.5) + icon(sym, 32, 32, 16, '#fff', true) : `<circle cx="32" cy="32" r="18" fill="rgba(255,255,255,.25)"/>` + icon(sym, 32, 32, 21, m.tint || '#fff', true);
    return head + words(m.title, 56, 28.5, w - 64, 12, 600, WHITE) + words(m.status, 56, 44.5, w - 64, 11, 400, SOFT);
  }
  switch (m.m) {
    case 'media': {
      if (circle) return art(r.art, 12, 12, 40, 10);
      const room = w >= 216 ? w - 60 - (w > 250 ? 112 : 90) : w - 72, light = 'rgba(255,255,255,.9)';
      return art(r.art, 12, 12, 40, 10) + words(r.title, 60, 28, room, 12, 600, WHITE) + words(r.artist, 60, 43.5, room, 11, 400, SOFT) + (w >= 216 ? transport(w).map(([name, x], i) => icon(name, x, 32, i === 1 ? 20 : 20.5, light)).join('') : '');
    }
    case 'slider': { const v = r.value / 100, from = 34, to = w - 40; return words(r.name, 16, 23, w - 32, 12, 600, WHITE) + icon(r.low, 21.5, 42, 15, v ? '#fff' : 'rgba(255,255,255,.5)') + icon(r.high, w - 23, 42, 18, v ? '#fff' : 'rgba(255,255,255,.5)') + rect(from, 40, to - from, 4, 2, 'rgba(255,255,255,.18)') + (v ? rect(from, 40, Math.max(4, (to - from) * v), 4, 2, '#fff') : ''); }
    case 'button': {
      if (r.app) return app(r.app, 14, 14, 36);
      const ink = m.tint || (m.on ? '#000' : '#fff');
      return (m.on ? '<circle cx="32" cy="32" r="32" fill="#fff"/>' : r.fill ? `<circle cx="32" cy="32" r="32" fill="${r.fill}" opacity=".35"/>` : '') + (r.swatch ? `<circle cx="32" cy="32" r="11" fill="${r.swatch}" stroke="#fff" stroke-width="2"/>` : icon(r.symbol, 32, 32, 27, ink, true));
    }
    case 'gauges': { const list = circle ? r.list.slice(0, 1) : r.list, inset = circle ? 4 : 14, each = (w - inset * 2) / list.length; return list.map((g, i) => drawGauge({...g, value: g.value + (g.name === 'TEMP' ? '°' : '%')}, inset + each * (i + .5))).join(''); }
    case 'files': { const f = r.files, x = 16 + (Math.min(f.length, 3) - 1) * 10 + 37; return circle ? sheets(f, 32 - 12 - (Math.min(f.length, 3) - 1) * 4, 17, 8, 24, 30) : sheets(f, 16, 15, 10, 27, 34) + words(f.length === 1 ? '1 file' : f.length + ' files', x, 28.5, w - x - 10, 12, 600, WHITE) + words('Shelf', x, 44.5, w - x - 10, 11, 400, SOFT); }
    case 'label': if (m.status && !circle) return words(m.title, 8, 32.5, w - 16, 15, 600, WHITE, 'middle') + words(m.status, 8, 47, w - 16, 11, 400, SOFT, 'middle'); if (m.status) return words(m.title, 4, 37.5, w - 8, 15, 600, WHITE, 'middle'); { const dot = r.fill && !circle ? 12 : 0, tw = Math.min(wide(m.title, 12), w - 14 - dot), x = (w - dot - tw) / 2; return (dot ? `<circle cx="${x + 3.5}" cy="32" r="3.5" fill="${r.fill}"/>` : r.fill ? `<circle cx="32" cy="32" r="32" fill="${r.fill}" opacity=".35"/>` : '') + words(m.title, x + dot, 36.25, tw, 12, 600, WHITE); }
    case 'apps': return r.apps.slice(0, Math.floor((w - 16) / 40)).map((id, i, a) => app(id, (w - a.length * 40) / 2 + i * 40 + 3, 15, 34)).join('');
    case 'strip': return r.parts.map((name, i) => icon(name, w / 2 - 45 + i * 30, 32, 21, '#fff')).join('');
  }
  return '';
}
const transport = w => { const gap = w > 250 ? 34.5 : 27, end = w - 26; return [['back', end - gap * 2], [world.playing ? 'playing' : 'paused', end - gap], ['ahead', end]]; };
const drawGauge = (g, x) => arc(x, 33.5, 21.5, 135, 270, 5, 'rgba(255,255,255,.25)') + (g.progress > .004 ? arc(x, 33.5, 21.5, 135, 270 * clamp(g.progress, .01, 1), 5, '#fff') : '') + words(g.value, x - 19, wide(g.value, 15) > 32 ? 37.8 : 38.9, 38, wide(g.value, 15) > 32 ? 12 : 15, 600, WHITE, 'middle') + words(({cpu: 'CPU', ramUsage: 'MEM', gpuUsage: 'GPU', cpuTemperature: 'TEMP', notchAppVolume: 'VOL', notchKeepAwake: 'TIME'}[g.symbol] || g.name).toUpperCase(), x - 14, 53.5, 28, 8, 600, SOFT, 'middle');

function drawPieces(r, w, h, look, mini) {
  const blocks = look === 'blocks', tint = tinted(r.tint), on = r.kind === 'toggle' && r.on, dark = {tint: INK, text: INK, soft: 'rgba(11,20,22,.78)', track: 'rgba(0,0,0,.18)'}, light = {tint, text: WHITE, soft: SOFT, track: 'rgba(255,255,255,.18)'};
  let ink = light, back = '';
  const own = ['slider', 'apps', 'strip'].includes(r.kind);
  if (r.fill && (blocks || mini) && !own) { back = r.fill; ink = isLight(r.fill) ? dark : {...light, tint: '#fff'}; }
  else if (on) { back = tint; ink = dark; }
  else if (blocks && r.kind === 'media') { back = 'url(#mediaBlock)'; ink = {tint: '#fff', text: '#fff', soft: 'rgba(255,222,237,.95)', track: 'rgba(255,255,255,.3)'}; }
  else if (blocks && ['action', 'toggle'].includes(r.kind)) back = tint + '33';
  else if (blocks && !own) { back = tint; ink = dark; }
  else if (mini) back = 'rgba(255,255,255,.09)';
  let out = back ? rect(0, 0, w, h, mini ? 10 : 15, back) : '';
  const logo = (name, x, y, side) => r.app ? app(r.app, x, y, side) : r.swatch && name === r.symbol ? `<circle cx="${x + side / 2}" cy="${y + side / 2}" r="${side * .42}" fill="${r.swatch}" stroke="#fff" stroke-width="1.5"/>` : icon(name, x + side / 2, y + side / 2, side * 1.08, ink.tint);
  const has = r.app || shapeOf(r.symbol);
  if (mini) {
    const side = !has ? 0 : r.name ? 15 : 18, gap = has && r.name ? 5 : 0, room = Math.min(w - side - gap - 10, wide(r.name, 11, 500) + 1), x = Math.max(5, (w - side - gap - Math.max(0, room)) / 2);
    return out + (has ? logo(r.symbol, x, h / 2 - side / 2, side) : '') + (room > 8 ? words(r.name, x + side + gap, h / 2 + 3.9, room, 11, 500, ink.text) : '');
  }
  const level = (v, x, y, room) => rect(x, y, room, 4, 2, ink.track) + (v > 0 ? rect(x, y, Math.max(4, room * v), 4, 2, ink.tint) : '');
  const dial = (g, cx, color) => { const size = g.value.length > 4 ? 12 : g.value.length > 2 ? 14 : 18; let s = size; while (wide(g.value, s) > 35 && s > 9) s--; return arc(cx, 29, 22, 130, 280, 4.5, ink.track) + (g.progress > .004 ? arc(cx, 29, 22, 130, 280 * clamp(g.progress, .01, 1), 4.5, color) : '') + words(g.value, cx - 25, 28 + s * .36, 50, s, 600, ink.text, 'middle') + icon(g.symbol, cx, 48, 14.5, color); };
  const number = (value, progress) => { const room = w - 16, named = r.name && room >= 17 + wide(r.name, 11, 500), side = named ? 13 : 16; let s = valueSize(value); while (wide(value, s) > room && s > 11) s--; return logo(r.symbol, 10, named ? 9 : 7, side) + (named ? words(r.name, 27, 19.2, room - 17, 11, 500, ink.soft) : '') + words(value, 10, (progress == null ? 39 : 34.5) + s * .36, room, s, 600, ink.text) + (progress == null ? '' : level(progress, 10, 49, w - 20)); };
  switch (r.kind) {
    case 'media': { const side = blocks ? 44 : 50, x0 = blocks ? 7 : 4, x = x0 + side + (blocks ? 9 : 11), room = w - x - (blocks ? 10 : 6); return out + art(r.art, x0, 29 - side / 2, side, blocks ? 9 : 12) + words(r.title, x, 22, room, 13.5, 600, ink.text) + words(world.playing ? r.artist : 'Paused', x, 37.6, room, 11, 500, ink.soft) + level(r.progress, x, 45, room); }
    case 'gauge': return out + (blocks ? number(r.value, r.progress) : dial(r, w / 2, ink.tint));
    case 'gauges': { const inset = blocks ? 6 : 0, each = (w - inset * 2) / r.list.length; return out + r.list.map((g, i) => { const x = inset + each * i, c = x + each / 2; return blocks ? icon(g.symbol, c, 13, 15, ink.tint) + words(g.value, x, 39, each, g.value.length > 2 ? 14 : 17, 600, ink.text, 'middle') + level(g.progress, x + 5, 49, each - 10) : dial(g, c, [COLORS.sky, tinted('violet'), palette.rim, COLORS.coral][i % 4]); }).join(''); }
    case 'value': return out + number(r.value, null);
    case 'rows': return out + r.rows.map(([name, text], i) => icon(name, (blocks ? 10 : 6) + 6.5, i ? 39.5 : 18.5, 13, ink.tint) + words(text, (blocks ? 10 : 6) + 19, i ? 44 : 23, w - 25, 12.5, 600, ink.text)).join('');
    case 'files': { const f = r.files, pad = blocks ? 10 : 6, n = wide(String(f.length), 20); if (!f.length) return out + logo(r.symbol, w / 2 - 11, 9, 22) + words(w > 66 ? 'Drop files' : 'Shelf', 3, 47.6, w - 6, 11, 500, ink.text, 'middle'); return out + sheets(f, pad, 11, 14, 28, 36) + words(String(f.length), w - pad - n, 36, n + 2, 20, 600, ink.text); }
    case 'slider': { const v = r.value / 100, x = 12, room = w - 24; return icon(r.key === 'volume' ? 'volume' : 'brightness', x + 7, 17, 14, tinted('violet')) + words(r.name, x + 19, 21, room, 11, 500, SOFT) + rect(x, 37, room, 4, 2, 'rgba(255,255,255,.25)') + rect(x, 37, room * v, 4, 2, 'rgba(255,255,255,.6)') + rect(x + (room - 20) * v, 31, 20, 16, 8, '#fff'); }
    case 'apps': return r.apps.slice(0, Math.floor((w - 6) / 34)).map((id, i) => app(id, 7 + i * 34, 14, 30)).join('');
    case 'strip': return r.parts.map((name, i) => rect(4 + i * 34, 14, 30, 30, 8, 'rgba(255,255,255,.09)') + icon(name, 19 + i * 34, 29, 18, palette.rim)).join('');
    default: return out + (r.name ? (has ? logo(r.symbol, w / 2 - 11, 9, 22) : '') + words(r.name, 4, has ? 47.6 : 33, w - 8, 11, 500, ink.text, 'middle') : logo(r.symbol, w / 2 - 11, 18, 22));
  }
}
function drawClassic(r, w, h) {
  const on = r.kind === 'toggle' && r.on, back = r.kind === 'slider' || r.kind === 'apps' ? '' : rect(.5, .5, w - 1, h - 1, 8, r.fill || (on ? palette.rim : 'rgba(255,255,255,.1)')), ink = on || r.fill && isLight(r.fill) ? INK : WHITE, y = h / 2;
  if (r.kind === 'slider') return rect(6, y - 2, w - 12, 4, 2, 'rgba(255,255,255,.3)') + rect(6 + (w - 32) * r.value / 100, y - 8, 20, 16, 8, '#fff');
  if (r.kind === 'apps') return r.apps.map((id, i) => app(id, 5 + i * 30, y - 13, 26)).join('');
  if (r.kind === 'strip') return back + r.parts.map((name, i) => icon(name, 19 + i * 29, y, 17, palette.rim)).join('');
  const label = classicWords(r), has = r.app || shapeOf(r.symbol), tw = Math.min(wide(label, 12.5), w - (has ? 32 : 12)), x = (w - tw - (has ? (label ? 20 : 15) : 0)) / 2;
  return back + (r.app ? app(r.app, x, y - 7.5, 15) : has ? icon(r.symbol, x + 7.5, y, 15, on ? INK : tinted(r.tint)) : '') + words(label, x + (has ? 20 : 0), y + 4.4, tw + 1, 12.5, 600, ink);
}

// ---- Where everything goes (NotchPieceLayout)
const ZONES = ['leftWing', 'bar', 'rightWing'], ORDER = ['left', 'center', 'right'];
function rows(items, one) {
  const bar = items.filter(i => one || !i.notchZone), exact = bar.length && bar.every(i => i.studioPosition !== undefined);
  bar.sort((a, b) => exact ? a.studioPosition - b.studioPosition : ORDER.indexOf(a.align || 'center') - ORDER.indexOf(b.align || 'center'));
  return one ? [[], bar, []] : [items.filter(i => i.notchZone === 'leftWing'), bar, items.filter(i => i.notchZone === 'rightWing')];
}
function arrange(zones, look, hold = false) {
  const glass = look === 'glass', gap = glass ? 12 : 5, pad = glass ? 6 : 5, between = glass ? 12 : 8, high = glass ? 64 : 58, top = 35 + pad;
  const list = zones.map(zone => zone.map(item => { const r = item.readout || readout(item), s = sizeOf(r, look), short = !!s.mini; if (item.notchTall) s.mini = false; return {id: item.studioId, item, r, ...s, short, spot: item.spot}; }));
  if (look === 'classic') return classic(list, hold);
  const columns = tiles => { const out = []; for (const t of tiles) { const last = out.at(-1); if (t.mini && !t.item.notchAlone && last?.length === 1 && last[0].mini && !last[0].item.notchAlone) last.push(t); else out.push([t]); } return out; };
  let stacks = list.map(columns);
  const width = (stack, shrink) => stack.length ? stack.reduce((n, c) => n + Math.max(...c.map(t => Math.round(t.w - (t.w - t.min) * shrink))), 0) + gap * (stack.length - 1) : hold ? 64 : 0;
  const chrome = () => { const n = stacks.filter(s => s.length || hold).length; return n * pad * 2 + Math.max(0, n - 1) * between; }, total = shrink => stacks.reduce((n, s) => n + width(s, shrink), 0) + chrome();
  let shrink = 0;
  if (glass) for (;;) { // Capsules become circles one at a time, the least important first and from the right.
    if (total(0) <= ROOM) break; let next = null;
    for (const t of list.flat()) if (t.steps.length && t.steps[0][1] <= (next?.steps[0][1] ?? 1e9)) next = t;
    if (!next) break; next.w = next.steps.shift()[0];
  } else if (total(0) > ROOM) shrink = clamp((total(0) - ROOM) / Math.max(1, total(0) - total(1)), 0, 1);
  const over = Math.max(0, total(shrink) - ROOM), full = stacks.map(s => width(s, shrink)), seen = [...full];
  for (let extra = over; extra > .5;) { const i = seen.indexOf(Math.max(...seen)), rest = [...seen].sort((a, b) => b - a)[1] || 0, off = Math.min(extra, Math.max(8, seen[i] - rest)); seen[i] -= off; extra -= off; }
  let x = MID - (seen.reduce((a, b) => a + b, 0) + chrome()) / 2; const pieces = [], tiles = [];
  stacks.forEach((stack, zone) => {
    if (!stack.length && !hold) { pieces.push(null); return; }
    const piece = {zone, x, y: 35, w: seen[zone] + pad * 2, h: high + pad * 2, empty: !stack.length, extra: full[zone] - seen[zone]}; pieces.push(piece);
    let at = x + pad; for (const column of stack) { const w = Math.max(...column.map(t => Math.round(t.w - (t.w - t.min) * shrink))); column.forEach((t, i) => tiles.push({...t, zone, x: at, w, y: top + (column.length > 1 && i ? 31 : 0), h: column.length > 1 ? 27 : high, half: column.length > 1})); at += w + gap; }
    x += piece.w + between;
  });
  return {look, pieces, tiles, over, pairs: stacks.flatMap(s => s.filter(c => c.length > 1).map(c => c.map(t => t.id))), bottom: 35 + high + pad * 2};
}
function classic(list) {
  const tiles = [], side = 1110 / 2 - CAMERA / 2 - 34, put = (row, x, y, zone, h) => { for (const t of row) { tiles.push({...t, zone, x, y, h}); x += t.w + 6; } }, sum = row => row.reduce((n, t) => n + t.w + 6, -6);
  const over = []; for (const [zone, name] of [[0, 'left'], [2, 'right']]) if (sum(list[zone]) > side) over.push(name);
  put(list[0], MID - 1110 / 2 + 13, 4, 0, 27); put(list[2], MID + 1110 / 2 - 13 - sum(list[2]), 4, 2, 27); put(list[1], MID - Math.min(1070, sum(list[1])) / 2, 44, 1, 29);
  return {look: 'classic', tiles, over: 0, overflow: over, pairs: [], bottom: 86, pieces: [{zone: 1, x: MID - 555, y: 0, w: 1110, h: 86}]};
}

// ---- The notch on the page
const host = {isOpen: false, tray: false, editing: false, selected: null, carrying: false, look: 'glass'};
const stored = read('brim-try', null);
const withIds = items => items.map((item, i) => ({...item, studioId: item.studioId || `w${i}-${item.type}`}));
// The page opens with Everyday, the notch the app starts everyone on.
const starting = () => copy(setups[0].items);
let workspace = stored?.workspace || null, layout = withIds(workspace?.profiles?.default?.items || starting()), draft = null, draftRow = false, group = null, carry = null, plan = null, pop = null, pointer = [0, 0], changed = !!workspace, settle = 0;
host.look = LOOKS[stored?.look] ? stored.look : 'glass';
palette = palettes.find(p => p.id === workspace?.settings?.palette) || palettes[0];
const keep = () => { write('brim-try', {workspace, look: host.look}); changed = true; host.onLayout?.(); };

const bar = $('bar'), nodes = new Map(), pieceNodes = [0, 1, 2].map(i => { const p = el('div', 'piece'); p.dataset.zone = i; bar.append(p); return p; });
bar.insertAdjacentHTML('afterbegin', `<svg width="0" height="0" style="position:absolute" aria-hidden="true"><defs>${[['#fa9e59', '#cc4080', '#3d2678'], ['#0f4c81', '#3aa6b9', '#c1ecE4'], ['#f7b267', '#f25c54', '#6d2e46']].map((c, i) => `<linearGradient id="art${i}" x1=".3" y1="0" x2=".7" y2="1">${c.map((s, j) => `<stop offset="${j / 2}" stop-color="${s}"/>`).join('')}</linearGradient>`).join('')}<linearGradient id="mediaBlock"><stop stop-color="#c24a82"/><stop offset="1" stop-color="#6b3ba1"/></linearGradient></defs></svg>`);
const scrolled = [0, 0, 0];
// What is put away waits, small, where it comes from: the row at the camera, and the open shelf at its own widget.
// While the shelf is open the row only draws back a little toward it.
const source = () => { const t = plan.tiles.find(t => t.item.type === 'notchFileShelf') || plan.tiles.find(t => t.item.type === 'notchAirDrop'); return host.isOpen && t ? {x: t.x + t.w / 2, y: t.y + t.h / 2, w: t.w} : {x: MID, y: host.look === 'classic' ? 0 : 33, w: CAMERA}; };
const startSize = (from, wide) => clamp(from.w / Math.max(1, wide), .2, .6);
const putAway = (box, about, s) => `--dx:${(about.x - box.x - box.w / 2) * (1 - s)}px;--dy:${(about.y - box.y - box.h / 2) * (1 - s)}px;--s:${s}`;
const current = () => { if (draft) return draft; if (group) { const g = layout.find(i => i.studioId === group); if (g?.items?.length) return [{type: 'leave', studioId: 'leave', align: 'left', readout: {type: 'leave', symbol: 'chevron', name: 'Back', tint: 'accent', kind: 'action', spoken: ''}}, ...withIds(g.items).map((x, i) => ({...x, studioId: 'g' + i, notchZone: undefined, align: 'center', studioPosition: undefined}))]; group = null; } return layout; };
function zonesNow() {
  const zones = rows(current(), !!(draft && draftRow) || !!group);
  if (!carry) return zones;
  const out = zones.map(z => z.filter(i => i.studioId !== carry.item.studioId)), t = carry.target;
  if (t && !t.groupId) { const zone = out[ZONES.indexOf(t.zone)], at = zone.findIndex(i => i.studioId === t.beforeId); zone.splice(at < 0 ? zone.length : at, 0, {...carry.item, spot: true, notchAlone: undefined}); }
  return out;
}
function paint() {
  const open = host.isOpen && !host.tray, look = host.look;
  plan = arrange(zonesNow(), look, !!carry);
  bar.dataset.look = look; bar.classList.toggle('open', open); bar.classList.toggle('aside', host.isOpen && host.tray); bar.classList.toggle('editing', host.editing);
  const from = source(), about = host.isOpen && host.tray ? from : {x: MID, y: look === 'classic' ? 0 : 33, w: CAMERA}, s = host.isOpen && host.tray ? .94 : startSize(about, Math.max(0, ...plan.tiles.map(t => t.x + t.w)) - Math.min(WIDE, ...plan.tiles.map(t => t.x)));
  bar.style.setProperty('--rim', palette.rim); bar.style.setProperty('--accent', look === 'glass' ? '#fff' : palette.rim);
  const paints = [palette.pieceLeft, palette.pieceMiddle, palette.pieceRight], rims = [palette.rim, '#ffffff', palette.pieceRightRim];
  pieceNodes.forEach((node, i) => {
    const p = look === 'classic' ? (i === 1 ? plan.pieces[0] : null) : plan.pieces[i], shown = p && open && (look !== 'glass' || p.empty);
    node.className = 'piece' + (shown ? ' on' : '') + (p?.empty ? ' empty' : ''); if (!p) return;
    node.style.cssText = `left:${p.x}px;top:${p.y}px;width:${p.w}px;height:${p.h}px;${putAway(p, about, s)}`;
    node.style.background = look === 'classic' ? `linear-gradient(90deg,${palette.nativeWing},#000 38%,#000 62%,${palette.nativeWingEnd})` : look === 'glass' ? '' : `linear-gradient(108deg,${paints[i].join(',')})`;
    node.style.borderColor = look === 'glass' ? '' : rims[i] + (i === 1 ? '42' : '6b');
  });
  const live = new Set();
  for (const t of plan.tiles) {
    live.add(t.id); let node = nodes.get(t.id);
    const slider = t.r.kind === 'slider', tag = slider ? 'LABEL' : 'BUTTON';
    if (node && node.tagName !== tag) { node.remove(); node = null; }
    if (!node) { node = el(tag.toLowerCase(), 't fresh'); node.innerHTML = '<svg class="face" aria-hidden="true"></svg>'; bar.append(node); nodes.set(t.id, node); listen(node, t.id); if (slider) { const s = el('input'); s.type = 'range'; s.oninput = () => { world[node.tile.r.key] = +s.value; paint(); host.onWorld?.(node.tile.r.key); }; node.append(s); } if (settle) { void node.offsetWidth; node.classList.remove('fresh'); } else requestAnimationFrame(() => node.classList.remove('fresh')); }
    const piece = look === 'classic' ? null : plan.pieces[t.zone], shift = piece?.extra ? clamp(scrolled[t.zone], 0, piece.extra) : 0, x = t.x - shift, out = piece?.extra && (x < piece.x - 1 || x + t.w > piece.x + piece.w + 1);
    node.tile = t;
    node.className = 't' + (node.classList.contains('fresh') ? ' fresh' : '') + (look === 'glass' ? ' glass' : '') + (open ? '' : ' away') + (out ? ' out' : '') + (t.spot ? ' spot' : '') + (host.editing && host.selected === t.id ? ' picked' : '') + (look === 'glass' && t.r.kind === 'toggle' && t.r.on ? ' lit' : '') + (carry?.target?.groupId === t.id ? ' into' : '') + (pop?.id === t.id ? ' showing' : '');
    node.style.cssText = `left:${x}px;top:${t.y}px;width:${t.w}px;height:${t.h}px;--r:${look === 'glass' ? (slider ? 24 : 32) : look === 'classic' ? 8 : t.half || t.h < 44 ? 10 : 15}px;${putAway({x, y: t.y, w: t.w, h: t.h}, about, s)}`;
    node.inert = !open || !!out;
    const face = node.firstChild, key = [look, t.w, t.h, palette.id].join(), body = look === 'glass' ? drawGlass(t.r, t.w) : look === 'classic' ? drawClassic(t.r, t.w, t.h) : drawPieces(t.r, t.w, t.h, look, t.half || t.mini && t.h < 44);
    if (node.key !== key) { node.key = key; face.setAttribute('viewBox', `0 0 ${t.w} ${t.h}`); }
    if (node.body !== body) { node.body = body; face.innerHTML = body; }
    const name = called(t.item, t.r);
    if (slider) { const s = node.lastChild; s.setAttribute('aria-label', t.r.name); s.disabled = host.editing; if (+s.value !== t.r.value) s.value = t.r.value; }
    else { node.setAttribute('aria-label', name + (t.r.spoken ? ': ' + t.r.spoken : '')); if (t.r.kind === 'toggle') node.setAttribute('aria-pressed', !!t.r.on); else node.removeAttribute('aria-pressed'); }
  }
  for (const [id, node] of nodes) {
    if (live.has(id)) continue;
    // The one in your hand stays, out of sight: without it the page never hears the mouse let go.
    if (carry?.own && id === carry.item.studioId) { node.className = 't away'; continue; }
    node.remove(); nodes.delete(id);
  }
  settle = 1; paintTray(); if (pop) place();
}

// ---- The open File Shelf
const trays = [0, 1].map(i => { const t = el(i ? 'button' : 'div', 'tray' + (i ? ' drop' : '')); bar.append(t); return t; });
trays[1].innerHTML = svgIcon('notchAirDrop', 40, true) + '<span>AirDrop</span>'; trays[1].onclick = () => host.say(world.files.length ? 'On your Mac, this sends what is on the shelf to a device nearby.' : 'Drop a file here to send it to a device nearby.');
function paintTray() {
  const open = host.isOpen && host.tray, n = world.files.length, w = n === 0 ? 209 : n === 1 ? 316 : 377, x = MID - (w + 12 + 92) / 2, t = trays[0];
  const from = source(), s = startSize(from, w + 104);
  // Both halves go as one, its middle to the middle of the widget.
  [[t, x, w], [trays[1], x + w + 12, 92]].forEach(([node, left, wide]) => { const mid = left + wide / 2; node.style.cssText = `left:${left}px;width:${wide}px;--dx:${from.x + (mid - MID) * s - mid}px;--dy:${from.y - 91}px;--s:${s}`; });
  trays.forEach(node => { node.classList.toggle('on', open); node.inert = !open; });
  const key = world.files.join(); if (t.key === key) return; t.key = key; t.replaceChildren();
  for (const name of world.files) { const b = el('button', 'kept'); b.innerHTML = `<i style="background-image:url(assets/home/${name}.webp)"></i><span>${name}.jpg</span>`; b.setAttribute('aria-label', `Put ${name}.jpg back on the desktop`); b.onclick = () => { world.files = world.files.filter(f => f !== name); paint(); host.onFiles?.(name); }; t.append(b); }
  const here = el('div', 'here'); here.innerHTML = svgIcon('notchFileShelf', 26) + '<span>Drop Here</span>'; t.append(here);
  for (const [name, label, text] of [['copies', 'Copy', 'Copies everything on the shelf.'], ['recent', 'Recent files', 'Your latest screenshots and downloads wait here.']]) { const b = el('button', 'tool'); b.innerHTML = svgIcon(name, 17); b.setAttribute('aria-label', label); b.onclick = () => host.say(text); t.append(b); }
}

// ---- Clicks, drags and arrows on the widgets
const toPoint = e => { const b = bar.getBoundingClientRect(), k = b.width / WIDE; return [(e.clientX - b.left) / k, (e.clientY - b.top) / k]; };
const tell = event => host.frame?.contentWindow?.__brimNotchEvent?.(event);
// On a Mac, clicking the notch leaves the keyboard with Brim's window, so Delete and the arrows work on the widget you clicked.
const typing = () => host.frame?.contentWindow?.focus();
function listen(node, id) {
  let from = null, moved = false;
  node.addEventListener('pointerdown', e => { if (!host.editing || e.button) return; from = toPoint(e); moved = false; node.setPointerCapture?.(e.pointerId); });
  node.addEventListener('pointermove', e => { if (!from) return; const p = toPoint(e); if (!moved && Math.hypot(p[0] - from[0], p[1] - from[1]) > 5) { moved = true; lift({item: copy(node.tile.item), name: called(node.tile.item, node.tile.r), own: true}); } if (moved) host.pointerAt(...p); });
  const end = () => { if (!from) return; from = null; if (!moved) return; typing(); const c = carry, target = c?.target, away = pointer[1] > plan.bottom + 60; drop(); if (target) tell({type: 'move', studioId: id, target: {...target, alone: []}}); else if (away) tell({type: 'remove', studioId: id}); };
  node.addEventListener('pointerup', end);
  for (const lost of ['pointercancel', 'lostpointercapture']) node.addEventListener(lost, () => { if (!from) return; from = null; if (moved) drop(); });
  node.addEventListener('click', e => {
    if (moved) { moved = false; e.preventDefault(); return; }
    if (host.editing) { e.preventDefault(); if (e.detail) typing(); host.selected = id; paint(); tell({type: 'pick', studioId: id, x: windowX(id)}); return; }
    act(node, e);
  });
  node.addEventListener('dblclick', () => { if (host.editing) tell({type: 'edit', studioId: id, x: windowX(id)}); });
}
const windowX = id => { const t = plan?.tiles.find(t => t.id === String(id)); return t ? t.x + t.w / 2 - (host.windowAt?.[0] || 0) : undefined; };
bar.addEventListener('wheel', e => { const [x] = toPoint(e), p = plan?.pieces.find(p => p && x >= p.x && x <= p.x + p.w); if (!p?.extra || !host.isOpen) return; e.preventDefault(); scrolled[p.zone] = clamp(scrolled[p.zone] + (Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.deltaY), 0, p.extra); paint(); }, {passive: false});

// ---- Carrying a widget from the editor, or along the notch
const ghost = el('div', 'ghost'); bar.append(ghost);
function lift(c) {
  shut(); carry = {...c, target: null}; host.carrying = true; const item = {...c.item, studioId: c.item.studioId || 'carried'}; carry.item = item;
  const r = readout(item), s = sizeOf(r, host.look), w = Math.min(s.w, 216), h = host.look === 'glass' ? 64 : host.look === 'classic' ? 29 : s.mini ? 27 : 58;
  ghost.className = 'ghost on ' + host.look; Object.assign(ghost.style, {width: w + 'px', height: h + 'px'});
  ghost.innerHTML = `<svg viewBox="0 0 ${w} ${h}">${host.look === 'glass' ? drawGlass(r, w) : host.look === 'classic' ? drawClassic(r, w, h) : drawPieces(r, w, h, host.look, s.mini)}</svg>`; ghost.size = [w, h];
  if (!host.isOpen) host.open(true); paint();
}
host.pointerAt = (x, y) => {
  pointer = [x, y]; if (!carry) return;
  ghost.style.transform = `translate(${x - ghost.size[0] / 2}px,${y - ghost.size[1] / 2}px)`;
  const was = JSON.stringify(carry.target); carry.target = null;
  const near = y < 128 && x > 0 && x < WIDE;
  if (near) {
    const zones = rows(current(), !!(draft && draftRow)).map(z => z.filter(i => i.studioId !== carry.item.studioId)), bare = arrange(zones, host.look, true);
    let zone = 1; if (host.look === 'classic') zone = y < 36 ? (x < MID ? 0 : 2) : 1; else if (!draftRow) zone = bare.pieces.reduce((best, p, i) => { const d = Math.max(p.x - x, x - p.x - p.w, 0); return d < best[0] ? [d, i] : best; }, [1e9, 1])[1];
    const inside = bare.tiles.filter(t => t.zone === zone), over = inside.find(t => t.item.type === 'group' && Math.abs(x - t.x - t.w / 2) < t.w * .28);
    carry.target = over && carry.item.type !== 'group' ? {groupId: over.id} : {zone: ZONES[zone], beforeId: inside.find(t => t.x + t.w / 2 > x)?.id ?? null};
  }
  ghost.classList.toggle('home', !!carry.target); if (JSON.stringify(carry.target) !== was) paint();
};
function drop() { carry = null; host.carrying = false; ghost.className = 'ghost'; paint(); }

// ---- What a click does
const toggles = {darkMode: 'dark', nightShift: 'night', notchPin: 'pin', micMute: 'micOff'};
const skip = by => { world.song = (world.song + by + SONGS.length) % SONGS.length; world.at = 0; world.playing = true; refresh(); };
const refresh = () => { paint(); if (pop?.update) pop.update(); };
function act(node, e) {
  const {item, r} = node.tile, type = item.type, name = called(item, r);
  if (type === 'leave') { group = null; paint(); return; }
  if (r.kind === 'slider') return;
  if (toggles[type]) { const key = toggles[type]; world[key] = !world[key]; refresh(); host.onWorld?.(key); return; }
  if (type === 'music' || type === 'notchMiniMedia') { const at = toPoint(e)[0] - node.offsetLeft; if (host.look === 'glass' && node.tile.w >= 216 && e.detail) { const hit = transport(node.tile.w).findIndex(([, x]) => Math.abs(x - at) < 16); if (hit === 1) { world.playing = !world.playing; refresh(); return; } if (hit >= 0) { skip(hit - 1); return; } } return show(node.tile, 'music'); }
  if (type === 'pomodoro') { world.timer = world.timer ? null : {end: now() + (item.workTime || 1500) * 1e3, total: item.workTime || 1500}; refresh(); host.say(world.timer ? 'Focus started. The countdown keeps going when the notch closes.' : 'Focus stopped. Click again to start.'); return; }
  if (type === 'notchFileShelf') { host.open(true, true); if (!world.files.length) host.say('Drop a photo here.'); return; }
  if (type === 'group') { if (item.items?.length) { shut(); group = item.studioId; paint(); } else host.say('An empty group. Open Brim and drag widgets into it.'); return; }
  if (type === 'play') { world.playing = !world.playing; refresh(); return; } if (type === 'next' || type === 'previous') { skip(type === 'next' ? 1 : -1); return; }
  if (type === 'volumeUp' || type === 'volumeDown' || type === 'mute') { world.volume = type === 'mute' ? (world.volume ? 0 : 55) : clamp(world.volume + (type === 'volumeUp' ? 6 : -6), 0, 100); refresh(); host.say('Sound: ' + world.volume + '%'); return; }
  if (type === 'brightnessUp' || type === 'brightnessDown') { world.brightness = clamp(world.brightness + (type === 'brightnessUp' ? 8 : -8), 0, 100); refresh(); host.onWorld?.('brightness'); return; }
  const window_ = {weather, battery, notchMirror: mirror, notchClipboard: clipboard, audioOutput: outputs, notchAppVolume: mixer, notchKeepAwake: awake, notchMeetingMode: meeting, notchColorPicker: colors, notchConvert: convert, notchScratchpad: notes, notchRunawayAlert: guard}[type];
  if (window_) return show(node.tile, type);
  if (type === 'notchProfile') { host.openEditor?.(); return; }
  host.say({cpu: 'Shows how busy your Mac is. A click opens Activity Monitor.', ramUsage: 'Shows how busy your Mac is. A click opens Activity Monitor.', gpuUsage: 'Shows how busy your Mac is. A click opens Activity Monitor.', cpuTemperature: 'How warm your Mac is, live.', systemMonitor: 'Shows how busy your Mac is. A click opens Activity Monitor.', network: 'Your download and upload speed, live.', dnd: 'Opens Focus settings on your Mac.', sleep: 'Puts your Mac to sleep. Not this one.', timeButton: 'The time, in the format you like.', windowSnap: 'Moves the window you’re using to that part of the screen.', dock: 'Opens your apps, with their unread badges.', upnext: 'Your next Calendar event. A click opens it.', notchAirDrop: 'Drop a file here to send it to a device nearby.', inputsource: 'Switches your keyboard language.', quickShortcut: 'Runs one of your Apple Shortcuts.', appButton: 'Opens the app you choose.', appBlock: 'Opens the app you choose.', staticButton: /study|work/i.test(r.name) ? `${r.name}: opens all your apps and pages at once.` : `${name}: works on your Mac with one click.`}[type] || `${name}: works on your Mac with one click.`);
}

// ---- Pop-ups
const card = el('div', 'pop'); card.setAttribute('role', 'dialog'); bar.append(card);
const h = (tag, props = {}, ...kids) => { const e = document.createElement(tag); for (const [k, v] of Object.entries(props)) if (v != null && v !== false) { if (k === 'class') e.className = v; else if (k === 'html') e.innerHTML = v; else if (k.startsWith('on')) e[k] = v; else e.setAttribute(k, v === true ? '' : v); } e.append(...kids.flat().filter(k => k != null && k !== false)); return e; };
const head = (title, ...rest) => h('header', {}, h('b', {}, title), h('span', {class: 'grow'}), ...rest);
const button = (label, onclick, cls = '') => h('button', {class: 'b ' + cls, onclick}, label);
const pic = (name, size) => h('span', {class: 'i', html: svgIcon(name, size)});
const range = (value, label, oninput, max = 100) => { const r = h('input', {type: 'range', max, step: 'any', 'aria-label': label}); r.value = value; const mark = () => r.style.setProperty('--v', r.value / max); mark(); r.oninput = () => { mark(); oninput(+r.value); }; r.set = v => { if (document.activeElement !== r || !r.matches(':active')) { r.value = v; mark(); } }; return r; };
const again = () => { if (pop) { const at = card.querySelector('[data-stay]')?.scrollTop, focus = [...card.querySelectorAll('button,input,textarea')].indexOf(document.activeElement); fill(); if (at) { const s = card.querySelector('[data-stay]'); if (s) s.scrollTop = at; } if (focus >= 0) card.querySelectorAll('button,input,textarea')[focus]?.focus({preventScroll: true}); } };
function fill() { const p = VIEWS[pop.type](pop.tile.item); card.replaceChildren(...p.body.flat(3).filter(Boolean)); card.style.width = p.w + 'px'; pop.update = p.update; card.setAttribute('aria-label', called(pop.tile.item, pop.tile.r)); place(); }
function place() { const t = plan.tiles.find(t => t.id === pop.id); if (!t || !host.isOpen) return shut(); const w = card.offsetWidth, mid = t.x + t.w / 2, x = clamp(mid - w / 2, 10, WIDE - w - 10); card.style.left = x + 'px'; card.style.top = plan.bottom + 9 + 'px'; card.style.setProperty('--tip', clamp(mid - x, 22, w - 22) + 'px'); card.style.setProperty('--up', t.y - plan.bottom - 9 + 'px'); card.style.setProperty('--s', clamp(t.w / w, .2, .8)); }
function show(tile, type) { const same = pop?.id === tile.id; shut(); if (same) return; pop = {id: tile.id, tile, type}; fill(); clearTimeout(empties); card.className = 'pop from'; void card.offsetWidth; card.inert = false; card.className = 'pop on' + (host.look === 'glass' ? ' glassy' : ''); card.style.setProperty('--accent', host.look === 'glass' ? '#fff' : palette.rim); paint(); host.onPop?.(true); }
// It goes back into its widget with its writing still on it.
let empties = 0;
function shut() { if (!pop) return false; const type = pop.type; pop = null; card.classList.remove('on'); card.inert = true; clearTimeout(empties); empties = setTimeout(() => card.replaceChildren(), 300); if (type === 'notchMirror') stopCamera(); paint(); return true; }
host.shut = shut;

const music = () => {
  const [title, artist, length, n] = SONGS[world.song], at = h('small', {}, minutes(world.at)), seek = range(world.at, 'Position in the song', v => { world.at = v; at.textContent = minutes(v); paint(); }, length);
  const play = h('button', {class: 'p', 'aria-label': world.playing ? 'Pause' : 'Play', html: svgIcon(world.playing ? 'playing' : 'paused', 22), onclick: () => { world.playing = !world.playing; paint(); again(); }}), song = world.song;
  return {w: 304, body: [h('div', {class: 'song'}, h('span', {html: `<svg width="60" height="60" viewBox="0 0 60 60">${art(n, 0, 0, 60, 10)}</svg>`}), h('div', {}, h('b', {}, title), h('p', {}, artist))), h('div', {class: 'line'}, at, seek, h('small', {}, minutes(length))), h('div', {class: 'line keys'}, h('button', {class: 'p', 'aria-label': 'Previous', html: svgIcon('back', 22), onclick: () => { skip(-1); again(); }}), play, h('button', {class: 'p', 'aria-label': 'Next', html: svgIcon('ahead', 22), onclick: () => { skip(1); again(); }}))],
    update() { if (song !== world.song) return again(); at.textContent = minutes(world.at); seek.set(world.at); }};
};
const SKY = {sun: '<circle cx="12" cy="12" r="4.8"/><path fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" d="M12 2.500v2M12 19.500v2M2.5 12h2M19.5 12h2M5.3 5.300l1.4 1.400M17.3 17.300l1.4 1.400M5.3 18.700l1.4-1.400M17.3 6.700l1.4-1.4"/>', moon: '<path d="M20 14.500A8.6 8.6 0 0 1 9.5 4a8.6 8.6 0 1 0 10.5 10.500z"/>', cloud: '<path d="M7 19a4.7 4.7 0 0 1-.6-9.4 6.3 6.3 0 0 1 12.1 1.700A3.9 3.9 0 0 1 18 19z"/>', rain: '<path d="M7 15.500A4.5 4.5 0 0 1 6.4 6.600a6.2 6.2 0 0 1 12 1.6 3.7 3.7 0 0 1-.5 7.300z"/><path fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" d="M8 18.500l-1 2.500M12.5 18.500l-1 2.500M17 18.500l-1 2.5"/>'};
const weather = item => { const metric = item.units === 'metric', t = f => (metric ? Math.round((f - 32) / 1.8) : f) + '°', first = new Date().getHours(), sky = s => h('span', {class: 'i', html: `<svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor">${SKY[s]}</svg>`}), day = [['sun', 64], ['sun', 66], ['cloud', 63], ['rain', 59, '60%'], ['cloud', 56], ['moon', 54]]; return {w: 288, body: [head(item.city?.split(',')[0] || 'San Francisco'), h('div', {class: 'now'}, h('span', {html: `<svg width="40" height="40" viewBox="0 0 24 24" fill="currentColor">${SKY.sun}</svg>`}), h('strong', {}, t(64)), h('div', {}, h('b', {}, 'Sunny'), h('p', {}, `High ${t(67)}  Low ${t(53)}`))), h('div', {class: 'hours'}, day.map(([s, f, rain], i) => h('div', {}, h('small', {}, (x => (x % 12 || 12) + (x < 12 ? ' AM' : ' PM'))((first + i * 3) % 24)), sky(s), h('b', {}, t(f)), h('small', {}, rain || ' '))))]}; };
const battery = () => { const all = pop?.more, line = (k, v, c) => h('div', {class: 'fact'}, h('span', {}, k), h('b', {style: c && `color:${c}`}, v)); return {w: 268, body: [head('Battery & Power'), line('Charge', '82% · 4:36 left'), line('Power', '9.4 W · Discharging'), all && [line('Health', '91%'), line('Cycles', '212'), line('Temperature', '88 °F')], more(all)]}; };
const more = open => h('button', {class: 'more', 'aria-expanded': !!open, onclick: () => { pop.more = !pop.more; again(); }}, h('span', {class: 'turn', html: svgIcon('chevron', 12)}), open ? 'Show Less' : 'Show More');
const put = async text => { try { await navigator.clipboard.writeText(text); return true; } catch { return false; } };
const clipboard = () => { const list = h('div', {class: 'clips', 'data-stay': true}), fillList = q => list.replaceChildren(...(world.clips.length ? world.clips.filter(c => c.text.toLowerCase().includes(q)).map((c, i) => h('div', {class: 'row'}, h('button', {class: 'grow left', 'aria-label': 'Copy ' + c.text, onclick: async e => { const row = e.currentTarget, ok = await put(c.text); row.lastChild.textContent = ok ? 'Copied' : c.text; setTimeout(() => { row.lastChild.textContent = c.text; }, 900); }}, h('small', {}, String(i + 1)), /^#[0-9a-f]{6}$/i.test(c.text) ? h('i', {class: 'dot', style: `background:${c.text}`}) : null, h('span', {class: 'cut'}, c.text)), h('button', {class: 'pin' + (c.pinned ? ' yes' : ''), 'aria-label': c.pinned ? 'Unpin' : 'Pin', 'aria-pressed': c.pinned, html: svgIcon('notchPin', 13), onclick: () => { c.pinned = !c.pinned; world.clips.sort((a, b) => b.pinned - a.pinned); again(); }}))) : [h('p', {class: 'none'}, h('b', {}, 'Nothing copied yet'), 'Anything you copy appears here.')])); fillList(''); return {w: 384, body: [head('Clipboard', h('small', {}, 'Copy something on this page')), h('div', {class: 'field'}, pic('find', 14), h('input', {placeholder: 'Search', 'aria-label': 'Search copied items', oninput: e => fillList(e.target.value.toLowerCase())})), list, h('footer', {}, button('Clear', () => { world.clips = world.clips.filter(c => c.pinned); paint(); again(); }))]}; };
const outputs = () => ({w: 288, body: [head('Sound Output'), OUTPUTS.map(([name, sign, extra], i) => h('button', {class: 'choice' + (world.output === i ? ' yes' : ''), 'aria-pressed': world.output === i, onclick: () => { world.output = i; paint(); again(); }}, h('span', {class: 'tick', html: world.output === i ? svgIcon('check', 13) : ''}), pic(sign, 16), h('span', {class: 'grow'}, name), extra && h('small', {}, extra)))]});
const mixer = () => { const value = h('small', {}, world.volume + '%'), main = range(world.volume, 'Master volume', v => { world.volume = Math.round(v); value.textContent = world.volume + '%'; paint(); }); return {w: 352, body: [head('App Mixer'), h('div', {class: 'box'}, h('div', {class: 'line'}, pic('loud', 13), h('span', {class: 'grow'}, OUTPUTS[world.output][0]), value), h('div', {class: 'line'}, h('b', {}, 'Master'), main)), MIXED.map((name, i) => { const r = range(world.mixer[i], name + ' volume', v => { world.mixer[i] = v; b.textContent = v < 1 ? 'Unmute' : 'Mute'; }), b = button(world.mixer[i] < 1 ? 'Unmute' : 'Mute', () => { world.mixer[i] = world.mixer[i] < 1 ? 50 : 0; again(); }); return h('div', {class: 'line app'}, h('span', {html: `<svg width="18" height="18" viewBox="0 0 32 32">${appPicture(['com.apple.Music', 'com.apple.Safari', 'com.apple.mail'][i])}</svg>`}), h('span', {class: 'name'}, name), r, b); })], update() { main.set(world.volume); value.textContent = world.volume + '%'; }}; };
const awake = () => { const a = world.keepAwake, state = h('small', {}, a ? a.end ? Math.ceil(left(a.end) / 60) + 'm left' : 'Until you stop it' : ''); return {w: 288, body: [head('Keep Awake', state), [['Indefinitely', 0], ['15 minutes', 15], ['30 minutes', 30], ['1 hour', 60], ['2 hours', 120]].map(([name, m]) => { const yes = a && a.m === m; return h('button', {class: 'choice' + (yes ? ' yes' : ''), 'aria-pressed': !!yes, onclick: () => { world.keepAwake = {m, end: m && now() + m * 6e4, total: m * 60}; paint(); again(); }}, h('span', {class: 'tick', html: yes ? svgIcon('check', 13) : ''}), name); }), a && button('Stop', () => { world.keepAwake = null; paint(); again(); }, 'stop')]}; };
const meeting = () => ({w: 352, body: [head('Meeting Mode'), h('div', {class: 'box line'}, h('i', {class: 'dot' + (world.micOff ? ' red' : '')}), h('span', {class: 'grow'}, world.micOff ? 'Mic muted' : 'No active call'), button(world.micOff ? 'Unmute' : 'Mute', () => { world.micOff = !world.micOff; paint(); again(); })), h('div', {class: 'box line'}, h('span', {class: 'grow'}, h('b', {}, 'Safe Mode'), h('p', {}, 'Hides Desktop icons')), button(world.safe ? 'Turn Off' : 'Turn On', () => { world.safe = !world.safe; host.onWorld?.('safe'); again(); })), h('h4', {}, 'Up next'), h('div', {class: 'box line'}, h('i', {class: 'dot go'}), h('span', {class: 'grow'}, h('b', {}, 'Team call'), h('p', {}, 'in 45m')), button('Join', () => host.say('Opens the call from your Calendar, in one click.')))]});
const FORMATS = [hex => hex, hex => 'rgb(' + rgb(hex).join(', ') + ')', hex => { const [r, g, b] = rgb(hex).map(v => v / 255), hi = Math.max(r, g, b), lo = Math.min(r, g, b), l = (hi + lo) / 2, d = hi - lo, s = d ? d / (1 - Math.abs(2 * l - 1)) : 0, q = !d ? 0 : hi === r ? ((g - b) / d + 6) % 6 : hi === g ? (b - r) / d + 2 : (r - g) / d + 4; return `hsl(${Math.round(q * 60)}, ${Math.round(s * 100)}%, ${Math.round(l * 100)}%)`; }], rgb = hex => [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16));
const addColor = hex => { hex = hex.toUpperCase(); world.colors = [hex, ...world.colors.filter(c => c !== hex)].slice(0, 6); paint(); again(); };
const colors = () => { const now_ = world.colors[0], show_ = FORMATS[world.format], pick = window.EyeDropper ? button('Pick Color', async () => { try { addColor((await new window.EyeDropper().open()).sRGBHex); } catch { /* let go of */ } }, 'main') : h('label', {class: 'b main'}, 'Pick Color', h('input', {type: 'color', class: 'over', value: now_?.toLowerCase(), 'aria-label': 'Pick a color', onchange: e => addColor(e.target.value)})); return {w: 288, body: [head('Color Picker'), pick, now_ && h('div', {class: 'box line'}, h('i', {class: 'chip', style: `background:${now_}`}), h('b', {class: 'grow'}, show_(now_)), button('Copy', async e => { const b = e.currentTarget; b.textContent = await put(show_(now_)) ? 'Copied' : 'Copy'; })), h('div', {class: 'tabs'}, ['HEX', 'RGB', 'HSL'].map((f, i) => h('button', {class: world.format === i ? 'yes' : '', 'aria-pressed': world.format === i, onclick: () => { world.format = i; again(); }}, f))), h('div', {class: 'two2'}, world.colors.map(c => h('button', {class: 'row', onclick: () => addColor(c)}, h('i', {class: 'dot', style: `background:${c}`}), c)))]}; };
const UNITS = {km: ['m', 1e3], m: ['m', 1], cm: ['m', .01], mm: ['m', .001], mi: ['m', 1609.344], miles: ['m', 1609.344], ft: ['m', .3048], feet: ['m', .3048], in: ['m', .0254], inches: ['m', .0254], yd: ['m', .9144], kg: ['g', 1e3], g: ['g', 1], lb: ['g', 453.592], lbs: ['g', 453.592], oz: ['g', 28.3495], l: ['l', 1], ml: ['l', .001], gal: ['l', 3.78541], cups: ['l', .236588], cup: ['l', .236588], px: ['px', 1], rem: ['px', 16], h: ['s', 3600], hours: ['s', 3600], min: ['s', 60], s: ['s', 1], days: ['s', 86400]};
const solve = q => { const tidy = n => String(+n.toFixed(Math.abs(n) < 1 ? 4 : 2)); let m = q.trim().toLowerCase().match(/^(-?[\d.]+)\s*°?\s*([a-z]+)\s*(?:to|in|→|->)\s*°?([a-z]+)$/); if (m) { const [, n, a, b] = m; if (/^[fc]$/.test(a) && /^[fc]$/.test(b)) return tidy(a === b ? +n : a === 'f' ? (n - 32) / 1.8 : n * 1.8 + 32) + ' °' + b.toUpperCase(); if (UNITS[a] && UNITS[b] && UNITS[a][0] === UNITS[b][0]) return tidy(n * UNITS[a][1] / UNITS[b][1]) + ' ' + b; return null; } m = q.match(/^\s*(-?[\d.]+)\s*%\s*of\s*(-?[\d.]+)\s*$/i); if (m) return tidy(m[1] * m[2] / 100); if (!/^[\d\s.+\-*/()×÷]+$/.test(q) || !/[-+*/×÷]/.test(q.trim().slice(1))) return null;
  const t = q.replace(/×/g, '*').replace(/÷/g, '/').match(/[\d.]+|[-+*/()]/g); let i = 0; const atom = () => { if (t[i] === '-') { i++; return -atom(); } if (t[i] === '(') { i++; const v = sum(); i++; return v; } return parseFloat(t[i++]); }, term = () => { let v = atom(); while (t[i] === '*' || t[i] === '/') v = t[i++] === '*' ? v * atom() : v / atom(); return v; }, sum = () => { let v = term(); while (t[i] === '+' || t[i] === '-') v = t[i++] === '+' ? v + term() : v - term(); return v; }; const v = sum(); return Number.isFinite(v) && i >= t.length ? tidy(v) : null; };
const convert = () => { const out = h('div'), field = h('input', {placeholder: 'Try: 5 km to miles, or 18% of 64', 'aria-label': 'Convert'}), tries = ['72F to C', '24px to rem', '5 km to miles', '18% of 64'], go = () => { const q = field.value, a = solve(q); pop.q = q; out.replaceChildren(!q ? h('div', {class: 'two2'}, tries.map(t => h('button', {class: 'row mid', onclick: () => { field.value = t; go(); }}, t))) : h('div', {class: 'box line answer'}, h('span', {class: 'grow'}, h('strong', {}, a || '…'), h('p', {}, a ? q : 'Keep typing, such as 3 ft to cm')), a && button('Copy', e => { put(a); e.currentTarget.textContent = 'Copied'; }, 'main'))); }; field.value = pop.q || ''; field.oninput = go; go(); return {w: 352, body: [head('Quick Convert'), h('div', {class: 'field'}, pic('find', 14), field), out]}; };
const notes = () => { const area = h('textarea', {placeholder: 'Type a note. It saves as you go.', 'aria-label': 'Note'}); area.value = world.pads[world.pad]; area.oninput = () => { world.pads[world.pad] = area.value; write('brim-try-notes', world.pads); paint(); }; return {w: 352, body: [head('Scratchpad', h('div', {class: 'tabs small'}, [0, 1, 2].map(i => h('button', {class: world.pad === i ? 'yes' : '', 'aria-label': 'Note ' + (i + 1), 'aria-pressed': world.pad === i, onclick: () => { world.pad = i; paint(); again(); }}, String(i + 1))))), area, h('footer', {}, h('small', {}, 'Stays in this browser'))]}; };
const guard = () => ({w: 384, body: [head('CPU Guard', h('small', {}, 'Alerts after 12 seconds')), h('div', {class: 'line'}, h('span', {class: 'tag'}, h('i', {class: 'dot go'}), 'Temperature: Normal'), h('span', {class: 'tag'}, h('i', {class: 'dot go'}), 'Memory: Normal')), h('p', {class: 'none'}, h('b', {}, 'Nothing to show'), 'Apps that keep the processor busy appear here.')]});
let camera = null; const stopCamera = () => { camera?.getTracks().forEach(t => t.stop()); camera = null; };
const mirror = () => { const box = h('div', {class: 'mirror'}), ask = h('div', {}, h('b', {}, 'See yourself here'), h('p', {}, 'The picture stays on your computer.'), button('Turn on camera', async () => { try { const s = await navigator.mediaDevices.getUserMedia({video: {width: 640}}); if (pop?.type !== 'notchMirror') { s.getTracks().forEach(t => t.stop()); return; } camera = s; const v = h('video', {muted: true, playsinline: true, autoplay: true}); v.muted = true; v.srcObject = s; box.replaceChildren(v); } catch { ask.replaceChildren(h('b', {}, 'No camera'), h('p', {}, 'Your browser didn’t allow it. That’s fine.')); } }, 'main')); box.append(ask); return {w: 264, body: [box]}; };
const VIEWS = {music, weather, battery, notchClipboard: clipboard, audioOutput: outputs, notchAppVolume: mixer, notchKeepAwake: awake, notchMeetingMode: meeting, notchColorPicker: colors, notchConvert: convert, notchScratchpad: notes, notchRunawayAlert: guard, notchMirror: mirror};
// What you copy on this page lands on the notch, as it does on a Mac. It goes nowhere else.
document.addEventListener('copy', () => { const text = String(getSelection()).trim().slice(0, 200); if (!text || card.contains(document.activeElement)) return; world.clips = [...world.clips.filter(c => c.pinned), {text, pinned: false}, ...world.clips.filter(c => !c.pinned && c.text !== text)].slice(0, 30); refresh(); });

// ---- Time passes only while someone can see it
let tick = 0; const beat = () => { tick = 0; if (document.hidden || !host.isOpen) return; if (world.playing && (world.at += 1) >= SONGS[world.song][2]) { world.song = (world.song + 1) % SONGS.length; world.at = 0; } if (world.timer && !left(world.timer.end)) world.timer = null; if (world.keepAwake?.end && !left(world.keepAwake.end)) world.keepAwake = null; if (!carry) paint(); pop?.update?.(); run(); };
const run = () => { if (!tick && host.isOpen && !document.hidden) tick = setTimeout(beat, 1000); };
document.addEventListener('visibilitychange', run);

// ---- For the page
host.world = world; host.LOOKS = LOOKS; host.setups = setups; host.say = () => {}; host.plan = () => plan;
host.set = (open, tray = false) => { if (!open || tray) { shut(); group = null; } bar.classList.toggle('back', open && host.tray && !tray); host.isOpen = open; host.tray = open && tray; paint(); run(); };
host.open = (open, tray) => host.set(open, tray);
host.paint = refresh; host.busy = () => !!pop || !!carry || world.pin || host.editing;
host.setLook = look => { shut(); host.look = look; keep(); paint(); if (host.editing) host.resync(); };
host.useSetup = id => { shut(); group = null; const setup = setups.find(s => s.id === id); layout = withIds(copy(setup.items)); workspace = {version: 1, profiles: {default: {id: 'default', name: 'Default', enabled: true, items: copy(setup.items)}}, settings: {...workspace?.settings, palette: palette.id}}; keep(); paint(); host.reload?.(); };
host.changed = () => changed;
// What Brim's Settings, Backup, Import reads. The look goes along for a version that can use it.
host.file = () => { const w = copy(workspace || {version: 1, profiles: {default: {id: 'default', name: 'Default', enabled: true, items: starting()}}, settings: {palette: palette.id}}); w.settings = {...w.settings, notchLook: host.look}; return w; };
// The same layout as a link that Brim opens. It carries widgets, colors and the look, and no pictures.
host.link = () => { const w = host.file(), {palette: colors, notchLook} = w.settings; const text = JSON.stringify({version: 1, profiles: w.profiles, settings: {palette: colors, notchLook}}); return 'brim://notch?v=1&layout=' + btoa(String.fromCharCode(...new TextEncoder().encode(text))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, ''); };
// Brim takes no apps, websites, Shortcuts or keys from a link, so these need choosing again there.
host.again = () => { const starter = {Study: 'com.apple.Notes', Work: 'com.apple.iCal'}, own = i => { const a = i.actions || [], s = a[0]?.session; if (['appButton', 'appBlock', 'quickShortcut'].includes(i.type)) return true; if (s) return !(starter[i.title] && s.apps.join() === starter[i.title] && !s.websites.length && !s.shortcut && !s.newDesktop); if (['spotlight', 'captureArea', 'missionControl', 'appWindows'].includes(i.image?.studioSymbol)) return false; return a.length > 0 || !!i.url || (i.items || []).some(own); }; return Object.values(host.file().profiles).some(p => p.items.some(own)); };
host.download = data => { const a = h('a', {href: URL.createObjectURL(new Blob([JSON.stringify(data || host.file(), null, 2)], {type: 'application/json'})), download: 'Brim layout.json'}); a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 1000); };
host.reset = () => { try { localStorage.removeItem('brim-try'); localStorage.removeItem('brim-try-glass'); } catch { /* private browsing */ } workspace = null; changed = false; layout = withIds(starting()); palette = palettes[0]; host.look = 'glass'; paint(); };

// ---- For the editor: what the Mac answers
host.pointer = (x, y) => host.pointerAt(x + host.windowAt[0], y + host.windowAt[1]);
host.message = message => {
  switch (message.action) {
    case 'preview': draft = withIds(message.items || []); draftRow = !!message.isGroup; host.selected = message.selectedId ? String(message.selectedId) : null; group = null; host.set(true); return {shown: true, overflow: plan.overflow || [], excess: Math.round(plan.over), sides: true, x: message.selectedId ? windowX(message.selectedId) : undefined, ...(host.look === 'glass' || host.look === 'classic' ? {} : {tiles: Object.fromEntries(plan.tiles.map(t => [t.id, t.short])), pairs: plan.pairs})};
    case 'selectHighlight': host.selected = message.studioId ? String(message.studioId) : null; paint(); return {x: windowX(host.selected)};
    case 'begin': lift({item: message.item, name: message.name, token: message.id}); host.pointerAt(...pointer); return true;
    case 'finish': { const target = carry?.target; drop(); return target ? {...target, dropped: true, alone: []} : null; }
    case 'cancel': drop(); return true;
    case 'palette': palette = palettes.find(p => p.id === message.id) || palette; paint(); return true;
    default: return true;
  }
};
let glassAmount = read('brim-try-glass', null); const smoke = () => bar.style.setProperty('--smoke', `rgb(23 23 23 / ${.75 * (glassAmount || 0)})`); smoke();
const state = () => ({success: true, glassAmount, systemGlassAmount: 0, simulator: true, enabled: true, simulatorMode: 'notch', notchLook: host.look, simulatorNotchStyle: 'auto', simulatorTrigger: 'hover', simulatorHotkey: 'optionShiftT', keyboardAccess: true, accessibilityTrusted: true, eventPostingAllowed: true, activeProfile: 'default', nativeRevision: 0, keepControlStrip: false, firstLook: {usedBefore: true, look: 'glass'}, nativeBarApps: []});
const CITIES = ['Amsterdam, Netherlands', 'Auckland, New Zealand', 'Berlin, Germany', 'Chicago, Illinois, United States', 'London, England, United Kingdom', 'Los Angeles, California, United States', 'New York, New York, United States', 'Paris, France', 'San Francisco, California, United States', 'Seoul, South Korea', 'Sydney, Australia', 'Tokyo, Japan', 'Toronto, Canada'];
host.api = async (path, body) => {
  const [route, query] = path.split('?'), params = new URLSearchParams(query);
  switch (route) {
    case 'studio': if (body) { workspace = body.workspace; const items = workspace.profiles.default.items; layout = withIds(copy(items)); palette = palettes.find(p => p.id === workspace.settings?.palette) || palette; keep(); paint(); host.onApply?.(); return state(); } return {...state(), ...(params.has('statusOnly') ? {} : workspace ? {workspace: copy(workspace)} : {startingItems: starting()})};
    case 'simulator': if (body?.notchLook) { host.look = body.notchLook; keep(); paint(); } if (body && 'glassAmount' in body) { glassAmount = body.glassAmount; write('brim-try-glass', glassAmount); smoke(); } return state();
    case 'choose': { const id = await chooseApp(); return id ? {success: true, bundleId: id, name: appName(id)} : {success: true, cancelled: true}; }
    case 'profile-icon': { const id = params.get('bundleId'); return {success: true, name: appName(id), iconData: 'data:image/svg+xml,' + encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32" font-family="system-ui">${appPicture(id)}</svg>`)}; }
    case 'installed-apps': return {success: true, apps: Object.keys(APPS).map(id => ({bundleId: id, name: appName(id)}))};
    case 'dock-preview': return {success: true, revision: 1, unchanged: params.has('sinceRevision'), apps: [], preferredWidth: 260};
    case 'weather-cities': { const q = (params.get('q') || '').toLowerCase(); return {success: true, places: CITIES.filter(c => c.toLowerCase().startsWith(q)).map(c => ({title: c, city: c}))}; }
    case 'export-workspace': { const w = copy(body); w.settings = {...w.settings, notchLook: host.look}; host.download(w); return {success: true}; }
    case 'choose-shortcut': case 'session-shortcuts': case 'session-test': return {success: false, error: 'Your Shortcuts are on your Mac. Choose one there.'};
    case 'weather-location': case 'keyboard-permission': return {success: false, error: 'Brim asks for this on your Mac.'};
    default: return state();
  }
};
const chooseApp = () => new Promise(done => { const end = id => { sheet.remove(); done(id); }, sheet = h('div', {class: 'sheet', role: 'dialog', 'aria-label': 'Choose an app'}, h('div', {class: 'pop on'}, head('Choose an app'), Object.keys(APPS).map(id => h('button', {class: 'choice', onclick: () => end(id)}, h('span', {html: `<svg width="20" height="20" viewBox="0 0 32 32">${appPicture(id)}</svg>`}), appName(id))), h('footer', {}, button('Cancel', () => end(null))))); sheet.onkeydown = e => { if (e.key === 'Escape') { e.stopPropagation(); end(null); } }; bar.append(sheet); sheet.querySelector('button').focus(); });
host.edit = (on, frame, at) => { host.editing = on; host.frame = frame; host.windowAt = at; host.selected = null; if (!on) { draft = null; drop(); palette = palettes.find(p => p.id === (workspace?.settings?.palette || 'tide')); } shut(); paint(); };
host.resync = () => host.frame?.contentWindow?.__brimNotchResync?.();
window.brimHost = host; paint();
})();
