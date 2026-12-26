import {memo} from 'react';

const LAYERS = 3;

/** Soft layers stepping out from the shape at the top of the window, sharing its corners. */
export default memo(function Backdrop({width, height}) {
  return <div className="backdrop" aria-hidden="true" style={{'--given-width': width + 'px', '--given-height': height + 'px'}}>
    {/* Widest first, so each narrower one adds a step of tone. */}
    {Array.from({length: LAYERS}, (_, i) => <i key={i} style={{'--step': LAYERS - i}}/>)}
  </div>;
});
