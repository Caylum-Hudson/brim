import StudioIcon from '../StudioIcon';
import './Notch.css';

const LINES = 9;
// The bright contour lines that sweep out from under the camera.
function ContourLines({side}) {
  return <svg className={'contour-lines ' + side} viewBox="0 0 130 84" aria-hidden="true">
    {Array.from({length: LINES}, (_, i) => <path key={i}
      strokeOpacity={0.95 * (1 - i / LINES) ** 1.25 + 0.05}
      d={`M${129 - i * 7} 0V${53 - i}q0 ${30 + i} ${30 + i * 4} ${30 + i}`}/>)}
  </svg>;
}

/** The app's navigation, in the shape of the camera cutout above it. */
export default function NotchStrip({tabs, tab, onTab}) {
  return <div className="notch-strip">
    <ContourLines side="left"/>
    <nav className="cutout" aria-label="Main">
      {tabs.map(name => <button key={name} type="button" aria-current={tab === name ? 'page' : undefined} onClick={() => onTab(name)}>
        <StudioIcon name={name} size={21}/>{name}
      </button>)}
    </nav>
    <ContourLines side="right"/>
  </div>;
}
