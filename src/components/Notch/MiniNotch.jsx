import WidgetSymbol from '../WidgetSymbol';

/** A small picture of a layout: the camera strip with the three pieces under it. */
export default function MiniNotch({left = [], main = [], right = [], icons = false, look = 'dials', className = ''}) {
  const piece = (side, list) => list.length > 0 && <span className={'mini-piece mini-' + side}>
    {list.map((key, index) => icons
      ? <i key={index} className={key === 'gap' ? 'mini-gap' : undefined}>{key !== 'gap' && <WidgetSymbol name={key} size="62%"/>}</i>
      : <i key={index}/>)}
  </span>;
  return <span className={`mini-notch ${icons ? 'has-icons' : ''} ${className}`} data-look={look} aria-hidden="true">
    <span className="mini-strip"><b/></span>
    <span className="mini-pieces">{piece('left', left)}{piece('main', main)}{piece('right', right)}</span>
  </span>;
}
