import {normalizeSessionItems, sessionError} from './launchSession.js';
import {BAR_WIDTH, contentFitWidth, isPrecise, layoutFrames, normalizeAlignment, spacingGap} from './positionLayout.js';

// Share the exact usable intervals with AppKit. In automatic mode the
// highlight identifies an alignment lane. Precise mode highlights free space.
export function notchBarGuide(bar, item, options) {
  if (!isPrecise(bar)) return {lanes:[[0,1/3],[1/3,2/3],[2/3,1]]};
  const frames = layoutFrames(bar, options);
  const width = frames.get(item.id)?.width ?? contentFitWidth(item);
  const gap = spacingGap(bar) ?? 0;
  frames.delete(item.id);
  const lanes = [];
  let start = 0;
  function add(end) {
    if (end - start >= width) lanes.push([start / BAR_WIDTH,end / BAR_WIDTH]);
  }
  for (const frame of [...frames.values()].sort((a,b)=>a.x-b.x)) {
    add(frame.x - gap);
    start = Math.max(start,frame.x + frame.width + gap);
  }
  add(BAR_WIDTH);
  return {lanes,width};
}

// Native coordinates describe the visible layout. Studio may already contain
// unsaved changes, so fall back to relative placement when wing counts differ.
export function placeNotchDrop(root, source, target, options) {
  const item = {...source};
  const rest = root.filter(entry => entry.id !== item.id);
  const fraction = Math.max(0, Math.min(1, target.fraction));
  if (!Number.isFinite(fraction)) return null;
  if (target.zone === 'leftWing' || target.zone === 'rightWing') {
    item.notchZone = target.zone;
    delete item.position;
    delete item.studioPosition;
    delete item.studioGap;
    const wing = root.filter(entry => entry.notchZone === target.zone);
    const slot = target.count === wing.length && Number.isInteger(target.index)
      ? target.index : Math.round(fraction * wing.length);
    const before = wing.slice(slot).find(entry => entry.id !== item.id);
    rest.splice(before ? rest.indexOf(before) : rest.length, 0, item);
    return rest;
  }
  if (target.zone !== 'bar') return null;
  delete item.notchZone;
  const bar = root.filter(entry => !entry.notchZone);
  const frames = layoutFrames(bar, options);
  const x = fraction * BAR_WIDTH;
  const others = bar.filter(entry => entry.id !== item.id);
  if (!isPrecise(bar)) {
    // Preserve automatic alignment and order within the chosen lane.
    item.align = fraction < 1/3 ? 'left' : fraction > 2/3 ? 'right' : 'center';
    const before = others.find(entry => {
      const frame = frames.get(entry.id);
      return normalizeAlignment(entry.align) === item.align && frame.x + frame.width / 2 > x;
    });
    rest.splice(before ? rest.indexOf(before) : rest.length, 0, item);
    return rest;
  }

  const {lanes,width} = notchBarGuide(bar, item, options);
  if (!lanes.length) return null;
  const gap = spacingGap(bar);
  const desired = Math.round(x - width / 2);
  const [start,end] = lanes.map(([left,right]) => [Math.round(left*BAR_WIDTH),Math.round(right*BAR_WIDTH)-width])
    .sort(([a,b],[c,d]) => Math.max(a-desired,desired-b,0) - Math.max(c-desired,desired-d,0))[0];
  item.studioPosition = Math.max(start,Math.min(end,desired));
  if (gap !== null) item.studioGap = gap;
  return [...rest, item];
}

// A newly dropped Study or Work key has no destinations yet. Render its
// label without an action until configured. Never change the editable draft.
export function notchPreviewItems(items) {
  return normalizeSessionItems(items).map(item => {
    if (item.type === 'group' && item.items) return {...item,items:notchPreviewItems(item.items)};
    if (item.actions?.some(action => action.action === 'launchSession' && sessionError(action.session))) {
      return {...item,actions:[]};
    }
    return item;
  });
}

export function wingSignature(items) {
  return JSON.stringify(items.filter(item => item.notchZone));
}

export function wingOverflowMessage(sides) {
  if (!sides?.length) return null;
  return 'Some widgets won’t fit on the ' + sides.map(side=>side+' wing').join(' and ') + '.';
}
