import test from 'node:test';
import assert from 'node:assert/strict';
import {valid,button} from './customWidgets.js';

test('shortcut validation rejects duplicate modifiers and measures the trimmed name', () => {
  const widget = {name:'  Copy  ',key:'C',mods:['command']};
  assert.equal(valid({...widget,mods:['command','command']}),false);
  assert.equal(valid({...widget,name:'   '}),false);
  assert.deepEqual(button(widget),button({...widget,name:'Copy'}));
});
