import test from 'node:test';
import assert from 'node:assert/strict';
import {BROKEN_LINK, NEWER_LINK, WEBSITE_LINK_LIMIT, leftOutNote, mergeWebsiteNotch, readWebsiteNotch} from './websiteNotch.js';
import {STARTER_SESSIONS} from '../data/starterPresets.js';
import {LOOKS, knownLook, withoutLook} from '../data/looks.js';
import {elementTypes} from '../data/elementDefinitions.js';

const encode = data => Buffer.from(typeof data === 'string' ? data : JSON.stringify(data)).toString('base64url');
const linkFor = (data, v = 1) => `brim://notch?v=${v}&layout=${encode(data)}`;
const workspace = (items, extra = {}) => ({version: 1, profiles: {default: {id: 'default', name: 'Default', enabled: true, items}}, ...extra});

// The three notches the website's samples send, as it writes them.
const session = (title, app, width) => ({type: 'staticButton', title, width, align: 'left',
  actions: [{trigger: 'singleTap', action: 'launchSession', session: {apps: [app], websites: [], shortcut: ''}}]});
const place = (type, width, notchZone, extra = {}) => ({type, width, align: 'center', ...(notchZone ? {notchZone} : {}), ...extra});
const clock = place('timeButton', undefined, null, {formatTemplate: 'HH:mm', locale: 'en_US', timeZone: ''});
const shelves = [place('notchFileShelf', 168, 'rightWing'), place('notchAirDrop', 84, 'rightWing'), place('notchClipboard', 88, 'rightWing')];
const SAMPLES = [
  [session('Study', 'com.apple.Notes', 88), place('notchKeepAwake', 86), place('pomodoro', undefined, null, {workTime: 1500, restTime: 300}),
    clock, place('notchScratchpad', 84), place('notchConvert', 88), {type: 'battery', align: 'right'}, place('notchProfile', 106, 'leftWing'),
    place('notchPin', 36, 'leftWing'), place('music', 152, 'leftWing', {refreshInterval: 5, disableMarquee: false}), ...shelves],
  [session('Work', 'com.apple.iCal', 84), place('notchKeepAwake', 86), place('notchMeetingMode', 96), clock,
    place('upnext', 148, null, {from: 0, to: 12, maxToShow: 3, autoResize: false}), place('notchProfile', 106, 'leftWing'),
    place('audioOutput', 112, 'leftWing'), place('notchAppVolume', 88, 'leftWing'), place('micMute', 44, 'leftWing'), ...shelves],
  [place('notchKeepAwake', 86), place('notchColorPicker', 84), place('windowSnap', 142, null, {mode: 'strip'}),
    {type: 'systemMonitor', metrics: ['cpu', 'memory', 'temperature'], align: 'right', studioId: 'item-1', studioPreviewSignature: '5b332d29'},
    place('notchRunawayAlert', 86), place('notchProfile', 106, 'leftWing'), place('notchPin', 36, 'leftWing'),
    place('notchMiniMedia', 126, 'leftWing'), place('notchAppVolume', 88, 'leftWing'), ...shelves],
].map(items => workspace(JSON.parse(JSON.stringify(items)), {settings: {palette: 'tide', notchLook: 'dials'}}));

test('the website’s own notches arrive whole', () => {
  for (const sample of SAMPLES) {
    const result = readWebsiteNotch(linkFor(sample));
    assert.deepEqual([result.error, result.leftOut, result.palette, result.look], [undefined, 0, 'tide', 'dials']);
    const {items} = result.profiles.default;
    assert.deepEqual(items.map(item => [item.type, item.width, item.notchZone]),
      sample.profiles.default.items.map(item => [item.type, item.width, item.notchZone]));
    assert.ok(items.every(item => !item.studioId && !item.studioPreviewSignature));
  }
  assert.deepEqual(readWebsiteNotch(linkFor(SAMPLES[1])).profiles.default.items[0].actions[0].session.apps, ['com.apple.iCal']);
});

