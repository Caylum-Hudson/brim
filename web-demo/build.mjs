// Builds what the landing page needs from the app itself, so the two can't drift apart:
//   docs/try/                  the real editor, answered by the page instead of a Mac
//   docs/assets/home/icons.js  the widgets' own symbols
// Run it after changing the editor or a widget: npm run docs:build
import {cpSync, mkdirSync, readFileSync, renameSync, rmSync, writeFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import path from 'node:path';
import react from '@vitejs/plugin-react';
import {build, createServer} from 'vite';

const root = fileURLToPath(new URL('..', import.meta.url));
const out = path.join(root, 'docs/try');
rmSync(out, {recursive: true, force: true});
await build({
  root, configFile: false, base: './', publicDir: false, logLevel: 'warn',
  // The editor asks one question to know it is in the app.
  plugins: [react(), {
    name: 'answered-by-the-page', enforce: 'pre',
    transform(code, id) {
      // Study and Work start with the app Brim's own setups give them. A visitor's Mac can't be asked for its apps.
      if (id.endsWith('src/components/Studio/WidgetDrawer.jsx')) {
        const empty = 'template: sessionButton(name)';
        if (code.split(empty).length !== 2) throw new Error('WidgetDrawer.jsx no longer has the sessions this build fills in.');
        return code.replace(empty, "template: sessionButton(name, [name === 'Study' ? 'com.apple.Notes' : 'com.apple.iCal'])");
      }
      if (!id.endsWith('src/StudioShell.jsx')) return null;
      const check = "location.protocol === 'mtmr-app:'";
      if (code.split(check).length !== 2) throw new Error('StudioShell.jsx no longer has the check this build replaces.');
      return code.replace(check, 'true');
    },
    transformIndexHtml: {order: 'pre', handler: html => html.replace('/*shim*/', () => readFileSync(path.join(root, 'web-demo/shim.js'), 'utf8'))},
  }],
  build: {outDir: out, emptyOutDir: true, rollupOptions: {input: path.join(root, 'web-demo/index.html')}},
});
renameSync(path.join(out, 'web-demo/index.html'), path.join(out, 'index.html'));
rmSync(path.join(out, 'web-demo'), {recursive: true});
writeFileSync(path.join(out, 'index.html'), readFileSync(path.join(out, 'index.html'), 'utf8').replaceAll('../assets/', './assets/'));
mkdirSync(path.join(out, 'control-icons'), {recursive: true});
cpSync(path.join(root, 'public/control-icons'), path.join(out, 'control-icons'), {recursive: true});

const vite = await createServer({root, configFile: false, plugins: [react()], server: {middlewareMode: true, hmr: false, ws: false}, appType: 'custom', logLevel: 'error', optimizeDeps: {noDiscovery: true}});
const load = file => vite.ssrLoadModule(file);
const {renderToStaticMarkup} = await import('react-dom/server');
const {createElement: h} = await import('react');
const {default: GlassGlyph} = await load('/src/components/Notch/GlassGlyph.jsx');
const {default: WidgetSymbol} = await load('/src/components/WidgetSymbol.jsx');
const {symbols} = await load('/src/data/widgetSymbols.js');
const {controlCatalog} = await load('/src/data/controlCatalog.js');
const {generateJSON} = await load('/src/utils/jsonGenerator.js');
const {STARTER_PRESETS, buildStarterPresetItems} = await load('/src/data/starterPresets.js');
const inside = markup => {
  const [, box, body] = markup.match(/viewBox="([^"]+)"[^>]*>(.*)<\/svg>$/s) || [];
  return body && (box === '0 0 24 24' ? body : `<g transform="scale(${24 / box.split(' ')[2]})">${body}</g>`);
};
const keys = [...new Set([...Object.keys(symbols), 'notchProfile'])];
const picture = component => Object.fromEntries(keys.map(name => [name, inside(renderToStaticMarkup(h(component, {name, size: 24})))]).filter(([, body]) => body));
const flat = picture(WidgetSymbol), glass = picture(GlassGlyph);
for (const key of Object.keys(glass)) if (glass[key] === flat[key]) delete glass[key];
const names = Object.fromEntries(controlCatalog.flatMap(pack => pack.controls.map(control => [control.key, control.label])));
const items = list => JSON.parse(generateJSON(list));
const setups = STARTER_PRESETS.map(({id, name}) => ({id, name, items: items(buildStarterPresetItems(id, {deviceMode: 'notch', showNotchFeatures: true}))}));
const palettes = JSON.parse(readFileSync(path.join(root, 'src/data/palettes.json'), 'utf8'));
writeFileSync(path.join(root, 'docs/assets/home/icons.js'),
  `// Written by web-demo/build.mjs from the app's own widgets.\nwindow.BRIM=${JSON.stringify({flat, glass, names, setups, palettes})};\n`);
await vite.close();
process.exit(0);
