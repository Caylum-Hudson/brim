import WidgetSymbol from '../WidgetSymbol';

// The glass look is one row of separate bubbles, sized like the real notch in 64 pt circles:
// capsules are 140 and 216 wide, with 12 between bubbles and 24 between sections.
const WIDTHS = {circle: 1, timer: 140 / 64, capsule: 140 / 64, label: 140 / 64, files: 140 / 64, player: 216 / 64};
const GAP = 12 / 64, SECTION = 24 / 64;
// The sides and whatever is not listed here are circles, as the real notch draws them when room is short.
const SHAPES = {music: 'player', pomodoro: 'timer', timeButton: 'label', upnext: 'capsule', weather: 'capsule', systemMonitor: 'capsule'};
const shapeOf = (side, key) => key === 'notchFileShelf' && side === 'right' ? 'files' : (side === 'main' && SHAPES[key]) || 'circle';

// A running timer as the real notch draws it: a ring partly run down around a small timer sign.
const TIMER = <svg width="100%" height="100%" viewBox="-2 -2 40 40" fill="none" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round">
  <circle cx="18" cy="18" r="16.75" opacity=".2"/>
  <circle cx="18" cy="18" r="16.75" pathLength="100" strokeDasharray="68 100" transform="rotate(-90 18 18)"/>
  <circle cx="18" cy="19.5" r="6.5" strokeWidth="2.2"/>
  <path d="M15.5 9.5h5M18 19.5V16" strokeWidth="2.2"/>
</svg>;

// Where the bar draws another symbol than the editor does: AirDrop's rings, and a battery filled to its level.
const GLYPHS = {
  notchAirDrop: <svg width="66%" height="66%" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round">
    <path d="M5.6 19.7a10 10 0 1 1 12.8 0M7.8 17a6.5 6.5 0 1 1 8.4 0M10.1 14.3a3 3 0 1 1 3.8 0"/>
    <circle cx="12" cy="12" r="1.5" fill="currentColor" stroke="none"/>
  </svg>,
  battery: <svg width="62%" height="50%" viewBox="0 0 24 24" fill="currentColor">
    <path d="M4.5 6.5h14a3 3 0 0 1 3 3v5a3 3 0 0 1-3 3h-14a3 3 0 0 1-3-3v-5a3 3 0 0 1 3-3zM22.5 9.8a2.4 2.4 0 0 1 0 4.4z" opacity=".35"/>
    <path d="M4.5 6.5H17v11H4.5a3 3 0 0 1-3-3v-5a3 3 0 0 1 3-3z"/>
  </svg>,
};

function Bubble({shape, name, on}) {
  if (name === 'gap') return <i className="mini-gap"/>;
  return <i data-shape={shape} data-name={name} data-on={on || undefined}>
    {shape === 'circle' && (GLYPHS[name] ?? <WidgetSymbol name={name} size="62%"/>)}
    {/* The battery's charge sits under its glyph, as on the real notch. */}
    {shape === 'circle' && name === 'battery' && <s/>}
    {shape === 'files' && <><b/><s/></>}
    {shape === 'timer' && <><b>{TIMER}</b><s/></>}
    {shape === 'capsule' && <><b><WidgetSymbol name={name} size="70%"/></b><s/></>}
    {shape === 'label' && <s/>}
    {shape === 'player' && <><b/><s/><em/></>}
  </i>;
}

/** A small picture of a layout: the camera with the three pieces under it. */
export default function MiniNotch({left = [], main = [], right = [], icons = false, look = 'dials', className = ''}) {
  const glass = look === 'glass';
  const pieces = [['left', left], ['main', main], ['right', right]].filter(([, list]) => list.length > 0);
  // A crowded row gives up its readout capsules first, as the real notch does, so the bubbles stay readable.
  const crowded = left.length + main.length + right.length > 10;
  const shaped = (side, key) => crowded && ['capsule', 'label', 'files'].includes(shapeOf(side, key)) ? 'circle' : shapeOf(side, key);
  // One module is switched on, the look's white disc.
  const on = [...left, ...main, ...right].includes('notchKeepAwake') ? 'notchKeepAwake' : 'notchPin';
  // The whole row's width in circles, so the picture can scale it to fit.
  const units = pieces.reduce((total, [side, list]) =>
    total + SECTION + list.reduce((width, key) => width + GAP + WIDTHS[shaped(side, key)], -GAP), -SECTION);
  return <span className={`mini-notch ${icons ? 'has-icons' : ''} ${className}`} data-look={look} aria-hidden="true"
    style={glass ? {'--units': units} : undefined}>
    <span className="mini-strip"/>
    <span className="mini-pieces">{pieces.map(([side, list]) => <span key={side} className={'mini-piece mini-' + side}>
      {list.map((key, index) => glass
        ? <Bubble key={index} name={key} shape={shaped(side, key)} on={key === on}/>
        : icons
          ? <i key={index} className={key === 'gap' ? 'mini-gap' : undefined}>{key !== 'gap' && <WidgetSymbol name={key} size="62%"/>}</i>
          : <i key={index}/>)}
    </span>)}</span>
  </span>;
}
