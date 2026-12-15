import {useDraggable} from '@dnd-kit/core';
import {useRuntimePermissions} from '../../context/useRuntimePermissions';

export default function StripButton() {
  const {keepControlStrip, controlStripBusy, updateKeepControlStrip} = useRuntimePermissions();
  const {attributes,listeners,setNodeRef} = useDraggable({
    id:'palette-native-control-strip', data:{type:'native-control-strip'},
    disabled:keepControlStrip || controlStripBusy,
  });
  return <button className="strip-button" ref={setNodeRef} {...attributes} {...listeners}
    aria-disabled={controlStripBusy} disabled={controlStripBusy} aria-pressed={keepControlStrip}
    title={keepControlStrip?'Remove the macOS Control Strip':'Click or drag to the right edge to add Apple’s expandable controls'}
    onClick={()=>updateKeepControlStrip?.(!keepControlStrip)}>
    <svg width="23" height="15" viewBox="0 0 26 16" aria-hidden="true"><rect x="1" y="2" width="24" height="12" rx="3"/><path d="M8 5 5 8l3 3M13 8h1m5 0h1"/></svg>
    {keepControlStrip?'✓':'+'} macOS Control Strip
  </button>;
}
