import {useEffect, useRef, useState} from 'react';
import {LOOKS} from '../../data/looks';
import {KeyboardScene, SampleScene} from '../Notch/Scene';
import StudioIcon from '../StudioIcon';
import WidgetSymbol from '../WidgetSymbol';
import Backdrop from './Backdrop';

/**
 * Which Mac this is, asked on first launch and from Tips. Someone new then picks a notch look, which
 * the real notch shows, so there is no picture of it here. A notch from the website is asked about
 * here too, as a step of the welcome when that is open.
 */
export default function WelcomeScreen({deviceMode, look, onContinue, choosingLook, onLook, onDone, onClose, question, offerWebsite, note}) {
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
  // Arrows move between the looks from here. The question starts on its heading, never on Use It,
  // so that a key already being typed can't answer it.
  const asked = question?.link;
  useEffect(() => {
    if (asked) ref.current.querySelector('#welcome-heading').focus();
    else if (choosingLook) ref.current.querySelector('.welcome-looks input:checked')?.focus();
  }, [choosingLook, asked]);
  const card = (id, name, note, picture) => <button type="button" className="glass device-card" aria-pressed={choice === id}
    onClick={() => setChoice(id)} onDoubleClick={() => onContinue(id)}>
    {picture}<strong>{name}</strong><span>{note}</span>
  </button>;
  return <dialog ref={ref} className="welcome" aria-labelledby="welcome-heading" onCancel={event => { event.preventDefault(); if (question) question.onNotNow(); else onClose(); }}
    onKeyDown={event => event.stopPropagation()}>
    <Backdrop width={980} height={20}/>
    <div className="welcome-body">
      <WidgetSymbol name="notchProfile" size={84}/>
      {question ? <div key="question" className="welcome-question">
        <h1 id="welcome-heading" tabIndex={-1}>Use this notch?</h1>
        {question.showing && <p>Your notch is showing it now.</p>}
        {question.setUp && <p>This replaces your current layout.{question.waiting && ' Changes waiting for Apply are replaced too.'}</p>}
        {question.leftOut && <p>{question.leftOut}</p>}
        {note && <p role="alert">{note}</p>}
        <div>
          <button type="button" className="primary large" disabled={question.busy} onClick={() => question.onUse(choice)}>Use It</button>
          <button type="button" className="quiet large" disabled={question.busy} onClick={question.onNotNow}>Not Now</button>
        </div>
      </div> : choosingLook ? <>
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
        {/* The tab index lets the keyboard reach a link in WebKit. */}
        {offerWebsite && <a className="welcome-website" tabIndex={0} href="https://caylum-hudson.github.io/brim/#bring">Use my website notch</a>}
        {note && <p role="alert">{note}</p>}
        <small>You can change this in Settings.</small>
      </>}
    </div>
  </dialog>;
}
