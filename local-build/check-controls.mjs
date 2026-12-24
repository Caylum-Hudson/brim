import fs from 'node:fs';
import assert from 'node:assert/strict';
import {elementTypes,createElement} from '../src/data/elementDefinitions.js';
import {getControlInfo,controlCatalog} from '../src/data/controlCatalog.js';
import {generateJSON,parseJSON} from '../src/utils/jsonGenerator.js';
const symbols=JSON.parse(fs.readFileSync('public/control-icons/symbols.json','utf8'));
assert.deepEqual(['cpu','ramUsage','gpuUsage'].map(key=>symbols[key]),['cpu','memorychip','display'],
  'legacy CPU, RAM and GPU icons remain available for existing layouts');
assert.equal(symbols.cpuTemperature,'thermometer.medium','CPU temperature uses a thermometer icon');
const catalog=controlCatalog.flatMap(group=>group.controls);
assert.equal(new Set(catalog.map(control=>control.key)).size,59);
assert.equal(catalog.some(control=>control.key==='boardTemperature'),false,
  'unavailable motherboard temperature is hidden from the addable palette');
assert.equal(catalog.some(control=>control.key==='notchRecentTray'),false,
  'standalone Recent tray is built into File Shelf and hidden from the palette');
for (const key of ['cpu','ramUsage','gpuUsage','cpuTemperature','appButton','appBlock','windowSnap','micMute','audioOutput','quickShortcut','music','upnext','weather','network','darkMode','nightShift','dnd','sleep','notchProfile','notchPin','notchFileShelf','notchAirDrop','notchScratchpad','notchMirror','notchClipboard','notchMiniMedia','notchAppVolume','notchKeepAwake','notchRunawayAlert','notchMeetingMode','notchColorPicker','notchConvert']) {
  assert.ok(catalog.some(control=>control.key===key),`${key} is offered directly in the palette`);
}
assert.ok(catalog.some(control=>control.key==='systemMonitor'),'System Monitor remains offered alongside individual metric controls');
assert.equal(catalog.some(control=>/resolve|lightroom|script/i.test(control.key)),false);
const fixtures=catalog.map(({key})=>{
  const info=getControlInfo(key);
  assert.ok(info && info.status && info.benefit,key);
  {
    assert.ok(symbols[key],key);
    assert.ok(fs.statSync(`public/control-icons/${key}.png`).size>100,key);
  }
  return {key,items:JSON.parse(generateJSON([createElement(key)]))};
});
const monitor=createElement('systemMonitor');
const monitorJSON=JSON.parse(generateJSON([monitor]));
assert.equal(monitorJSON[0].type,'systemMonitor');
assert.deepEqual(monitorJSON[0].metrics,['cpu','gpu','memory','temperature']);
assert.equal(Object.hasOwn(monitorJSON[0],'title'),false,'System Monitor starts without a placeholder title');
assert.deepEqual(parseJSON(JSON.stringify(monitorJSON)).items[0].metrics,monitor.metrics,'metric selection survives editor serialization');
assert.equal(elementTypes.boardTemperature.type,'boardTemperature', 'legacy saved motherboard entries remain recognizable');
assert.equal(fixtures.find(f=>f.key==='dateButton').items[0].formatTemplate,'MMM d');
assert.equal(fixtures.find(f=>f.key==='dateButton').items[0].type,'timeButton');
fs.writeFileSync('local-build/control-fixtures.generated.json',JSON.stringify(fixtures));
console.log(`PASS: all ${fixtures.length} palette entries have distinct catalog entries, capability descriptions, native icons and serializable defaults.`);
