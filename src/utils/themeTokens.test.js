import test from 'node:test';
import assert from 'node:assert/strict';
import {paletteFor, palettes, paletteTokens, themeTokens, withPalette} from './themeTokens.js';

const luminance = color => {
  const rgb = color.slice(1).match(/.{2}/g).map(value => parseInt(value,16)/255).map(value => value <= .04045 ? value/12.92 : ((value+.055)/1.055)**2.4);
  return rgb[0]*.2126+rgb[1]*.7152+rgb[2]*.0722;
};
const contrast = (first,second) => {
  const [light,dark]=[luminance(first),luminance(second)].sort((a,b)=>b-a);
  return (light+.05)/(dark+.05);
};

test('theme tokens follow the selected background and maintain readable foregrounds', () => {
  const light = themeTokens('#f2efdf', '#27a96b');
  assert.equal(light['--studio-bg'], '#f2efdf');
  assert.equal(light['--studio-text'], '#000000');
  assert.equal(light['--studio-primary-text'], '#000000');
  const dark = themeTokens('#10141c', '#d946ef');
  assert.equal(dark['--studio-bg'], '#10141c');
  assert.equal(dark['--studio-text'], '#ffffff');
  assert.equal(dark['--studio-primary-text'], '#000000');
  const paleAccent = themeTokens('#f2efdf','#f5ceeb');
  assert.ok(contrast(paleAccent['--studio-muted'],paleAccent['--studio-bg']) >= 4.5);
  assert.ok(contrast(paleAccent['--studio-accent-text-color'],paleAccent['--studio-bg']) >= 4.5);
  assert.ok(contrast(paleAccent['--studio-accent-text'],paleAccent['--studio-accent']) >= 4.5);
  const midtone = themeTokens('#777777','#315f49');
  assert.ok(contrast(midtone['--studio-text'],midtone['--studio-bg']) >= 4.5);
  assert.ok(contrast(midtone['--studio-muted'],midtone['--studio-bg']) >= 4.5);
  assert.ok(contrast(midtone['--studio-accent-text-color'],midtone['--studio-bg']) >= 4.5);
  const raisedMidtone = themeTokens('#6e6e6e', '#95ead4');
  assert.ok(contrast(raisedMidtone['--studio-text'], raisedMidtone['--studio-surface-raised']) >= 4.5);
  assert.ok(contrast(raisedMidtone['--studio-muted'], raisedMidtone['--studio-surface-raised']) >= 4.5);
});


test('palette selection migrates legacy colours and gives an explicit choice priority', () => {
  assert.deepEqual(palettes.map(p => p.id), ['tide', 'iris', 'daybreak']);
  assert.equal(paletteFor({accent:'#d357fe', background:'#000000'}).id, 'iris');
  assert.equal(paletteFor({accent:'#d5f8'}).id, 'iris');
  assert.equal(paletteFor({background:'#fff', accent:'#d357feff'}).id, 'daybreak');
  assert.equal(paletteFor({palette:'iris', background:'#ffffffff'}).id, 'iris');
  assert.equal(paletteFor({palette:'obsolete'}).id, 'tide');
  assert.equal(paletteFor().id, 'tide');
  const preferences = {motion:'off', keepControlStrip:true, previewScalePercent:85};
  const old = {...preferences, image:'old', background:'#000', accent:'#d357fe80'};
  const iris = palettes.find(p => p.id === 'iris');
  assert.deepEqual(withPalette(old), {...preferences, image:null, palette:'iris',
    background:iris.background, accent:iris.accent});
  assert.equal(old.image, 'old');
});

for (const palette of palettes) {
  test(`${palette.name} keeps the tab cutout, editor labels and notch legible`, () => {
    const tokens = paletteTokens(palette);
    const check = (ink, paper, minimum = 4.5) => {
      const ratio = contrast(ink, paper);
      assert.ok(ratio >= minimum, `${ink} on ${paper} has contrast ${ratio.toFixed(2)}`);
    };
    for (const surface of ['bg', 'surface', 'surface-raised', 'input']) {
      for (const label of ['text', 'muted', 'accent-text-color']) {
        check(tokens[`--studio-${label}`], tokens[`--studio-${surface}`]);
      }
    }
    check('#080910', palette.rim, 10);
    check('#e5e6f2', '#080910');
    check('#ffffff', palette.wing);
    check('#ffffff', palette.end);
    check(tokens['--studio-primary-text'], palette.accent);
    check(palette.border, palette.background, 3);
  });
}
