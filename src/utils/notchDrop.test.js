import test from 'node:test';
import assert from 'node:assert/strict';
import {sessionButton} from './launchSession.js';
import {notchBarGuide, notchPreviewItems, placeNotchDrop, wingSignature, wingOverflowMessage} from './notchDrop.js';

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
