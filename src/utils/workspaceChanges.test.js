import test from 'node:test';
import assert from 'node:assert/strict';
import {serializeProfiles, workspaceFingerprint} from './workspaceChanges.js';

const settings = {palette:'tide',keepControlStrip:true};
const profiles = title => ({default:{id:'default',name:'All apps',items:[{id:'a',type:'staticButton',title,width:80}]}});
const print = (title, s = settings) => workspaceFingerprint(serializeProfiles(profiles(title)), s);

test('unsaved changes follow what would be written, so undoing an edit clears them', () => {
  assert.notEqual(print('One'), print('Two'));
  assert.equal(print('One'), print('One'));
  assert.notEqual(print('One'), print('One', {...settings,palette:'iris'}));
});

test('Control Strip applies on its own, and key order never counts as a change', () => {
  assert.equal(print('One'), print('One', {...settings,keepControlStrip:false}));
  assert.equal(print('One'), print('One', {keepControlStrip:true,palette:'tide'}));
});
