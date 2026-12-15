import test from 'node:test';
import assert from 'node:assert/strict';
import {appReducer,initialState,validGroupPath} from './appReducer.js';

test('nested group updates and removals undo, and stale navigation stops at a real parent', () => {
  const items = [{id:'outer',type:'group',items:[{id:'inner',type:'group',items:[]}]}];
  const payload = {groupId:'outer', itemId:'inner', updates:{title:'Updated'}};
  const updated = appReducer({...initialState,items},{type:'UPDATE_GROUP_ITEM',payload});
  const removed = appReducer(updated,{type:'REMOVE_ITEM_FROM_GROUP',payload});
  assert.deepEqual(validGroupPath(removed.items,['outer','inner']),['outer']);
  assert.equal(appReducer(removed,{type:'UNDO'}).items[0].items[0].title,'Updated');
  assert.equal(appReducer(removed,{type:'REMOVE_ITEM_FROM_GROUP',payload}),removed);
});

test('undo history is bounded and app creation copies the latest default edits', () => {
  let state = initialState;
  for(let n=0;n<110;n++) state = appReducer(state,{type:'UPDATE_ITEM',payload:{id:state.items[0].id,updates:{title:String(n)}}});
  assert.equal(state.history.past.length,100);
  const payload = {id:'app',name:'Example',bundleId:'example.app'};
  state = appReducer(state,{type:'ADD_PROFILE',payload});
  assert.equal(state.items[0].title,'109');
  assert.notEqual(state.items,state.profiles.default.items);
  state = appReducer(state,{type:'ADD_PROFILE',payload:{...payload,id:'other'}});
  assert.equal(state.profileId,'app');
  assert.equal(state.profiles.other,undefined);
});

test('removing an unselected item preserves selection, undo reconciles selection, and ADD_PROFILE re-enables disabled profiles', () => {
  const items = [{id:'a',type:'play'},{id:'b',type:'next'}];
  let state = {...initialState, items, selectedItemId:'a'};
  state = appReducer(state, {type:'REMOVE_ITEM', payload:'b'});
  assert.equal(state.selectedItemId, 'a');
  const added = appReducer(state, {type:'ADD_ITEM', payload:{item:{id:'c',type:'mute'}}});
  assert.equal(added.selectedItemId, 'c');
  const undone = appReducer(added, {type:'UNDO'});
  assert.equal(undone.selectedItemId, null);

  const disabled = {
    ...initialState,
    profiles: {
      ...initialState.profiles,
      safari: {id:'safari', name:'Safari', bundleId:' com.apple.Safari ', enabled:false, items:[]},
    },
  };
  const reactivated = appReducer(disabled, {type:'ADD_PROFILE', payload:{id:'new', name:'Safari', bundleId:'com.apple.Safari'}});
  assert.equal(reactivated.profileId, 'safari');
  assert.equal(reactivated.profiles.safari.enabled, true);
  assert.equal(reactivated.profiles.safari.bundleId, 'com.apple.Safari');
});
