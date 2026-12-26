const UTF8 = new TextEncoder();
const isRecord = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const UNSAFE_SHORTCUT_CHARS = /[\p{Cc}\n\r\u0085\u2028\u2029\u200E\u200F\u202A-\u202E\u2066-\u2069\uFEFF]/u;
const UNSAFE_URL_CHARS = /[\s\\\p{Cc}\u200E\u200F\u202A-\u202E\u2066-\u2069\uFEFF]/u;
const AUTHORITY_AT = /^https?:\/\/[^/?#]*@/i;

export function sessionButton(title, apps = []) {
  return {title, width:96, actions:[{trigger:'singleTap',action:'launchSession',
    session:{apps:[...apps],websites:[],shortcut:''}}]};
}

// An address the way people type it, such as www.apple.com or apple.com/nz.
const BARE_ADDRESS = /^[\p{L}\p{N}-]+(?:\.[\p{L}\p{N}-]+)+(?::\d+)?(?:[/?#]|$)/u;
export function websiteAddress(text) {
  const site = text.trim();
  return BARE_ADDRESS.test(site) ? 'https://' + site : site;
}

export function normalizeSession(session) {
  if (!isRecord(session)) return session;
  const next = {...session};
  if (Array.isArray(next.websites)) {
    next.websites = next.websites.map(site => typeof site === 'string' ? websiteAddress(site) : site).filter(site => site !== '');
  }
  if (typeof next.shortcut === 'string') {
    next.shortcut = next.shortcut.trim();
  }
  if (next.newDesktop === false) {
    delete next.newDesktop;
  }
  return next;
}

export function normalizeSessionItems(items) {
  if (!Array.isArray(items)) return items;
  return items.map(item => {
    if (!isRecord(item)) return item;
    let next = item;
    if (Array.isArray(item.items)) {
      next = {...next, items: normalizeSessionItems(item.items)};
    }
    if (Array.isArray(item.actions) && item.actions.some(action => action?.action === 'launchSession')) {
      next = {
        ...next,
        title: typeof item.title === 'string' && item.title.trim() ? item.title.trim() : 'Session',
        actions: item.actions.map(action =>
          action?.action === 'launchSession' ? {...action, session: normalizeSession(action.session)} : action
        ),
      };
    }
    return next;
  });
}

export function sessionError(session) {
  if (!isRecord(session) || Object.keys(session).some(key=>!['apps','websites','shortcut','newDesktop'].includes(key)) ||
      (session.newDesktop !== undefined && typeof session.newDesktop !== 'boolean') || !Array.isArray(session.apps) ||
      !Array.isArray(session.websites) || typeof session.shortcut !== 'string') return 'Invalid session settings.';
  const {apps,websites,shortcut} = session;
  if (!apps.length && !websites.length && !shortcut && session.newDesktop !== true) return 'Add a destination, choose a Shortcut or turn on New Desktop.';
  if (apps.length > 12 || websites.length > 20) return 'Use up to 12 apps and 20 websites per session.';
  if (new Set(apps).size !== apps.length || new Set(websites).size !== websites.length) return 'Remove duplicate destinations.';
  if (apps.some(id=>typeof id !== 'string' || id.length > 255 || !/^[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+)*$/.test(id))) return 'Choose a valid Mac application.';
  if (shortcut.trim() !== shortcut || shortcut.startsWith('-') || UNSAFE_SHORTCUT_CHARS.test(shortcut) ||
      [...shortcut].length > 100 || UTF8.encode(shortcut).length > 400) return 'Check the shortcut name and remove leading or trailing spaces.';
  for (const site of websites) {
    try {
      if (typeof site === 'string' && /^https?:\/\/[^/]/i.test(site) && !AUTHORITY_AT.test(site) &&
          !UNSAFE_URL_CHARS.test(site) && UTF8.encode(site).length <= 2048) {
        const url = new URL(site);
        const port = url.port ? Number(url.port) : null;
        if ((url.protocol === 'http:' || url.protocol === 'https:') &&
            !url.username && !url.password && url.hostname &&
            (port === null || (Number.isInteger(port) && port >= 1 && port <= 65535))) continue;
      }
    } catch { /* Report malformed addresses together with unsupported schemes. */ }
    return 'Enter a full http:// or https:// address without login credentials, one per line.';
  }
  return null;
}
