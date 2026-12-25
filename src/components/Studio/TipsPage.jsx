import {GITHUB_REPO_URL} from '../../utils/starPrompt.js';
import MiniNotch from '../Notch/MiniNotch';
import {KeyboardScene, NotchScene} from '../Notch/Scene';
import StudioIcon from '../StudioIcon';
import WidgetSymbol from '../WidgetSymbol';

const Key = ({children}) => <kbd>{children}</kbd>;
const Chip = ({icon, children, on}) => <span className={'tip-chip' + (on ? ' on' : '')}><WidgetSymbol name={icon} size={24}/>{children}</span>;
const Then = () => <StudioIcon name="chevron" size={15}/>;

// `only` hides a tip on the other kind of Mac. `go` is the page its button opens.
const TIPS = [
  {title: 'Hold Focus Timer for a break', text: 'A click starts or stops work. Hold it while it’s stopped to start a break.', art: <Chip icon="pomodoro" on>Hold</Chip>},
  {title: 'Find any widget', text: 'Press it anywhere in Brim, then start typing. Esc clears the search.', art: <><Key>⌘</Key><Key>F</Key></>},
  {title: 'Start studying in one click', text: 'Study Mode and Work Mode open your apps and sites together, and can run a Shortcut.', art: <><Chip icon="study"/><Then/><Chip icon="appWindows"/></>, go: ['Studio', 'Open Studio']},
  {title: 'Give each app its own layout', text: 'Add a layout for an app in Studio. It swaps in when you open that app.', art: <span className="tip-layouts"><MiniNotch left={[1]} main={[1, 2, 3, 4]} right={[1, 2]}/><MiniNotch left={[1, 2]} main={[1, 2]} right={[1]}/></span>, go: ['Studio', 'Open Studio']},
  {title: 'Point at one piece', text: 'Move up to something live beside the camera and only that part drops down. Click the camera for everything.', art: <Chip icon="music" on>4:20</Chip>, only: 'notch'},
  {title: 'Drop files on the notch', text: 'Drag a file to the top of your screen. File Shelf holds it, and AirDrop sends it.', art: <><Chip icon="notchFileShelf"/><Then/><Chip icon="notchAirDrop"/></>, only: 'notch'},
  {title: 'Keep an app’s own Touch Bar', text: 'Open the app, click Brim in the menu bar and choose Use Native Bar in Current App.', art: <Chip icon="exitTouchbar"/>, only: 'touchbar', go: ['Settings', 'Choose Apps']},
  {title: 'Keep Apple’s Control Strip', text: 'Turn it on in Settings to keep brightness, volume and Siri at the right edge.', art: <><Chip icon="brightness"/><Chip icon="volume"/></>, only: 'touchbar', go: ['Settings', 'Open Settings']},
  {title: 'Open the full slider', text: 'Tap Brightness or Volume on the Touch Bar for a wide slider. Tap Back to close it.', art: <Chip icon="volume" on/>, only: 'touchbar'},
  {title: 'Move widgets with the keyboard', text: 'Tab to a widget and it lights up on your notch. Return opens its settings, Delete removes it, and these move it.', art: <><Key>⌥</Key><Key>←</Key><Key>→</Key></>, only: 'notch'},
  {title: 'Undo anything', text: '⇧⌘Z brings it back. ⌘S applies your changes.', art: <><Key>⌘</Key><Key>Z</Key></>},
  {title: 'Tuck widgets into a group', text: 'Drop a widget onto a Group to put it inside. Double-click the group to see inside.', art: <><Chip icon="weather"/><Then/><Chip icon="group"/></>},
  {title: 'Star your favorites', text: 'Point at a widget in the drawer and click its star. It moves to the front.', art: <Chip icon="notchClipboard" on>★</Chip>},
  {title: 'Make your own shortcut buttons', text: 'Developer mode turns any keyboard shortcut into a widget.', art: <><Key>⇧</Key><Key>⌘</Key><Key>K</Key></>, go: ['Settings', 'Open Settings']},
  {title: 'Turn Brim off for a while', text: 'Use the switch in Settings. Your layouts are kept.', art: <span className="tip-switch"/>, go: ['Settings', 'Open Settings']},
  {title: 'Move to another Mac', text: 'Export a backup in Settings and import it on the other Mac.', art: <Chip icon="notchRecentTray"/>, go: ['Settings', 'Back Up']},
  {title: 'Shortcuts stopped after an update?', text: 'Remove Brim from Accessibility in System Settings, add it again, then recheck.', art: <Chip icon="missionControl"/>, go: ['Settings', 'Check Access']},
];

export default function TipsPage({deviceMode, look, onNavigate, onReplay}) {
  const onNotch = deviceMode === 'notch';
  return <main className="page tips-page">
    <div className="page-heading"><h1>Tips</h1>
      <button type="button" className="quiet" onClick={onReplay}>Replay Tutorial</button>
      <a className="button quiet" href={`${GITHUB_REPO_URL}/blob/main/FIRST-RUN.md`}>Full Guide ↗</a>
    </div>
    <section className="glass tip-hero">
      <div>
        <h2>{onNotch ? <>Your notch is the editor.<br/>Drag straight onto it.</> : <>Build your bar<br/>right on the keyboard.</>}</h2>
        <p>{onNotch ? 'Pull a widget out of this window and up to the top of your screen. It snaps in beside widgets like it, and you can drag it anywhere from there.'
          : 'Pull a widget up from the drawer. It lands where you let go, and goes to your Touch Bar when you choose Apply.'}</p>
      </div>
      {onNotch
        ? <NotchScene look={look} left={['notchPin', 'notchMirror']} main={['music', 'notchAppVolume', 'gap', 'pomodoro', 'battery']} right={['notchFileShelf', 'notchAirDrop']}>
          <span className="widget-icon tip-dragged" data-pack="time-status"><WidgetSymbol name="weather" size={34}/></span>
        </NotchScene>
        : <KeyboardScene main={['escape', 'music', 'notchAppVolume', 'pomodoro', 'battery', 'brightness', 'volume']}/>}
    </section>
    <div className="tip-cards">
      {TIPS.filter(tip => !tip.only || tip.only === deviceMode).map(({title, text, art, go}) => <article key={title} className="glass tip-card">
        <div className="tip-art" aria-hidden="true">{art}</div>
        <h3>{title}</h3><p>{text}</p>
        {go && <button type="button" className="link" onClick={() => onNavigate(go[0])}>{go[1]}</button>}
      </article>)}
    </div>
  </main>;
}
