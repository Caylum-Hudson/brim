import ControlIcon from './ControlIcon/ControlIcon';
import {hasSymbol, symbols} from '../data/widgetSymbols.js';

function shape([kind, ...v], key) {
  const line = {fill: 'none', stroke: 'currentColor', strokeLinecap: 'round', strokeLinejoin: 'round'};
  if (kind === 'f') return <path key={key} d={v[0]} opacity={v[1]}/>;
  if (kind === 's') return <path key={key} {...line} d={v[0]} strokeWidth={v[1]} opacity={v[2]}/>;
  // A line cut out of a solid shape.
  if (kind === 'k') return <path key={key} {...line} className="symbol-cut" d={v[0]} strokeWidth={v[1]}/>;
  if (kind === 'r') return <rect key={key} x={v[0]} y={v[1]} width={v[2]} height={v[3]} rx={v[4]} opacity={v[5]}/>;
  if (kind === 'b') return <rect key={key} {...line} x={v[0]} y={v[1]} width={v[2]} height={v[3]} rx={v[4]} strokeWidth="1.8" opacity=".5"/>;
  if (kind === 'o') return <circle key={key} {...line} cx={v[0]} cy={v[1]} r={v[2]} strokeWidth={v[3]}/>;
  return <circle key={key} cx={v[0]} cy={v[1]} r={v[2]} opacity={v[3]}/>;
}

export default function WidgetSymbol({name, size = 22}) {
  if (name === 'notchProfile') return <svg className="widget-symbol" width={size} height={size} viewBox="0 0 100 100" aria-hidden="true">
    <path fillRule="evenodd" d="M5 70Q5 65 13 63Q24 60 24 49L24 35Q24 22 36 23Q48 24 57 19Q68 14 72 27L78 43Q82 52 92 49Q97 48 96 54C93 71 7 86 5 70ZM47 38a8 8 0 1 0 16 0a8 8 0 1 0-16 0Z"/>
  </svg>;
  if (!hasSymbol(name)) return <ControlIcon type={name}/>;
  return <svg className="widget-symbol" width={size} height={size} viewBox="0 0 24 24" aria-hidden="true">{symbols[name].map(shape)}</svg>;
}
