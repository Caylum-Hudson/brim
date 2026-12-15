import test from 'node:test';
import assert from 'node:assert/strict';
import {duplicateControl, generateJSON, parseJSON, validateJSON} from './jsonGenerator.js';
import {createElement} from '../data/elementDefinitions.js';

test('comments preserve the last bracket and quoted comment markers', () => {
  const result = parseJSON('[{"type":"staticButton","title":"Hi // /* */"}/*end*/]');
  assert.equal(result.error, null);
  assert.equal(result.items[0].title,'Hi // /* */');
  assert.equal(validateJSON('[null]').valid,false);
  assert.equal(validateJSON('[] /* unfinished').valid,false);
});

test('duplicating a positioned group replaces nested editor, runtime and action identities', () => {
  const original = {id:'a',type:'group',studioPosition:0,items:[
    {id:'b',type:'group',items:[{id:'c',type:'staticButton',studioId:'live',actions:[{id:'d',action:'keyPress'}]}]},
  ]};
  const copy = duplicateControl(original);
  const child = copy.items[0].items[0];
  const ids = [copy.id,copy.items[0].id,child.id,child.actions[0].id];
  assert.equal(new Set(ids).size,4);
  assert.ok(ids.every(id => id && !['a','b','c','d'].includes(id)));
  assert.equal(child.studioId,undefined);
  assert.equal(copy.studioPosition,undefined);
  assert.equal(original.items[0].items[0].actions[0].id,'d');
});

test('defaults are independent and default borders are omitted', () => {
  const a = createElement('spotlight');
  const b = createElement('spotlight');
  a.actions[0].modifiers.push('option');
  assert.deepEqual(b.actions[0].modifiers,['command']);
  assert.equal(JSON.parse(generateJSON([{...a,bordered:true}]))[0].bordered,undefined);
  const parsed = parseJSON(generateJSON([a,b]));
  assert.notEqual(parsed.items[0].actions[0].id,parsed.items[1].actions[0].id);
});
