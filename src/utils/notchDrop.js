import {normalizeSessionItems, sessionError} from './launchSession.js';
import {BAR_WIDTH, contentFitWidth, distributeItemsEvenly, isPrecise, layoutFrames, normalizeAlignment, spacingGap} from './positionLayout.js';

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

/** Main-bar widgets in the order they appear, left to right. */
export function barOrder(bar, options) {
  const frames = layoutFrames(bar, options);
  const middle = entry => frames.get(entry.id).x + (isPrecise(bar) ? 0 : frames.get(entry.id).width / 2);
  const lane = entry => isPrecise(bar) ? 0 : ['left','center','right'].indexOf(normalizeAlignment(entry.align));
  return bar.map((entry, index) => ({entry, index}))
    .sort((a, b) => lane(a.entry) - lane(b.entry) || middle(a.entry) - middle(b.entry) || a.index - b.index)
    .map(({entry}) => entry);
}

/**
 * Put a widget just before another one in a row, or at the end when `before` is missing.
 * The notch only cares about order, so this always succeeds: a row placed by hand keeps
 * its positions when the widget fits, and is spread out again when it does not.
 */
export function placeInRow(row, source, before, options) {
  const item = {...source};
  delete item.notchZone;
  const others = barOrder(row, options).filter(entry => entry.id !== item.id);
  const slot = before ? others.findIndex(entry => entry.id === before.id) : others.length;
  const at = slot < 0 ? others.length : slot;
  const previous = others[at - 1];
  const next = others[at];
  const rest = row.filter(entry => entry.id !== item.id);
  if (!isPrecise(row)) {
    const own = normalizeAlignment(item.align);
    const fits = [previous, next].some(entry => entry && normalizeAlignment(entry.align) === own);
    if (!fits && (previous || next)) item.align = normalizeAlignment((previous || next).align);
    const followsNext = next && normalizeAlignment(next.align) === normalizeAlignment(item.align);
    rest.splice(followsNext ? rest.indexOf(next) : previous ? rest.indexOf(previous) + 1 : 0, 0, item);
    return rest;
  }
  const gap = spacingGap(row);
  const frames = layoutFrames(rest, options);
  const width = contentFitWidth(item);
  const start = previous ? frames.get(previous.id).x + frames.get(previous.id).width + (gap ?? 4) : 0;
  const end = next ? frames.get(next.id).x - (gap ?? 4) : BAR_WIDTH;
  if (end - start >= width) {
    item.studioPosition = Math.round(start);
    if (gap !== null) item.studioGap = gap;
    return [...rest, item];
  }
  const ordered = [...others.slice(0, at), item, ...others.slice(at)];
  const numbered = ordered.map((entry, index) => ({...entry, studioPosition: index}));
  let spread;
  try { spread = distributeItemsEvenly(numbered, options); }
  catch {
    // More than the row can hold. The notch scrolls, so only the order has to survive.
    spread = numbered.map((entry, index) => ({...entry, studioPosition: Math.round(index * (BAR_WIDTH - 24) / Math.max(1, ordered.length - 1))}));
  }
  const positions = new Map(spread.map(entry => [entry.id, entry.studioPosition]));
  return [...rest, item].map(entry => {
    const placed = {...entry, studioPosition: positions.get(entry.id)};
    delete placed.studioGap;
    return placed;
  });
}

/** The widgets of each piece, in the order they appear. */
export function notchZones(root, options) {
  const wing = zone => root.filter(entry => entry.notchZone === zone);
  return {
    leftWing: wing('leftWing'),
    bar: barOrder(root.filter(entry => !entry.notchZone), options),
    rightWing: wing('rightWing'),
  };
}

/** Which group is open, each by its order among the groups beside it, counted the way the Mac does. */
export function groupPlace(root, path) {
  let level = root;
  return path.map(id => {
    const groups = [undefined, 'leftWing', 'rightWing'].flatMap(zone => level.filter(entry => entry.type === 'group' && (entry.notchZone || undefined) === zone));
    const index = groups.findIndex(entry => entry.id === id);
    level = groups[index]?.items || [];
    return Math.max(0, index);
  });
}

