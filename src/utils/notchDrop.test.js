import test from 'node:test';
import assert from 'node:assert/strict';
import {sessionButton} from './launchSession.js';
import {duplicateControl} from './jsonGenerator.js';
import {contentFitWidth, nextSpacedPosition} from './positionLayout.js';
import {notchBarGuide, notchPreviewItems, placeNotchDrop, wingSignature, wingOverflowMessage} from './notchDrop.js';
import {ActionTypes, appReducer, initialState} from '../context/appReducer.js';

const a = {id:'a',type:'staticButton',notchZone:'rightWing'};
const b = {...a,id:'b'};
const key = {id:'key',type:'staticButton',width:80};
const ids = list => list.map(item=>item.id);

test('wing slots work in both directions and on stale native layouts',()=>{
  const root = [a,key,b];
  const target = {zone:'rightWing',count:2,index:2,fraction:1};
  assert.deepEqual(ids(placeNotchDrop(root,a,target)),['key','b','a']);
  assert.deepEqual(ids(placeNotchDrop(root,b,{...target,index:0})),['b','a','key']);
  assert.deepEqual(ids(placeNotchDrop(root,key,{...target,count:1,fraction:.5})),['a','key','b']);
  assert.equal(placeNotchDrop(root,a,{...target,zone:'leftWing'}).at(-1).notchZone,'leftWing');
  assert.equal(a.notchZone,'rightWing');
});

test('automatic drops select the lane and insert before or after visible keys',()=>{
  const drop = fraction => placeNotchDrop([a,key],a,{zone:'bar',fraction});
  assert.equal(drop(.02)[1].align,'left');
  assert.equal(drop(.98)[1].align,'right');
  assert.deepEqual(ids(drop(.49)),['a','key']);
  assert.deepEqual(ids(drop(.51)),['key','a']);
  assert.equal(drop(.49)[0].notchZone,undefined);
});

test('precise drops center on the cursor, avoid collisions and reject a full bar',()=>{
  const first = {...key,studioPosition:0,width:100};
  const drop = fraction => placeNotchDrop([first],{...key,id:'two'},{zone:'bar',fraction}).at(-1);
  assert.equal(drop(.5).studioPosition,503);
  assert.equal(drop(.04).studioPosition,100);
  assert.equal(placeNotchDrop([{...first,width:1085}],a,{zone:'bar',fraction:.1}),null);
  const wing = placeNotchDrop([first],first,{zone:'leftWing',fraction:1})[0];
  assert.equal(wing.studioPosition,undefined);
});

test('unconfigured sessions render as inert buttons in a temporary preview only',()=>{
  const study = {...key,...sessionButton('Study')};
  assert.deepEqual(notchPreviewItems([study])[0].actions,[]);
  assert.equal(study.actions.length,1);
  study.actions[0].session.websites.push('https://example.org');
  assert.deepEqual(notchPreviewItems([study]),[study]);
});

test('the highlighted intervals reflect configured spacing and available room',()=>{
  const bar = [{...key,studioPosition:0,studioGap:12},{...key,id:'other',studioPosition:180}];
  const {lanes} = notchBarGuide(bar,{...key,id:'new'});
  assert.deepEqual(lanes,[[272/1085,1]]);
  assert.equal(placeNotchDrop(bar,{...key,id:'new'},{zone:'bar',fraction:.08}).at(-1).studioPosition,272);
});

test('overflow state follows the wings across unrelated edits',()=>{
  assert.equal(wingSignature([a,key]),wingSignature([a,{...key,width:140}]));
  assert.notEqual(wingSignature([a,key]),wingSignature([{...a,width:140},key]));
  assert.notEqual(wingSignature([a,b]),wingSignature([b,a]));
  assert.equal(wingOverflowMessage([]),null);
  assert.match(wingOverflowMessage(['right']),/right wing/);
});

test('direct notch duplicate and moveZone preserve wing rules and scale precise widths',()=>{
  const picker = {id:'cp1',type:'notchColorPicker',width:84,notchZone:'leftWing'};
  const convert = {id:'cv1',type:'notchConvert',width:92,studioPosition:0,studioGap:8};
  const copy = duplicateControl(picker);
  assert.equal(copy.type,'notchColorPicker');
  assert.ok(copy.id && copy.id !== picker.id);
  assert.equal(copy.notchZone,'leftWing');

  const toRight = placeNotchDrop([picker,convert],picker,{zone:'rightWing',fraction:1});
  assert.equal(toRight.find(item=>item.id==='cp1').notchZone,'rightWing');
  assert.equal(toRight.find(item=>item.id==='cp1').studioPosition,undefined);

  const toWing = placeNotchDrop([convert],convert,{zone:'leftWing',fraction:1});
  assert.equal(toWing[0].notchZone,'leftWing');
  assert.equal(toWing[0].studioPosition,undefined);
  assert.equal(toWing[0].studioGap,undefined);

  const backToBar = placeNotchDrop([picker],picker,{zone:'bar',fraction:0.5});
  assert.equal(backToBar[0].notchZone,undefined);

  const scaledWidth = Math.ceil(contentFitWidth(convert) / 0.5);
  assert.equal(nextSpacedPosition([convert],scaledWidth,8,{contentScale:0.5}),192);
  const tightBar = [{...convert,studioPosition:0,width:900}];
  assert.equal(nextSpacedPosition(tightBar,contentFitWidth(convert),8,{contentScale:1}),908);
  assert.equal(nextSpacedPosition(tightBar,scaledWidth,8,{contentScale:0.5}),null);
});

test('live-notch duplicate clears editor modal selection and profile switch clears undo history',()=>{
  const source = {id:'btn1',type:'staticButton',title:'Focus',width:80,notchZone:'leftWing'};
  const base = {
    ...initialState,
    profiles: {
      default: {id:'default', name:'Default', enabled:true, items:[source]},
      other: {id:'other', name:'Other', enabled:true, items:[]},
    },
    items: [source],
    selectedItemId: null,
  };
  const copy = duplicateControl(source);
  const afterAdd = appReducer(base, {type:ActionTypes.ADD_ITEM, payload:{item:copy, parentId:null}});
  assert.equal(afterAdd.selectedItemId, copy.id);
  const afterDeselect = appReducer(afterAdd, {type:ActionTypes.DESELECT_ITEM});
  assert.equal(afterDeselect.selectedItemId, null);
  assert.equal(afterDeselect.items.length, 2);

  const afterRemove = appReducer(afterDeselect, {type:ActionTypes.REMOVE_ITEM, payload:copy.id});
  assert.ok(afterRemove.history.past.length > 0);
  const afterSwitch = appReducer(afterRemove, {type:'PROFILE_SWITCH', payload:'other'});
  assert.equal(afterSwitch.history.past.length, 0);
  assert.equal(afterSwitch.selectedItemId, null);
});
