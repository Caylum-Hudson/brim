import Bubble from './Bubble';

/** Shown when the pieces are wider than the screen, so the notch has to scroll. */
export default function FullBarBubble({count, canGroup, onGroup, onClose}) {
  return <Bubble at={{x: null}} label="Your notch is full" width={340} focus={false} onClose={onClose} className="full-bar">
    <h2>Your notch is full</h2>
    <p>{count} widgets are wider than your screen, so the notch scrolls sideways to reach them all.</p>
    <div className="bubble-actions">
      <button type="button" className="quiet" onClick={onClose}>Leave It</button>
      {canGroup && <button type="button" onClick={onGroup}>Make a Group</button>}
    </div>
  </Bubble>;
}
