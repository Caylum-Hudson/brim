import test from 'node:test';
import assert from 'node:assert/strict';
import {needsSetup, widgetName} from './widgetSetup.js';

test('only widgets that do nothing until configured ask for setup', () => {
  for (const item of [
    {type:'appButton'}, {type:'appBlock',apps:[]}, {type:'quickShortcut',shortcut:' '}, {type:'group',items:[]},
    {type:'staticButton',actions:[{action:'launchSession',session:{}}]},
  ]) assert.equal(needsSetup(item), true, item.type);
  for (const item of [
    {type:'play'}, {type:'notchClipboard'}, {type:'appButton',bundleId:'com.apple.Safari'},
    {type:'quickShortcut',shortcut:'cmd+c'}, {type:'group',items:[{type:'play'}]},
  ]) assert.equal(needsSetup(item), false, item.type);
});

test('a widget is called by its custom title, else its library name', () => {
  assert.equal(widgetName({type:'notchFileShelf'}), 'File Shelf');
  assert.equal(widgetName({type:'notchFileShelf',title:'Uploads'}), 'Uploads');
  assert.equal(widgetName({type:'somethingNew'}), 'somethingNew');
});
