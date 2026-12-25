import {getElementDefinition} from '../data/elementDefinitions.js';
import {getControlInfo} from '../data/controlCatalog.js';
import {sessionError} from './launchSession.js';

/** True when a widget does nothing until someone fills in its settings. */
export function needsSetup(item) {
  const action = item?.actions?.[0];
  if (action?.action === 'launchSession') return Boolean(sessionError(action.session));
  switch (item?.type) {
    case 'appButton': return !item.bundleId;
    case 'appBlock': return !item.apps?.length;
    case 'quickShortcut': return !item.shortcut?.trim();
    case 'group': return !item.items?.length;
    default: return false;
  }
}

/** The one name a widget goes by in Studio: its custom title, else its library name. */
export function widgetName(item) {
  const definition = getElementDefinition(item?.type);
  const title = item?.title?.trim();
  if (title && title !== definition?.defaultTitle) return title;
  return getControlInfo(item?.type, item)?.label || definition?.label || title || item?.type?.replace(/^notch/, '') || 'Widget';
}
