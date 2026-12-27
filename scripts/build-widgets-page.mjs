// Writes docs/widgets.html from the app's own widget list, so the website and Brim can't disagree.
// Run it after adding, renaming or removing a widget: node scripts/build-widgets-page.mjs
import { readFileSync, writeFileSync } from 'node:fs';
import { controlCatalog } from '../src/data/controlCatalog.js';

const page = new URL('../docs/widgets.html', import.meta.url);
const shell = readFileSync(new URL('../docs/privacy.html', import.meta.url), 'utf8');
const safe = (text) => text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('"', '&quot;');
const slug = (text) => text.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');

const sessions = {
  label: 'Sessions',
  description: 'One button that opens everything you need.',
  controls: [
    { label: 'Study Mode', benefit: 'Open your apps, course pages and a Shortcut together, on a new Desktop if you like.', status: '' },
    { label: 'Work Mode', benefit: 'The same for work. Make one for each project.', status: '' },
  ],
};

const widgets = controlCatalog.flatMap((pack) => pack.controls);
const total = widgets.length;
const onNotch = widgets.filter((widget) => widget.platform !== 'touchbar').length;

function note(widget) {
  return [
    widget.platform === 'touchbar' && 'Touch Bar only',
    widget.status.includes('Accessibility') && 'Needs Accessibility access',
  ].filter(Boolean).join('. ');
}

function group({ label, description, controls }) {
  const items = controls.map((widget) => {
    const small = note(widget);
    return `<li id="${slug(widget.label)}"><b>${safe(widget.label)}</b>${safe(widget.benefit)}${small ? `<small>${small}</small>` : ''}</li>`;
  });
  return `<section><h2 id="${slug(label)}">${safe(label)}</h2>\n<p>${safe(description)}</p>\n<ul class="list">\n${items.join('\n')}\n</ul></section>`;
}

const packs = [...controlCatalog].sort((a, b) => (b.id === 'notch') - (a.id === 'notch'));
const main = `<main class="text" id="main">
<h1>Every widget.</h1>
<p class="lead">${onNotch} for your notch, and ${total - onNotch} more just for the Touch Bar. All free. Click one in Brim, or drag it up to your notch.</p>
<input class="find" id="find" type="search" placeholder="Find a widget" aria-label="Find a widget">
<p id="none" hidden style="margin-top:34px">Nothing by that name.</p>
${[...packs, sessions].map(group).join('\n')}
</main>`;

const script = `<script>
const find = document.getElementById('find'), none = document.getElementById('none');
find.addEventListener('input', () => {
  const words = find.value.trim().toLowerCase();
  let any = false;
  for (const section of document.querySelectorAll('main section')) {
    let some = false;
    for (const item of section.querySelectorAll('li')) {
      item.hidden = !item.textContent.toLowerCase().includes(words);
      some ||= !item.hidden;
    }
    section.hidden = !some;
    any ||= some;
  }
  none.hidden = any;
});
</script>`;

const title = 'Every Brim widget';
const description = `${onNotch} free widgets for your Mac’s notch: music, files, timers, weather, clipboard and more.`;
writeFileSync(page, shell
  .replace(/<title>.*?<\/title>/s, `<title>${title}</title>`)
  .replace(/(<meta name="description" content=").*?(")/s, `$1${description}$2`)
  .replace(/(<meta property="og:title" content=").*?(")/s, `$1${title}$2`)
  .replace(/(<meta property="og:description" content=").*?(")/s, `$1${description}$2`)
  .replace(/<main[\s\S]*<\/main>/, () => main)
  .replace('</body>', () => `${script}\n</body>`));
console.log(`docs/widgets.html: ${total} widgets, ${onNotch} on the notch`);
