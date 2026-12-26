import test from 'node:test';
import assert from 'node:assert/strict';
import {applySavedCities} from './savedCities.js';
import {appReducer, initialState} from '../context/appReducer.js';

const weather = (id, city) => ({id, type:'weather', ...(city ? {city} : {})});
const change = (index, previous, city, profile='default') => ({profile, index, previous, city});

test('a city chosen on the notch reaches the right widget, submenus included', () => {
  const items = [weather('a'), {id:'g', type:'group', items:[weather('b')]}, weather('c')];
  const next = applySavedCities(items, 'default', [change(1, '', 'Auckland')]);
  assert.equal(next[1].items[0].city, 'Auckland');
  assert.equal(next[0], items[0]);
  assert.equal(next[2], items[2]);
  assert.equal(applySavedCities(items, 'safari', [change(1, '', 'Auckland')]), items);
});

test('a city the editor changed itself is left alone, and later changes follow earlier ones', () => {
  const edited = [weather('a', 'Nelson')];
  assert.equal(applySavedCities(edited, 'default', [change(0, '', 'Auckland')]), edited);
  const chained = applySavedCities([weather('a')], 'default', [change(0, '', 'Auckland'), change(0, 'Auckland', '')]);
  assert.equal('city' in chained[0], false);
});

test('the editor keeps a saved city through undo and does not count it as an edit', () => {
  const start = {...initialState, items:[weather('a')], profiles:{default:{id:'default', items:[weather('a')]}}};
  const edited = appReducer(start, {type:'ADD_ITEM', payload:{item:{id:'b', type:'play'}}});
  const saved = appReducer({...edited, isDirty:false}, {type:'SAVED_CITIES', payload:[change(0, '', 'Auckland')]});
  assert.equal(saved.items[0].city, 'Auckland');
  assert.equal(saved.profiles.default.items[0].city, 'Auckland');
  assert.equal(saved.isDirty, false);
  assert.equal(saved.history.past.length, 1);
  assert.equal(appReducer(saved, {type:'UNDO'}).items[0].city, 'Auckland');
});
