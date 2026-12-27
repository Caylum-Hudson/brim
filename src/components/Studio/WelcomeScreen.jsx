import {useEffect, useRef, useState} from 'react';
import {LOOKS} from '../../data/looks';
import {KeyboardScene, SampleScene} from '../Notch/Scene';
import StudioIcon from '../StudioIcon';
import WidgetSymbol from '../WidgetSymbol';
import Backdrop from './Backdrop';

/**
 * Which Mac this is, asked on first launch and from Tips. Someone new then picks a notch look, which
 * the real notch shows, so there is no picture of it here.
 */
export default function WelcomeScreen({deviceMode, look, onContinue, choosingLook, onLook, onDone, onClose}) {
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
  // Arrows move between the looks from here.
  useEffect(() => {
    if (choosingLook) ref.current.querySelector('.welcome-looks input:checked')?.focus();
  }, [choosingLook]);
  const card = (id, name, note, picture) => <button type="button" className="glass device-card" aria-pressed={choice === id}
    onClick={() => setChoice(id)} onDoubleClick={() => onContinue(id)}>
    {picture}<strong>{name}</strong><span>{note}</span>
  </button>;
  return <dialog ref={ref} className="welcome" aria-labelledby="welcome-heading" onCancel={event => { event.preventDefault(); onClose(); }}
    onKeyDown={event => event.stopPropagation()}>
    <Backdrop width={980} height={20}/>
    <div className="welcome-body">
      <WidgetSymbol name="notchProfile" size={84}/>
      {choosingLook ? <>
        <h1 id="welcome-heading">Choose a look</h1>
        <p>Your notch shows the one you pick.</p>
        {/* WebKit drops :focus-visible when arrows move between radios, so keys are noted here. */}
        <div className="welcome-looks" role="radiogroup" aria-label="Look" onPointerDown={event => delete event.currentTarget.dataset.keys} onKeyDown={event => {
          if (event.key.startsWith('Arrow')) event.currentTarget.dataset.keys = '';
          if (event.key !== 'Enter') return;
          event.preventDefault();
          // A held Return that answered the last question must not answer this one too.
          if (!event.repeat) onDone();
        }}>
          {LOOKS.map(([id, name]) => <label key={id} className="glass">
            <input type="radio" name="welcome-look" value={id} checked={look === id} onChange={() => onLook(id)}/>
            <span>{look === id && <StudioIcon name="check" size={15}/>}{name}</span>
          </label>)}
        </div>
        <button type="button" className="primary large" onClick={onDone}>Continue</button>
        <small>You can change this later in Settings → Notch → Look.</small>
      </> : <>
        <h1 id="welcome-heading">Welcome to Brim</h1>
        <p>Which Mac do you have?</p>
        <div className="welcome-choices" role="group" aria-label="Which Mac do you have?">
          {card('notch', 'Mac with a notch', 'Widgets drop down under the camera',
            <SampleScene look={look}/>)}
          {card('touchbar', 'Mac with a Touch Bar (beta)', 'Widgets live above your keyboard',
            <KeyboardScene main={['escape', 'music', 'pomodoro', 'battery', 'brightness', 'volume']}/>)}
        </div>
        <button type="button" className="primary large" onClick={() => onContinue(choice)}>Continue</button>
        <small>You can change this in Settings.</small>
      </>}
    </div>
  </dialog>;
}
