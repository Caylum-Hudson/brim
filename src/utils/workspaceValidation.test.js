import test from 'node:test';
import assert from 'node:assert/strict';
import { restoreWorkspaceProfiles, workspaceImportError } from './workspaceValidation.js';
import { generateJSON, parseJSON } from './jsonGenerator.js';

test('automatic System Monitor width survives a saved workspace reload', () => {
  const monitor = {type:'systemMonitor',autoFitContent:true,width:null};
  const workspace = {version:1,profiles:{default:{items:[monitor]}}};
  assert.equal(workspaceImportError(workspace),null);
  monitor.width = false;
  assert.match(workspaceImportError(workspace),/width/);
});

const validWorkspace = () => ({
  version: 1,
  profiles: {
    default: { items: [{ type: 'staticButton', title: 'Default' }] },
    resolve: {
      bundleId: 'com.blackmagic-design.DaVinciResolve',
      enabled: true,
      items: [{ type: 'staticButton', title: 'Fallback' }],
      resolvePageLayouts: { edit: [{ type: 'staticButton', title: 'Edit' }] },
    },
  },
});

test('workspace import validates every profile and Resolve page before dispatch', () => {
  const workspace = validWorkspace();
  assert.equal(workspaceImportError(workspace), null);

  const brokenProfile = validWorkspace();
  brokenProfile.profiles.default.items = [{}];
  assert.match(workspaceImportError(brokenProfile), /Every control needs a type/);

  const brokenResolveLayout = validWorkspace();
  brokenResolveLayout.profiles.resolve.resolvePageLayouts.color = [{ type: 'group', items: [{}] }];
  assert.match(workspaceImportError(brokenResolveLayout), /Every control needs a type/);

  const malformedPages = validWorkspace();
  malformedPages.profiles.resolve.resolvePageLayouts = [];
  assert.match(workspaceImportError(malformedPages), /must be an object/);
});

test('enabled imported app profiles require a non-empty bundle identifier', () => {
  const missingBundle = validWorkspace();
  delete missingBundle.profiles.resolve.bundleId;
  assert.match(workspaceImportError(missingBundle), /needs a bundle identifier/);

  const disabledLegacy = validWorkspace();
  disabledLegacy.profiles.resolve.enabled = false;
  delete disabledLegacy.profiles.resolve.bundleId;
  assert.equal(workspaceImportError(disabledLegacy), null);
});

test('enabled imported app profiles cannot target the same bundle identifier', () => {
  const duplicate = validWorkspace();
  duplicate.profiles.safari = { ...duplicate.profiles.resolve, bundleId: 'com.apple.finder' };
  duplicate.profiles.resolve.bundleId = 'com.apple.finder';
  assert.match(workspaceImportError(duplicate), /cannot share bundle identifier/);
});

test('malformed restore is refused instead of yielding empty editor profiles', () => {
  const malformed = validWorkspace();
  malformed.profiles.resolve.items = [{}];
  assert.equal(restoreWorkspaceProfiles(malformed), null);
  assert.equal(restoreWorkspaceProfiles(validWorkspace()).default.items[0].type, 'staticButton');
});

test('workspace settings and nested colors cannot load remote resources', () => {
  const workspace = validWorkspace();
  workspace.settings = {image:'https://example.org/image.png'};
  assert.ok(workspaceImportError(workspace));
  workspace.settings.image = 'data:image/png;base64,AAAA';
  assert.equal(workspaceImportError(workspace),null);
  workspace.profiles.default.items = [{type:'group',items:[{type:'play',background:'url(https://example.org)'}]}];
  assert.ok(workspaceImportError(workspace));
});

test('reserved profile names and duplicate trimmed identifiers are rejected', () => {
  const workspace = validWorkspace();
  workspace.profiles.other = {...workspace.profiles.resolve,bundleId:' com.blackmagic-design.DaVinciResolve '};
  assert.ok(workspaceImportError(workspace));
  delete workspace.profiles.other;
  workspace.profiles.constructor = {items:[],enabled:false};
  assert.ok(workspaceImportError(workspace));
});

test('wrong-typed control, profile, image, and settings fields are rejected', () => {
  const cases = [
    w => { w.profiles.default.items = [{type:'staticButton', title:123}]; },
    w => { w.profiles.default.items = [{type:'timeButton', formatTemplate:123}]; },
    w => { w.profiles.default.items = [{type:'play', items:{}}]; },
    w => { w.profiles.default.items = [{type:'play', actions:'bad'}]; },
    w => { w.profiles.default.items = [{type:'staticButton', image:{filePath:'/etc/passwd'}}]; },
    w => { w.profiles.default.name = {bad:true}; },
    w => { w.settings = {previewScalePercent:'bad'}; },
    w => { w.settings = {accent:123}; },
    w => { w.settings = {keepControlStrip:'yes'}; },
    w => {
      let node = {type:'play'};
      for (let i = 0; i < 10; i++) node = {type:'group', items:[node]};
      w.profiles.default.items = [node];
    },
  ];
  for (const mutate of cases) {
    const workspace = validWorkspace();
    mutate(workspace);
    assert.ok(workspaceImportError(workspace), 'expected malformed workspace to be rejected');
  }
});

