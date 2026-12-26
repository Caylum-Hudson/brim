import test, {beforeEach} from 'node:test';
import assert from 'node:assert/strict';
import {createGlassLink, storedGlass} from './glass.js';

let kept;
beforeEach(() => {
  kept = new Map();
  Object.defineProperty(globalThis, 'localStorage', {configurable: true, value: {
    getItem: key => kept.get(key) ?? null, setItem: (key, value) => kept.set(key, value), removeItem: key => kept.delete(key),
  }});
});
const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
function link(reply = amount => ({glassAmount: amount, systemGlassAmount: 0})) {
  const sent = [];
  let glass = {amount: storedGlass(), system: 0};
  const made = createGlassLink(async amount => { sent.push(amount); return reply(amount); },
    update => { glass = update(glass); }, assert.fail);
  return {...made, sent, glass: () => glass};
}

test('the old switch moves over once', () => {
  kept.set('studio-liquid-glass', 'off');
  assert.equal(storedGlass(), 1);
  assert.equal(kept.has('studio-liquid-glass'), false);
  assert.equal(storedGlass(), 1);
  kept = new Map([['studio-liquid-glass', 'on']]);
  assert.equal(storedGlass(), null);
  assert.equal(kept.size, 0);
});

test('without a Mac that knows the slider, the value stays here', () => {
  const app = link();
  app.adopt({success: true});
  app.choose(0.4);
  assert.equal(storedGlass(), 0.4);
  app.choose(null);
  assert.equal(storedGlass(), null);
  assert.deepEqual(app.sent, []);
});

test('the Mac takes over a kept value only when it has none of its own', async () => {
  kept.set('studio-liquid-glass', 'off');
  const app = link();
  app.adopt({glassAmount: null, systemGlassAmount: 0.3});
  await wait(10);
  assert.deepEqual(app.sent, [1]);
  assert.deepEqual(app.glass(), {amount: 1, system: 0});
  assert.equal(kept.size, 0);
  kept.set('studio-glass-amount', '1');
  const set = link();
  set.adopt({glassAmount: 0.2, systemGlassAmount: 0.3});
  await wait(10);
  assert.deepEqual(set.sent, []);
  assert.deepEqual(set.glass(), {amount: 0.2, system: 0.3});
});

test('dragging sends a few values and always the last one', async () => {
  const app = link();
  app.adopt({glassAmount: null, systemGlassAmount: 0});
  const started = performance.now();
  for (let step = 1; step <= 20; step += 1) { app.choose(step / 20); await wait(8); }
  await wait(80);
  assert.ok(app.sent.length <= (performance.now() - started) / 50 + 2, `${app.sent.length} calls`);
  assert.equal(app.sent.at(-1), 1);
  assert.equal(app.glass().amount, 1);
});
