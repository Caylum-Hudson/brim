import test from 'node:test';
import assert from 'node:assert/strict';
import {appReducer,initialState,validGroupPath} from './appReducer.js';
import {workspaceImportError} from '../utils/workspaceValidation.js';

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

test('a widget can be added without opening its settings', () => {
  const state = {...initialState, selectedItemId:'a', items:[{id:'a',type:'play'}]};
  const item = {id:'b',type:'next'};
  assert.equal(appReducer(state,{type:'ADD_ITEM',payload:{item}}).selectedItemId,'b');
  const quiet = appReducer(state,{type:'ADD_ITEM',payload:{item,select:false}});
  assert.equal(quiet.selectedItemId,null);
  assert.deepEqual(appReducer(quiet,{type:'UNDO'}).items,state.items);
});

test('a side widget moved into a group drops its side and can be saved, and undo puts it back', () => {
  const items = [{id:'clock',type:'timeButton',notchZone:'rightWing',studioPosition:40,studioGap:8},{id:'box',type:'group',title:'Box',items:[]}];
  const moved = appReducer({...initialState,items},{type:'MOVE_ITEM',payload:{id:'clock',target:'box'}});
  assert.deepEqual(moved.items[0].items,[{id:'clock',type:'timeButton'}]);
  assert.equal(workspaceImportError({version:1,profiles:{default:{id:'default',name:'Default',items:moved.items}}}),null);
  assert.equal(appReducer(moved,{type:'UNDO'}).items[0].notchZone,'rightWing');
});
