import test from 'node:test';
import assert from 'node:assert/strict';
import {locationOff, weatherStatus, weatherUnitsChoice} from './weatherStatus.js';
import {createElement} from '../data/elementDefinitions.js';
import {generateJSON, parseJSON} from './jsonGenerator.js';

const at = (access, place = null) => ({access, place});

test('the weather status line says where the weather is for in every state', () => {
  assert.equal(weatherStatus({city: ' Auckland, New Zealand ', location: at('denied')}), 'Weather for Auckland, New Zealand.');
  assert.equal(weatherStatus({location: at('allowed', 'Nelson')}), 'Current location: Nelson');
  assert.equal(weatherStatus({city: '  ', location: at('allowed')}), 'Using your current location.');
  assert.equal(weatherStatus({location: at('off')}), 'Location access is off.');
  assert.equal(weatherStatus({location: at('denied')}), 'Location access is off.');
  assert.equal(weatherStatus({location: at('notAsked')}), 'Location access not chosen yet.');
  assert.equal(weatherStatus({location: at('notAsked'), asking: true}), 'Waiting for permission…');
  assert.equal(weatherStatus({location: at('allowed'), asking: true}), 'Finding your location…');
  assert.equal(weatherStatus({location: null}), '');
  assert.deepEqual(['off', 'denied', 'notAsked', 'allowed'].map(access => locationOff(at(access))), [true, true, false, false]);
});

test('a new Weather widget follows the Mac, and the units control can choose and go back', () => {
  const added = createElement('weather');
  assert.equal(added.units, 'auto');
  assert.equal(weatherUnitsChoice(added), 'auto');
  for (const units of ['imperial', 'metric', 'auto']) {
    const item = {...added, units};
    assert.equal(weatherUnitsChoice(item), units);
    assert.equal(JSON.parse(generateJSON([item]))[0].units, units);
  }
});

test('a saved Weather widget is read and written back with the units it had', () => {
  for (const units of ['imperial', 'metric', 'auto', 'kelvin', undefined]) {
    const saved = units ? {type: 'weather', units} : {type: 'weather'};
    const {items} = parseJSON(JSON.stringify([saved]));
    assert.equal(items[0].units, units);
    assert.equal(JSON.parse(generateJSON(items))[0].units, units);
  }
  // None, or anything unknown, is Celsius on the Mac, so the control says so.
  assert.equal(weatherUnitsChoice({}), 'metric');
  assert.equal(weatherUnitsChoice({units: 'kelvin'}), 'metric');
  assert.equal(weatherUnitsChoice({units: ' Imperial '}), 'imperial');
});