const STAYS_PUT = new Set(['timeButton', 'battery', 'group']);
/** Tuck the last widgets of a crowded row into one new group, where they were. */
export function groupLastWidgets(row, count, makeGroup, options) {
  const ordered = barOrder(row, options);
  const moved = ordered.filter(entry => !STAYS_PUT.has(entry.type)).slice(-count);
  if (moved.length < 2) return null;
  const inside = moved.map(entry => {
    const child = {...entry};
    delete child.studioPosition;
    delete child.studioGap;
    return child;
  });
  const group = makeGroup(inside);
  const after = ordered.slice(ordered.indexOf(moved.at(-1)) + 1)[0];
  return {group, row: placeInRow(row.filter(entry => !moved.includes(entry)), group, after, options)};
}

const withoutTall = entry => {
  const copy = {...entry};
  delete copy.notchTall;
  return copy;
};

/** One of a pair that another widget took the top half from, moved to the far side of it. */
function movedAfter(root, id, partnerId, options) {
  const moving = root.find(entry => entry.id === id);
  const partner = root.find(entry => entry.id === partnerId);
  if (!moving || !partner) return root;
  if (moving.notchZone) {
    const rest = root.filter(entry => entry !== moving);
    rest.splice(rest.indexOf(partner) + 1, 0, moving);
    return rest;
  }
  const bar = root.filter(entry => !entry.notchZone);
  const others = barOrder(bar, options).filter(entry => entry !== moving);
  const next = others[others.indexOf(partner) + 1];
  return [...placeInRow(bar, moving, next, options), ...root.filter(entry => entry.notchZone)];
}

// Native coordinates describe the visible layout. Studio may already contain
// unsaved changes, so fall back to relative placement when the counts differ.
export function placeNotchDrop(root, source, target, options) {
  // Held in the middle, a half-height widget takes a whole place. Held high or low it
  // stacks, and a widget it stacks with gives up a place of its own.
  if (target.pairId) root = root.map(entry => entry.id === target.pairId ? withoutTall(entry) : entry);
  if (target.outId) root = movedAfter(root, target.outId, target.pairId, options);
  let item = {...source};
  if (target.tall === true) item.notchTall = true;
  else if (target.tall === false) item = withoutTall(item);
  const rest = root.filter(entry => entry.id !== item.id);
  const byNeighbor = target.beforeId !== undefined;
  const fraction = byNeighbor ? 1 : Math.max(0, Math.min(1, target.fraction));
  if (!Number.isFinite(fraction)) return null;
  if (target.zone === 'leftWing' || target.zone === 'rightWing') {
    item.notchZone = target.zone;
    delete item.position;
    delete item.studioPosition;
    delete item.studioGap;
    const wing = root.filter(entry => entry.notchZone === target.zone);
    if (byNeighbor) {
      const neighbor = rest.findIndex(entry => entry.id === target.beforeId);
      rest.splice(neighbor < 0 ? rest.length : neighbor, 0, item);
      return rest;
    }
    const slot = target.count === wing.length && Number.isInteger(target.index)
      ? target.index : Math.round(fraction * wing.length);
    const before = wing.slice(slot).find(entry => entry.id !== item.id);
    rest.splice(before ? rest.indexOf(before) : rest.length, 0, item);
    return rest;
  }
  if (target.zone !== 'bar') return null;
  delete item.notchZone;
  const bar = root.filter(entry => !entry.notchZone);
  const known = target.count === bar.length && Number.isInteger(target.index);
  if (byNeighbor || known) {
    const before = byNeighbor ? bar.find(entry => entry.id === target.beforeId)
      : barOrder(bar, options).slice(target.index).find(entry => entry.id !== item.id);
    return [...placeInRow(bar, item, before, options), ...rest.filter(entry => entry.notchZone)];
  }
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

export function wingOverflowMessage(sides) {
  if (!sides?.length) return null;
  return 'Some widgets won’t fit on the ' + sides.map(side=>side+' wing').join(' and ') + '.';
}
