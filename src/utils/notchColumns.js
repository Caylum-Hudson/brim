// Half-height widgets share a column two at a time, the first on top. An edit must leave every
// column it did not touch as it was, so a widget can be marked (`notchAlone`) to keep a whole
// place. The Mac follows the same rules in NotchPieceLayout (NotchTile.swift), and both are
// checked against notchColumns.cases.json.

/**
 * The widgets that must be marked so that exactly `pairs` share a column. `rows` holds the ids of
 * each piece in order, and `short` says which could share one.
 */
export function standAlone(rows, pairs, short) {
  const paired = new Set(pairs.map(pair => JSON.stringify(pair)));
  const marked = [];
  for (const row of rows) {
    // Whether the column to the right begins with a widget that would pair.
    let open = false;
    for (let index = row.length - 1; index >= 0; index -= 1) {
      if (index && paired.has(JSON.stringify([row[index - 1], row[index]]))) { open = true; index -= 1; continue; }
      if (open && short(row[index])) { marked.push(row[index]); open = false; }
      else open = short(row[index]);
    }
  }
  return marked;
}

/**
 * Who shares a column in one row. `kept` pairs stay together while both are still short; the
 * other short neighbors pair in order.
 */
export function pairUp(row, short, kept = []) {
  const known = new Set(kept.map(pair => JSON.stringify(pair)));
  const starts = index => index >= 0 && index < row.length - 1 && short(row[index]) && short(row[index + 1]) &&
    known.has(JSON.stringify([row[index], row[index + 1]]));
  const pairs = [];
  for (let index = 0; index < row.length - 1; index += 1) {
    if (!short(row[index]) || !short(row[index + 1]) || (starts(index + 1) && !starts(index))) continue;
    pairs.push([row[index], row[index + 1]]);
    index += 1;
  }
  return pairs;
}

// What the Mac last said is short. A widget it has not measured yet counts as short.
const isShort = (entry, tiles) => tiles[entry.id] !== false && !entry.notchTall;

/** The pairs on screen now. `rows` holds each piece's widgets in order. */
export function pairsIn(rows, {tiles = {}, pairs = []} = {}) {
  return rows.flatMap(row => {
    const open = new Set(row.filter(entry => isShort(entry, tiles) && !entry.notchAlone).map(entry => entry.id));
    return pairUp(row.map(entry => entry.id), id => open.has(id), pairs);
  });
}

/** The columns of one row when only these pairs share. */
function columnsOf(row, pairs) {
  const columns = [];
  for (let index = 0; index < row.length; index += 1) {
    const both = pairs.some(([a, b]) => a === row[index].id && b === row[index + 1]?.id);
    columns.push(row.slice(index, index + (both ? 2 : 1)));
    if (both) index += 1;
  }
  return columns;
}

/**
 * Where `item` goes when it is put before `beforeId` in a row, without splitting a pair, and the
 * lone short neighbor it shares a column with, if any. `choose` orders or limits the neighbors to try.
 * A slot inside a pair moves in front of it, or behind it when `leads` says `item` follows.
 */
export function beside(row, {beforeId, ...target}, item, columns, choose = sides => sides, leads = () => true) {
  if (!columns) return {...target, beforeId};
  const pairs = pairsIn([row], columns);
  const rest = row.filter(entry => entry.id !== item.id);
  const list = columnsOf(rest, pairs.filter(pair => !pair.includes(item.id)));
  // Index of the first column at or after the slot.
  let at = list.findIndex(column => column.some(entry => entry.id === beforeId));
  if (at < 0) at = list.length;
  else if (list[at][0].id !== beforeId && !leads(list[at][1])) at += 1;
  const place = {...target, beforeId: list[at]?.[0].id ?? null};
  if (!isShort(item, columns.tiles)) return place;
  const lone = column => column?.length === 1 && isShort(column[0], columns.tiles);
  // A widget the Mac has not measured may turn out to be a whole tile. The one on its right must
  // not then take half of the pair after it.
  const unsure = columns.tiles[item.id] === undefined;
  const after = list[at + 1];
  const sides = [
    lone(list[at - 1]) && {side: 'left', entry: list[at - 1][0]},
    lone(list[at]) && !(unsure && after?.length === 2) && {side: 'right', entry: list[at][0]},
  ].filter(Boolean);
  const partner = choose(sides)[0];
  if (!partner) return place;
  if (partner.side === 'left') return {...place, pairId: partner.entry.id};
  return {...place, beforeId: partner.entry.id, pairId: partner.entry.id};
}