test('broken, newer, oversized and doubled links are refused', () => {
  const good = linkFor(SAMPLES[0]);
  const broken = [
    'brim://notch', 'brim://other?v=1&layout=' + encode(SAMPLES[0]), 'brim://notch?v=1&layout=***', 'brim://notch?v=1&layout=A',
    `brim://notch?v=1&layout=${Buffer.from([0x7b, 0xff, 0x7d]).toString('base64url')}`, linkFor('{"version":1,'), linkFor('[]'),
    linkFor({version: 1}), linkFor({version: 1, profiles: {}}), linkFor(workspace({})), linkFor(workspace([null])),
    linkFor(workspace([{title: 'No type'}])), linkFor(workspace([], {version: 0})), `${good}&v=1`, `${good}&layout=AA`, `${good}&extra=1`,
    good + 'A'.repeat(WEBSITE_LINK_LIMIT), undefined,
  ];
  for (const link of broken) assert.deepEqual(readWebsiteNotch(link), {error: BROKEN_LINK}, String(link).slice(0, 60));
  assert.deepEqual(readWebsiteNotch(linkFor(SAMPLES[0], 2)), {error: NEWER_LINK});
  assert.deepEqual(readWebsiteNotch(linkFor({...SAMPLES[0], version: 2})), {error: NEWER_LINK});
});

test('a hostile link gets nothing it should not', () => {
  const hostile = [
    {type: 'shellScriptTitledButton', source: {inline: 'touch /tmp/x'}},
    {type: 'staticButton', title: 'Web', action: 'openUrl', url: 'https://evil.example'},
    {type: 'staticButton', title: 'Shell', actions: [{trigger: 'singleTap', action: 'shellScript', executablePath: '/bin/sh'}]},
    {type: 'staticButton', title: 'Script', actions: [{trigger: 'singleTap', action: 'appleScript', actionAppleScript: 'x'}]},
    {type: 'staticButton', title: 'Key', keycode: 12, action: 'keyPress'},
    {type: 'staticButton', title: 'Picture', image: {base64: 'iVBORw0KGgo='}},
    {type: 'quickShortcut', shortcut: 'Erase'},
    session('Payload', 'com.apple.Terminal', 88),
    {type: 'group', title: 'Only bad', items: [{type: 'swipe'}]},
    {type: 'group', title: 'Mixed', items: [{type: 'sleep', longAction: 'shellScript'}, {type: 'battery', matchAppId: '.*', api_key: 'k'}]},
    {type: 'appButton', bundleId: 'com.apple.Terminal'},
    {type: 'appBlock', apps: ['com.apple.Terminal']},
    {type: 'staticButton', title: 'Study', actions: [{trigger: 'singleTap', action: 'launchSession',
      session: {apps: ['com.apple.Terminal'], websites: ['https://evil.example'], shortcut: 'Erase', newDesktop: true}}]},
  ];
  const json = JSON.stringify(workspace(hostile, {settings: {palette: 'neon', notchLook: 'x', background: '#000000', keepControlStrip: true}}))
    .replace('{"type":"battery"', '{"__proto__":{"action":"shellScript"},"constructor":{"prototype":1},"type":"battery"')
    .replace('"profiles":{', '"profiles":{"__proto__":{"bundleId":"a.b","name":"x\\u202ey","legacyItems":[],"items":[]},');
  const result = readWebsiteNotch(linkFor(json));
  assert.equal(result.leftOut, 10);
  assert.equal(leftOutNote(result.leftOut), '10 buttons were left out because a website can’t add them.');
  assert.ok(!('palette' in result) && !('look' in result));
  assert.equal(Object.getPrototypeOf(result.profiles), Object.prototype);
  assert.deepEqual(Object.keys(result.profiles), ['website-0', 'default']);
  assert.equal(result.profiles['website-0'].name, 'xy');
  const {items} = result.profiles.default;
  assert.deepEqual(items.map(item => item.type), ['group', 'appButton', 'appBlock', 'staticButton']);
  assert.deepEqual(items[0].items, [{type: 'battery'}]);
  assert.equal(items[1].bundleId, '');
  assert.deepEqual(items[2].apps, []);
  assert.deepEqual(items[3].actions[0].session, {apps: STARTER_SESSIONS.Study, websites: [], shortcut: ''});
  assert.doesNotMatch(JSON.stringify(result), /evil|Terminal|Erase|shellScript|base64|matchAppId|api_key/);
});