test('positions and sizes accept the bar edges and reject invalid values before import', () => {
  const workspace = validWorkspace();
  for (const item of [{width:1,studioPosition:0}, {width:1085,studioPosition:1085}]) {
    workspace.profiles.default.items = [{type:'play',...item}];
    assert.equal(workspaceImportError(workspace),null);
  }
  for (const item of [{width:0.5},{width:1086},{studioPosition:-1},{studioPosition:1085.1},
    {studioPosition:true},{studioPosition:Infinity},{background:null},{background:'fff'}]) {
    workspace.profiles.default.items = [{type:'group',items:[{type:'play',...item}]}];
    assert.ok(workspaceImportError(workspace));
  }
});

test('layout budgets include nested groups, inactive profiles and archived pages', () => {
  const leaf = {type:'play'};
  let nested = leaf;
  for (let i=0;i<8;i++) nested = {type:'group',items:[nested]};
  const workspace = {version:1,profiles:{default:{items:[nested]}}};
  assert.equal(workspaceImportError(workspace),null);
  workspace.profiles.default.items = [{type:'group',items:[nested]}];
  assert.match(workspaceImportError(workspace),/nesting/);
  const full = Array(256).fill(leaf);
  workspace.profiles.default.items = [{type:'group',items:full}];
  assert.match(workspaceImportError(workspace),/256/);
  workspace.profiles.default.items = full;
  for (let i=1;i<8;i++) workspace.profiles[i] = {enabled:false,items:full};
  assert.equal(workspaceImportError(workspace),null);
  workspace.profiles.default.resolvePageLayouts = {edit:[leaf]};
  assert.match(workspaceImportError(workspace),/2048/);
  delete workspace.profiles.default.resolvePageLayouts;
  workspace.profiles.default.legacyItems = [leaf];
  assert.match(workspaceImportError(workspace),/2048/);
});

test('staticButton requires title, groups require items array, and actions must be objects', () => {
  const cases = [
    [w => { w.profiles.default.items = [{type:'staticButton'}]; }, /Profile default:.*title/i],
    [w => { w.profiles.default.items = [{type:'group'}]; }, /Profile default:.*array/i],
    [w => { w.profiles.default.items = [{type:'group', items:null}]; }, /Profile default:.*array/i],
    [w => { w.profiles.default.items = [{type:'play', actions:[null]}]; }, /Profile default:.*object/i],
    [w => { w.profiles.default.items = [{type:'play', actions:['keyPress']}]; }, /Profile default:.*object/i],
    [w => { w.profiles.default.items = [{type:'play', actions:[[]]}]; }, /Profile default:.*object/i],
  ];
  for (const [mutate, pattern] of cases) {
    const workspace = validWorkspace();
    mutate(workspace);
    assert.match(workspaceImportError(workspace), pattern);
  }
});

test('launchSession action envelope and multi-profile error prefixes are enforced', () => {
  const validSession = {apps:['com.apple.Safari'], websites:[], shortcut:''};
  const makeSessionButton = (overrides = {}, actionOverrides = {}) => ({
    type: 'staticButton',
    title: 'Study',
    actions: [{trigger:'singleTap', action:'launchSession', session:validSession, ...actionOverrides}],
    ...overrides,
  });

  // Valid session works in default, app profiles, legacyItems, and resolvePageLayouts.
  const ok = validWorkspace();
  ok.profiles.default.items = [makeSessionButton()];
  ok.profiles.resolve.items = [makeSessionButton()];
  ok.profiles.default.legacyItems = [makeSessionButton()];
  ok.profiles.resolve.resolvePageLayouts.edit = [makeSessionButton()];
  assert.equal(workspaceImportError(ok), null);

  // Envelope violations.
  const badButtons = [
    makeSessionButton({type:'play'}),
    makeSessionButton({title:undefined}),
    makeSessionButton({}, {trigger:'doubleTap'}),
    makeSessionButton({}, {extra:true}),
    {
      type:'staticButton',
      title:'Study',
      actions:[
        {trigger:'singleTap', action:'launchSession', session:validSession},
        {trigger:'doubleTap', action:'openUrl', url:'https://example.org'},
      ],
    },
    makeSessionButton({action:'openUrl', url:'https://example.org'}),
    makeSessionButton({longAction:'keyPress', longKeycode:1}),
    makeSessionButton({modifiers:['command']}),
    makeSessionButton({longUrl:'https://example.org'}),
  ];
  for (const bad of badButtons) {
    const w = validWorkspace();
    w.profiles.default.items = [bad];
    assert.match(workspaceImportError(w), /^Profile default: /);
  }

  // Error prefix identifies app profile, archived layout, and Resolve page.
  const badSession = makeSessionButton({}, {session:{apps:[], websites:[], shortcut:''}});

  const inApp = validWorkspace();
  inApp.profiles.resolve.items = [badSession];
  assert.match(workspaceImportError(inApp), /^Profile resolve: /);

  const inLegacy = validWorkspace();
  inLegacy.profiles.default.legacyItems = [badSession];
  assert.match(workspaceImportError(inLegacy), /^Archived layout: /);

  const inResolvePage = validWorkspace();
  inResolvePage.profiles.resolve.resolvePageLayouts.edit = [badSession];
  assert.match(workspaceImportError(inResolvePage), /^Resolve edit layout in profile resolve: /);
});

