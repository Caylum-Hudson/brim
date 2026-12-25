import {memo} from 'react';

const RINGS = 30;
const DEPTH = 760;

/** Rings that echo the shape at the top of the window, fading out down the page. */
export default memo(function Backdrop({width, height}) {
  const half = width / 2;
  return <div className="backdrop" aria-hidden="true">
    <svg className="rings" width={width} height={DEPTH} viewBox={`${-half} 0 ${width} ${DEPTH}`}>
      {Array.from({length: RINGS}, (_, i) => {
        const d = 18 + i * 19 + i * i * 0.35;
        const r = 46 + d * 0.45;
        const side = half + d;
        return <path key={i} strokeOpacity={(1 - i / RINGS) ** 1.7}
          d={`M${-side} -5V${height - 46 + d * 0.55}q0 ${r} ${r} ${r}H${side - r}q${r} 0 ${r} ${-r}V-5`}/>;
      })}
    </svg>
  </div>;
});
