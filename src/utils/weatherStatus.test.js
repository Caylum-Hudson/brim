import test from 'node:test';
import assert from 'node:assert/strict';
import {locationOff, weatherStatus} from './weatherStatus.js';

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
