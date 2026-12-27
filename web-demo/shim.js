// Brim's editor, running on the website. The notch above it on the page stands in for the Mac:
// every call the editor makes to the app is answered by docs/assets/home/notch.js.
(() => {
  const host = window.parent !== window && window.parent.brimHost;
  if (!host) { location.replace('../#try'); return; }
  document.documentElement.classList.add('native-window');
  // The website's copy keeps its own preferences, and never the star prompt or the first-launch questions.
  for (const [key, value] of [['studio-welcome-seen', '1'], ['studio-first-look', 'done']]) { try { localStorage.setItem(key, value); } catch { /* private browsing */ } }
  window.webkit = {...window.webkit, messageHandlers: {brimNotch: {postMessage: message => Promise.resolve(host.message(JSON.parse(JSON.stringify(message))))}}};
  const real = window.fetch.bind(window);
  window.fetch = async (url, options) => {
    if (typeof url !== 'string' || !url.startsWith('/api/')) return real(url, options);
    const result = await host.api(url.slice(5), options?.body ? JSON.parse(options.body) : null);
    return new Response(JSON.stringify(result), {status: result.success ? 200 : 400, headers: {'Content-Type': 'application/json'}});
  };
  const track = event => host.pointer(event.clientX, event.clientY);
  addEventListener('pointermove', track, true);
  addEventListener('pointerdown', track, true);
  // Focus going to the page is not the editor's window going to the back.
  addEventListener('blur', event => { if (host.carrying) event.stopImmediatePropagation(); }, true);
})();
