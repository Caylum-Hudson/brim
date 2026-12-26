import {useEffect, useRef, useState} from 'react';
import {KeyboardScene, NotchScene} from '../Notch/Scene';
import WidgetSymbol from '../WidgetSymbol';
import Backdrop from './Backdrop';

/** The one question Brim asks, on first launch and from Tips. */
export default function WelcomeScreen({deviceMode, look, onContinue, onClose}) {
  const ref = useRef(null);
  const [choice, setChoice] = useState(deviceMode);
  useEffect(() => {
    const dialog = ref.current;
    const before = document.activeElement;
    dialog.showModal();
    return () => {
      dialog.close();
      if (before instanceof HTMLElement && before.isConnected) before.focus();
    };
  }, []);
  const card = (id, name, note, picture) => <button type="button" className="glass device-card" aria-pressed={choice === id}
    onClick={() => setChoice(id)} onDoubleClick={() => onContinue(id)}>
    {picture}<strong>{name}</strong><span>{note}</span>
  </button>;
  return <dialog ref={ref} className="welcome" aria-labelledby="welcome-heading" onCancel={event => { event.preventDefault(); onClose(); }}
    onKeyDown={event => event.stopPropagation()}>
    <Backdrop width={980} height={20}/>
    <div className="welcome-body">
      <WidgetSymbol name="notchProfile" size={84}/>
      <h1 id="welcome-heading">Welcome to Brim</h1>
      <p>Which Mac do you have?</p>
      <div className="welcome-choices" role="group" aria-label="Which Mac do you have?">
        {card('notch', 'Mac with a notch', 'Widgets drop down under the camera',
          <NotchScene look={look} left={['notchPin', 'notchMirror']} main={['music', 'pomodoro', 'notchKeepAwake', 'battery']} right={['notchFileShelf', 'notchAirDrop']}/>)}
        {card('touchbar', 'Mac with a Touch Bar (beta)', 'Widgets live above your keyboard',
          <KeyboardScene main={['escape', 'music', 'pomodoro', 'battery', 'brightness', 'volume']}/>)}
      </div>
      <button type="button" className="primary large" onClick={() => onContinue(choice)}>Continue</button>
      <small>You can change this in Settings.</small>
    </div>
  </dialog>;
}
