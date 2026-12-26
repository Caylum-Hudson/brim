import test from 'node:test';
import assert from 'node:assert/strict';
import {normalizeSession,normalizeSessionItems,sessionButton,sessionError, websiteAddress} from './launchSession.js';
import {generateJSON,parseJSON,duplicateControl} from './jsonGenerator.js';
import {workspaceImportError} from './workspaceValidation.js';

const sample = {apps:['com.apple.Safari','org.mozilla.firefox'],websites:['https://learn.canterbury.ac.nz','https://www.youtube.com/watch?v=abc&list=xyz'],shortcut:'Study time'};
test('sessions survive export, reload and duplication independently',()=>{
  const item = {type:'staticButton',...sessionButton('Study')};
  item.actions[0].session = sample;
  const saved = generateJSON([item]);
  const restored = parseJSON(saved).items[0];
  const copy = duplicateControl(restored);
  copy.actions[0].session.apps.pop();
  assert.deepEqual(restored.actions[0].session,sample);
  assert.equal(workspaceImportError({version:1,profiles:{default:{items:JSON.parse(saved)}}}),null);
});
test('a session may run only a shortcut, only apps or only websites',()=>{
  const empty = sessionButton('Work').actions[0].session;
  assert.ok(sessionError(empty));
  for (const key of Object.keys(sample)) assert.equal(sessionError({...empty,[key]:sample[key]}),null);
});
test('session imports reject unsafe destinations and oversized batches inside submenus',()=>{
  const item = {type:'staticButton',...sessionButton('Work')};
  const workspace = {version:1,profiles:{default:{items:[{type:'group',items:[item]}]}}};
  for (const patch of [{apps:['/tmp/App']},{apps:['a','a']},{websites:['javascript:alert(1)']},
    {websites:['https://user:pass@example.org']},{websites:['file:///tmp/a']},{websites:['shortcuts://run-shortcut']},
    {shortcut:'--help'},{shortcut:'Test\nname'},{apps:Array.from({length:13},(_,i)=>'app.'+i)},
    {websites:Array.from({length:21},(_,i)=>'https://example.org/'+i)},{extra:1}]) {
    item.actions[0].session = {...sample,...patch};
    assert.ok(workspaceImportError(workspace));
  }
});

test('new Desktop is optional, can run alone and requires an explicit boolean',()=>{
  const session = sessionButton('Desktop').actions[0].session;
  assert.equal(sessionError({...session,newDesktop:true}),null);
  assert.ok(sessionError({...session,newDesktop:false}));
  assert.ok(sessionError({...sample,newDesktop:'true'}));
  assert.ok(sessionError({...sample,newDesktop:null}));
  assert.equal(sessionError(sample),null);
});

test('sessionError enforces exact app, website, bundle ID, URL and shortcut boundaries',()=>{
  const empty = sessionButton('Bounds').actions[0].session;

  // Exact maximum counts: 12 apps and 20 websites succeed; 13 and 21 fail.
  const maxApps = Array.from({length:12},(_,i)=>'com.example.app'+i);
  const maxSites = Array.from({length:20},(_,i)=>'https://example.org/p/'+i);
  assert.equal(sessionError({...empty,apps:maxApps,websites:maxSites}),null);
  assert.ok(sessionError({...empty,apps:[...maxApps,'com.example.extra']}));
  assert.ok(sessionError({...empty,websites:[...maxSites,'https://example.org/p/extra']}));

  // Bundle ID length: 255 passes, 256 fails.
  assert.equal(sessionError({...empty,apps:['a'.repeat(255)]}),null);
  assert.ok(sessionError({...empty,apps:['a'.repeat(256)]}));

  // URL UTF-8 byte length: 2048 passes, 2049 fails (including multi-byte UTF-8).
  const prefix = 'https://example.org/';
  const exactAsciiUrl = prefix + 'a'.repeat(2048 - prefix.length);
  assert.equal(sessionError({...empty,websites:[exactAsciiUrl]}),null);
  assert.ok(sessionError({...empty,websites:[exactAsciiUrl + 'a']}));
  // 2-byte UTF-8 char 'é' (0xC3 0xA9): 2047 ASCII + 1 'é' = 2049 UTF-8 bytes even though length is 2048.
  const overUtf8Url = prefix + 'a'.repeat(2047 - prefix.length) + 'é';
  assert.equal(overUtf8Url.length, 2048);
  assert.ok(sessionError({...empty,websites:[overUtf8Url]}));
  const exactUtf8Url = prefix + 'a'.repeat(2046 - prefix.length) + 'é';
  assert.equal(sessionError({...empty,websites:[exactUtf8Url]}),null);

  // Shortcut scalar count & UTF-8 cap: 100 ASCII / 100 emoji / 50 base+combining (100 scalars) pass; 101 fails.
  assert.equal(sessionError({...empty,shortcut:'a'.repeat(100)}),null);
  assert.ok(sessionError({...empty,shortcut:'a'.repeat(101)}));
  assert.equal(sessionError({...empty,shortcut:'🎯'.repeat(100)}),null);
  assert.ok(sessionError({...empty,shortcut:'🎯'.repeat(101)}));
  assert.equal(sessionError({...empty,shortcut:'e\u0301'.repeat(50)}),null);
  assert.ok(sessionError({...empty,shortcut:'e\u0301'.repeat(50) + 'a'}));
});

