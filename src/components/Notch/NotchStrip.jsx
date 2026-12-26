import StudioIcon from '../StudioIcon';
import './Notch.css';

/** The app's navigation, in the shape of the camera cutout above it. */
export default function NotchStrip({tabs, tab, onTab}) {
  return <div className="notch-strip">
    <nav className="cutout" aria-label="Main">
      {tabs.map(name => <button key={name} type="button" aria-current={tab === name ? 'page' : undefined} onClick={() => onTab(name)}>
        <StudioIcon name={name} size={21}/>{name}
      </button>)}
    </nav>
  </div>;
}
