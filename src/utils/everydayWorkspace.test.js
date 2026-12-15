import test from 'node:test';
import assert from 'node:assert/strict';
import { everydayProfiles } from './everydayWorkspace.js';
import { generateJSON } from './jsonGenerator.js';
import { restoreWorkspaceProfiles } from './workspaceValidation.js';
import { createElement } from '../data/elementDefinitions.js';
import { normalizeControlPackPreferences } from '../data/controlPacks.js';
import { getControlInfo } from '../data/controlCatalog.js';

test('hide specialist controls even inside groups and preserve the original and page layouts', () => {
  const items = [
    {type: 'dock'},
    {type: 'resolveTimelineJog'},
    {type: 'group', items: [
      {type: 'staticButton', matchAppId: '^com\\.blackmagic-design\\.DaVinciResolve$'},
      {type: 'staticButton', matchAppId: 'com.adobe.LightroomClassicCC7'},
      {type: 'lightroomDial'},
      {type: 'pomodoro'},
    ]},
  ];
  const pages = {edit: [{type: 'resolveTimelineJog'}]};
  const original = {default:{items:[{type:'play'}]}, video:{items, resolvePageLayouts:pages}};
  const result = everydayProfiles(original);
  assert.equal(result.default, original.default);
  assert.deepEqual(result.video.items, [{type:'dock'}, {type:'group', items:[{type:'pomodoro'}]}]);
  assert.equal(result.video.legacyItems, items);
  assert.equal(result.video.resolvePageLayouts, pages);
  assert.deepEqual(everydayProfiles(result), result);
});

test('pack preferences lose retired packs and favorites without losing everyday choices', () => {
  const prefs = normalizeControlPackPreferences({
    installed:['navigation','resolve-color'], hidden:['resolve-color','navigation'],
    favorites:['resolveTimelineJog','dock'], addedAt:{navigation:3,'resolve-color':6},
  });
  assert.deepEqual(prefs,{installed:['navigation'],hidden:['navigation'],favorites:['dock'],addedAt:{navigation:3}});
});

test('Mac shortcuts keep their icons and key presses across workspace backup and restore', () => {
  for (const [key, keycode, modifiers] of [
    ['spotlight',49,['command']], ['captureArea',21,['command','shift']],
    ['missionControl',126,['control']], ['appWindows',125,['control']],
  ]) {
    const items = JSON.parse(generateJSON([createElement(key)]));
    const [item] = restoreWorkspaceProfiles({version:1, profiles:{default:{items}}}).default.items;
    assert.equal(item.type,'staticButton');
    assert.equal(getControlInfo(item.type,item).key,key);
    assert.deepEqual(JSON.parse(generateJSON([item]))[0].actions,[{trigger:'singleTap',action:'keyPress',keycode,modifiers}]);
  }
});

test('clock and date preserve the native border default and explicit overrides', () => {
  for (const key of ['timeButton','dateButton']) {
    const item = createElement(key);
    for (const bordered of [undefined, false, true]) {
      const saved = JSON.parse(generateJSON([{...item, bordered}]))[0];
      assert.equal(saved.bordered, bordered);
    }
  }
});
