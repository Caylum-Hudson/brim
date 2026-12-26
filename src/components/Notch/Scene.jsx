import keyboard from '../../assets/keyboard.jpg';
import WidgetSymbol from '../WidgetSymbol';
import MiniNotch from './MiniNotch';

/** A small Mac screen with a layout open at the top. */
export function NotchScene({left, main, right, look, palette, className = '', children}) {
  return <span className={'scene ' + className} data-palette={palette} aria-hidden="true">
    <MiniNotch icons left={left} main={main} right={right} look={look}/>
    {children}
  </span>;
}

const SAMPLE = {left: ['notchPin', 'notchMirror'], main: ['music', 'pomodoro', 'notchKeepAwake', 'battery'], right: ['notchFileShelf', 'notchAirDrop']};
// Glass pictures keep the real notch's order. `few` leaves room for bigger bubbles beside the other looks.
const GLASS = {left: ['notchPin', 'notchMirror', 'notchKeepAwake'], main: ['music', 'pomodoro'], right: ['notchFileShelf', 'notchAirDrop', 'battery']};
const GLASS_FEW = {left: ['notchPin', 'notchKeepAwake'], main: ['music', 'pomodoro'], right: ['notchFileShelf']};

/** The same example layout wherever a notch is pictured. */
export function SampleScene({look, few = false}) {
  return <NotchScene {...(look !== 'glass' ? SAMPLE : few ? GLASS_FEW : GLASS)} look={look}/>;
}

/** The top of a Touch Bar Mac's keyboard with a layout on the strip. */
export function KeyboardScene({main, className = ''}) {
  return <span className={'scene keyboard-scene ' + className} aria-hidden="true">
    <img src={keyboard} alt="" draggable="false"/>
    <span className="keyboard-scene-bar">{main.map((key, index) => <i key={index}><WidgetSymbol name={key} size="70%"/></i>)}</span>
  </span>;
}