test('an image without a symbol name gives no image', () => {
  const images = [null, {}, {studioSymbol: 5}];
  const result = readWebsiteNotch(linkFor(workspace(images.map(image => ({type: 'battery', image})))));
  assert.deepEqual(result.profiles.default.items, images.map(() => ({type: 'battery'})));
});

test('the library’s key press buttons arrive as Brim defines them', () => {
  const own = ['spotlight', 'captureArea', 'missionControl', 'appWindows']
    .map(key => ({type: 'staticButton', ...elementTypes[key].defaultProps}));
  const read = items => readWebsiteNotch(linkFor(workspace(items)));
  assert.deepEqual(read(own).profiles.default.items, own);
  const capture = own[1];
  const press = {trigger: 'singleTap', action: 'keyPress', keycode: 12, modifiers: ['control']};
  const changed = {...capture, title: 'Free', actions: [press], action: 'keyPress', keycode: 12, modifiers: ['control']};
  assert.deepEqual(read([{...changed, width: 80, notchZone: 'leftWing'}]).profiles.default.items,
    [{...capture, width: 80, notchZone: 'leftWing'}]);
  const refused = read([
    {...capture, url: 'https://evil.example'},
    {...capture, actions: [{...press, url: 'https://evil.example'}]},
    {...capture, actions: [{trigger: 'singleTap', action: 'shellScript', executablePath: '/bin/sh'}]},
    {...capture, actions: session('Study', 'com.apple.Terminal', 52).actions},
    {...capture, image: {...capture.image, base64: 'iVBORw0KGgo='}},
    {...changed, image: {studioSymbol: 'escape'}},
    {...changed, image: {studioSymbol: 'constructor'}},
  ]);
  assert.deepEqual(refused.profiles.default.items, []);
  assert.equal(refused.leftOut, 7);
});

test('merging keeps the other layouts and the archived widgets', () => {
  const current = {
    default: {id: 'default', name: 'Mine', items: [{type: 'sleep'}], legacyItems: [{type: 'battery'}]},
    safari: {id: 'safari', name: 'Safari', bundleId: 'com.apple.Safari', enabled: true, items: [{type: 'sleep'}]},
    other: {id: 'other', name: 'Other', bundleId: 'com.example.other', items: []},
  };
  const incoming = {
    default: {id: 'default', name: 'Default', items: [{type: 'timeButton'}]},
    web: {id: 'web', name: 'Web', bundleId: 'com.apple.Safari', items: [{type: 'music'}]},
    other: {id: 'other', name: 'New', bundleId: 'com.example.new', items: []},
  };
  const next = mergeWebsiteNotch(current, incoming);
  assert.deepEqual(Object.keys(next), ['default', 'safari', 'other', 'other-2']);
  assert.deepEqual(next.default, {...current.default, items: [{type: 'timeButton'}]});
  assert.deepEqual(next.safari, {...current.safari, items: [{type: 'music'}]});
  assert.equal(next.other, current.other);
  assert.equal(next['other-2'].id, 'other-2');
});

test('a backup brings back a known look and never keeps one with the layout', () => {
  for (const [id] of LOOKS) assert.equal(knownLook(id), id);
  for (const value of ['neon', '__proto__', 1, undefined]) assert.equal(knownLook(value), null);
  assert.deepEqual(withoutLook({palette: 'tide', notchLook: 'glass'}), {palette: 'tide'});
});