test('sessionError validates URL schemes, userinfo, ports, duplicates, BiDi/BOM and malformed inputs',()=>{
  const empty = sessionButton('Edge').actions[0].session;

  // Valid schemes, ports, and @ outside authority (path/query/fragment).
  for (const okUrl of [
    'http://example.org',
    'HTTPS://EXAMPLE.ORG/Path',
    'https://example.org:1/ok',
    'https://example.org:65535/ok',
    'https://www.youtube.com/@channel',
    'https://example.org/?email=a@b.com#ref@1',
  ]) {
    assert.equal(sessionError({...empty,websites:[okUrl]}),null, `expected valid URL: ${okUrl}`);
  }

  // Invalid URLs: empty userinfo, ports out of range, backslash, whitespace, BiDi/BOM, duplicates.
  for (const badUrl of [
    'https://@example.com',
    'https://:@example.com',
    'https://user@example.com',
    'https://example.com:0',
    'https://example.com:65536',
    'https://example.com\\path',
    'https://example.com/with space',
    'https://example.com/tab\there',
    'https://example.com/\u202Eevil',
    'https://example.com/\uFEFFbom',
    'https://[invalid]',
    'http:///missing-host',
  ]) {
    assert.ok(sessionError({...empty,websites:[badUrl]}), `expected invalid URL: ${badUrl}`);
  }
  assert.ok(sessionError({...empty,websites:['https://example.org','https://example.org']}));

  // Shortcut unsafe characters: leading/trailing whitespace, BOM, BiDi, line separators.
  for (const badShortcut of [
    ' Study',
    'Study ',
    '\uFEFFStudy',
    'Study\uFEFF',
    'Study\u202Etime',
    'Study\u200Etime',
    'Study\u2066time',
    'Study\u2028time',
    'Study\u2029time',
    'Study\rtime',
  ]) {
    assert.ok(sessionError({...empty,shortcut:badShortcut}), `expected invalid shortcut: ${JSON.stringify(badShortcut)}`);
  }

  // Malformed top-level inputs.
  for (const badInput of [null, undefined, [], 'session', 42, {apps:'bad',websites:[],shortcut:''}]) {
    assert.ok(sessionError(badInput), `expected invalid input: ${JSON.stringify(badInput)}`);
  }
});

test('normalizeSession and normalizeSessionItems tidy whitespace, blank titles and unchecked newDesktop',()=>{
  const cleaned = normalizeSession({
    apps:['com.apple.Safari'],
    websites:['  https://example.org  ','','   ','https://example.com\r'],
    shortcut:'  Study time  ',
    newDesktop:false,
  });
  assert.deepEqual(cleaned,{
    apps:['com.apple.Safari'],
    websites:['https://example.org','https://example.com'],
    shortcut:'Study time',
  });
  assert.equal('newDesktop' in cleaned, false);

  const items = [{
    type:'group',
    items:[{
      type:'staticButton',
      title:'   ',
      actions:[{trigger:'singleTap',action:'launchSession',session:{apps:['com.apple.Safari'],websites:['https://example.org',''],shortcut:' Focus ',newDesktop:false}}],
    }],
  }];
  const normalized = normalizeSessionItems(items);
  const child = normalized[0].items[0];
  assert.equal(child.title,'Session');
  assert.deepEqual(child.actions[0].session,{apps:['com.apple.Safari'],websites:['https://example.org'],shortcut:'Focus'});
  assert.equal(workspaceImportError({version:1,profiles:{default:{items:normalized}}}),null);
});

test('a website typed without https:// still counts',()=>{
  for (const [typed,saved] of [['www.apple.com','https://www.apple.com'],[' apple.com/nz?a=1 ','https://apple.com/nz?a=1'],
    ['docs.example.org:8080','https://docs.example.org:8080'],['http://apple.com','http://apple.com'],['https://apple.com','https://apple.com']]) {
    assert.equal(websiteAddress(typed),saved);
    assert.equal(sessionError(normalizeSession({apps:[],websites:[typed],shortcut:''})),null);
  }
  for (const typed of ['javascript:alert(1)','file:///tmp/a','user@example.com','user:pass@example.org','apple','not a site.com','']) {
    assert.equal(websiteAddress(typed),typed);
  }
});