test('appButton, appBlock, windowSnap, quickShortcut, and weather city validation matches native rules', () => {
  const ok = validWorkspace();
  ok.profiles.default.items = [
    {type:'appButton', bundleId:'com.apple.Safari', showLabel:true},
    {type:'appBlock', apps:['com.apple.Safari', 'com.apple.Notes'], autoResize:true},
    {type:'windowSnap', mode:'strip'},
    {type:'micMute'},
    {type:'audioOutput'},
    {type:'quickShortcut', shortcut:'Study Focus', title:'Focus'},
    {type:'weather', city:'Auckland', units:'metric'},
  ];
  assert.equal(workspaceImportError(ok), null);

  const invalidItems = [
    {type:'appButton', bundleId:'bad id with spaces'},
    {type:'appButton', bundleId:'com.apple.Safari', showLabel:'yes'},
    {type:'appBlock', apps:['com.apple.Safari', 'com.apple.Safari']},
    {type:'appBlock', apps:Array.from({length:13}, (_, i) => `com.example.app${i}`)},
    {type:'windowSnap', mode:'bogusMode'},
    {type:'quickShortcut', shortcut:'-leadingDash'},
    {type:'quickShortcut', shortcut:'Bad\u202EName'},
    {type:'weather', city:'A'.repeat(81)},
    {type:'weather', city:'Auckland\nInjected'},
  ];
  for (const bad of invalidItems) {
    const w = validWorkspace();
    w.profiles.default.items = [bad];
    assert.ok(workspaceImportError(w), `Expected validation error for ${JSON.stringify(bad)}`);
  }
});

test('notch wing placement validates top-level types, rejects invalid zones and nested children, and round-trips JSON', () => {
  const notchTypes = [
    'notchProfile',
    'notchPin',
    'notchFileShelf',
    'notchAirDrop',
    'notchScratchpad',
    'notchMirror',
    'notchClipboard',
    'notchMiniMedia',
    'notchRecentTray',
    'notchAppVolume',
    'notchKeepAwake',
    'notchRunawayAlert',
    'notchMeetingMode',
    'notchColorPicker',
    'notchConvert',
  ];

  const ok = validWorkspace();
  ok.profiles.default.items = notchTypes.map((type, index) => ({
    type,
    notchZone: index % 2 === 0 ? 'leftWing' : 'rightWing',
  }));
  assert.equal(workspaceImportError(ok), null);

  for (const invalidZone of ['center', 'top', '', null, 123, true]) {
    const w = validWorkspace();
    w.profiles.default.items = [{ type: 'notchPin', notchZone: invalidZone }];
    assert.match(workspaceImportError(w), /Unsupported notch zone/);
  }

  const nested = validWorkspace();
  nested.profiles.default.items = [
    { type: 'group', items: [{ type: 'play', notchZone: 'leftWing' }] },
  ];
  assert.match(
    workspaceImportError(nested),
    /Notch wing placement is only supported on top-level widgets\./,
  );

  const deepNested = validWorkspace();
  deepNested.profiles.default.items = [
    { type: 'group', items: [{ type: 'group', items: [{ type: 'notchMirror', notchZone: 'rightWing' }] }] },
  ];
  assert.match(
    workspaceImportError(deepNested),
    /Notch wing placement is only supported on top-level widgets\./,
  );

  // generateJSON / parseJSON round-trip preserves valid notchZone and strips invalid notchZone
  const sourceItems = [
    { id: '1', type: 'notchPin', notchZone: 'leftWing' },
    { id: '2', type: 'notchClipboard', notchZone: 'rightWing' },
    { id: '3', type: 'play', notchZone: 'invalidZone' },
  ];
  const serialized = generateJSON(sourceItems);
  const parsed = parseJSON(serialized);
  assert.equal(parsed.error, null);
  assert.equal(parsed.items[0].notchZone, 'leftWing');
  assert.equal(parsed.items[1].notchZone, 'rightWing');
  assert.equal('notchZone' in parsed.items[2], false);
});