/**
 * A step left (-1) or right (1) among the columns of a row: swapping within a pair, stepping out of
 * it, or passing the next column. Null when there is nowhere further to go in this row.
 */
export function stepped(row, item, step, columns) {
  const index = row.findIndex(entry => entry.id === item.id);
  if (!columns) {
    if (index + step < 0 || index + step >= row.length) return null;
    return {beforeId: step < 0 ? row[index - 1].id : row[index + 2]?.id ?? null};
  }
  const pairs = pairsIn([row], columns);
  const list = columnsOf(row, pairs);
  const at = list.findIndex(column => column.some(entry => entry.id === item.id));
  const column = list[at];
  const first = i => list[i]?.[0].id ?? null;
  const toward = side => sides => sides.filter(entry => entry.side === side);
  const direction = step < 0 ? 'left' : 'right';
  if (column.length === 2) {
    const top = column[0].id === item.id;
    const other = column[top ? 1 : 0].id;
    if (top === step > 0) return {beforeId: step > 0 ? first(at + 1) : other, pairId: other};
    // Out of the pair on that side, sharing with a lone neighbor there.
    return beside(row, {beforeId: step < 0 ? other : first(at + 1)}, item, columns, toward(direction));
  }
  if (!list[at + step]) return null;
  return beside(row, {beforeId: step < 0 ? first(at - 1) : first(at + 2)}, item, columns,
    sides => sides.sort((a, b) => Number(b.side === direction) - Number(a.side === direction)));
}

const marked = (entry, alone) => {
  if (Boolean(entry.notchAlone) === alone) return entry;
  const copy = {...entry, notchAlone: true};
  if (!alone) delete copy.notchAlone;
  return copy;
};

/** `list` with exactly these widgets of `rows` marked. Anything not in `rows` keeps what it had. */
export function withMarks(list, rows, ids) {
  const shown = new Set(rows.flat().map(entry => entry.id));
  const alone = new Set(ids.map(String));
  return list.map(entry => shown.has(entry.id) ? marked(entry, alone.has(String(entry.id))) : entry);
}

/**
 * `list`, the layout after an edit, marked so that every column the edit did not touch stays as it
 * was. `before` and `after` are its rows before and after. `moved` is the widget that was added,
 * moved or removed, and `partner` the one it now shares a column with.
 */
export function keepColumns(before, after, list, columns, {moved, partner} = {}) {
  // Only the Mac knows what is short. Without it, nothing is changed.
  if (!columns) return list;
  const pairs = pairsIn(before, columns).filter(pair => !pair.includes(moved) && !pair.includes(partner));
  const entries = new Map(after.flat().map(entry => [entry.id, entry]));
  const rows = after.map(row => row.map(entry => entry.id));
  if (partner) {
    const row = rows.find(ids => ids.includes(moved) && ids.includes(partner));
    if (row) pairs.push(row.indexOf(moved) < row.indexOf(partner) ? [moved, partner] : [partner, moved]);
  }
  const short = id => isShort(entries.get(id), columns.tiles);
  const alone = standAlone(rows, pairs, short);
  // A new widget may turn out to be a whole tile. Hold the lone one after its pair where it is.
  if (partner && columns.tiles[moved] === undefined) {
    const row = rows.find(ids => ids.includes(moved)) || [];
    const next = row[Math.max(row.indexOf(moved), row.indexOf(partner)) + 1];
    if (next && short(next) && !alone.includes(next) && !pairs.some(pair => pair.includes(next))) alone.push(next);
  }
  return withMarks(list, after, alone);
}
