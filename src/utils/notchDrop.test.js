import test from 'node:test';
import assert from 'node:assert/strict';
import {sessionButton} from './launchSession.js';
import {duplicateControl, generateJSON} from './jsonGenerator.js';
import {contentFitWidth, nextSpacedPosition} from './positionLayout.js';
import {barOrder, groupLastWidgets, notchBarGuide, notchZones, placeInRow, notchPreviewItems, placeNotchDrop, wingOverflowMessage} from './notchDrop.js';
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

test('the overflow message names the side that is too full',()=>{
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

test('the notch places widgets by order, whatever the row looked like before',()=>{
  const left = {id:'l',type:'staticButton',width:80,align:'left'};
  const right = {id:'r',type:'staticButton',width:80,align:'right'};
  const added = {id:'n',type:'staticButton',width:80,align:'center'};
  const order = list => ids(barOrder(list.filter(item=>!item.notchZone)));
  assert.deepEqual(order(placeNotchDrop([left,a,right],added,{zone:'bar',index:1,count:2,fraction:.5})),['l','n','r']);
  assert.deepEqual(order(placeNotchDrop([left,right],added,{zone:'bar',beforeId:'l'})),['n','l','r']);
  assert.deepEqual(order(placeNotchDrop([left,right],left,{zone:'bar',beforeId:null})),['r','l']);
  assert.equal(placeNotchDrop([left,a,right],added,{zone:'bar',beforeId:null}).filter(item=>item.notchZone).length,1);
  assert.deepEqual(ids(placeNotchDrop([a,b,key],key,{zone:'rightWing',beforeId:'b'})),['a','key','b']);
});

test('a hand-placed row keeps its positions when there is room and spreads out when there is not',()=>{
  const at = (id,studioPosition,width=80) => ({id,type:'staticButton',width,studioPosition});
  const roomy = placeInRow([at('x',0),at('y',400)],{id:'n',type:'staticButton',width:80},at('y'));
  assert.deepEqual(roomy.map(item=>[item.id,item.studioPosition]),[['x',0],['y',400],['n',84]]);
  const tight = placeInRow([at('x',0),at('y',84)],{id:'n',type:'staticButton',width:80},at('y'));
  assert.deepEqual(ids(barOrder(tight)),['x','n','y']);
  const full = placeInRow([at('x',0,600),at('y',600,480)],{id:'n',type:'staticButton',width:300},at('y'));
  assert.deepEqual(ids(barOrder(full)),['x','n','y']);
  assert.ok(full.every(item=>item.studioPosition>=0 && item.studioPosition<=1085));
});

test('the setup name and the clock are counted with the rest of their piece', () => {
  const profile = {id: 'p', type: 'notchProfile', notchZone: 'leftWing'};
  const pin = {id: 'pin', type: 'notchPin', notchZone: 'leftWing'};
  const clock = {id: 'c', type: 'timeButton', notchZone: 'rightWing'};
  const shelf = {id: 's', type: 'notchFileShelf', notchZone: 'rightWing'};
  const zones = notchZones([profile, pin, clock, shelf]);
  assert.deepEqual(zones.leftWing.map(item => item.id), ['p', 'pin']);
  assert.deepEqual(zones.rightWing.map(item => item.id), ['c', 's']);
  // The Mac reports a place among the widgets it draws in the piece.
  const next = placeNotchDrop([profile, pin, clock, shelf], {id: 'n', type: 'notchMirror'}, {zone: 'leftWing', index: 1, count: 2, fraction: 0});
  assert.deepEqual(next.filter(item => item.notchZone === 'leftWing').map(item => item.id), ['p', 'n', 'pin']);
});

test('a small widget held in the middle keeps a place to itself until it is stacked again', () => {
  const [note, convert, city] = ['note', 'convert', 'city'].map(id => ({id, type: 'staticButton', title: id, align: 'center'}));
  const drop = (root, id, target) => placeNotchDrop(root, root.find(item => item.id === id), {zone: 'bar', ...target});
  const tall = drop([note, convert, city], 'city', {beforeId: 'note', tall: true});
  assert.deepEqual(ids(tall), ['city', 'note', 'convert']);
  assert.equal(tall[0].notchTall, true);
  // It is what the Mac is sent and what is saved.
  assert.equal(JSON.parse(generateJSON(tall))[0].notchTall, true);
  // A move that says nothing about height, as from the keyboard, leaves it alone.
  assert.equal(drop(tall, 'city', {beforeId: 'convert'})[1].notchTall, true);
  assert.equal(drop(tall, 'city', {beforeId: 'note', tall: false}).some(item => 'notchTall' in item), false);
  // Stacking another widget onto it gives up its place.
  const paired = drop(tall, 'convert', {beforeId: 'city', tall: false, pairId: 'city'});
  assert.deepEqual(ids(paired), ['convert', 'city', 'note']);
  assert.equal(paired.some(item => 'notchTall' in item), false);
  assert.equal(tall[0].notchTall, true);
  const side = placeNotchDrop(tall, tall[0], {zone: 'leftWing', beforeId: null, tall: true});
  assert.equal(side.find(item => item.id === 'city').notchTall, true);
});

test('a crowded row tucks its last widgets into one group and keeps the clock out', () => {
  const row = ['a', 'b', 'c', 'd'].map(id => ({id, type: 'staticButton', align: 'left', width: 60}));
  row.push({id: 'time', type: 'timeButton', align: 'right', width: 60});
  const {row: next, group} = groupLastWidgets(row, 2, items => ({id: 'g', type: 'group', align: 'center', items}));
  assert.deepEqual(group.items.map(item => item.id), ['c', 'd']);
  assert.deepEqual(barOrder(next).map(item => item.id), ['a', 'b', 'g', 'time']);
  assert.equal(groupLastWidgets(row.slice(-1), 2, items => ({id: 'g', type: 'group', items})), null);
});
