import {normalizeAlignment} from './positionLayout.js';
let sequence = 0;
const nextId = () => 'editor-' + Date.now() + '-' + sequence++;

export function duplicateControl(item) {
  const copy = cloneWithoutRuntimeIdentity(structuredClone(item));
  delete copy.studioPosition;
  const assignIds = node => {
    node.id = nextId();
    node.actions?.forEach(action => { action.id = nextId(); });
    node.items?.forEach(assignIds);
  };
  assignIds(copy);
  return copy;
}

// JSON Generator for MTMR Configuration
// Converts internal state to MTMR-compatible JSON format
import { systemMonitorConfigurationSignature } from './systemMonitorRuntimePreview.js';

export const cloneWithoutRuntimeIdentity = item => {
  const copy = {...item};
  delete copy.id;
  delete copy.studioId;
  delete copy.studioPreviewSignature;
  delete copy.preserveStudioId;
  if (Array.isArray(copy.items)) copy.items = copy.items.map(cloneWithoutRuntimeIdentity);
  return copy;
};

/**
 * Generate MTMR-compatible JSON from items array
 * @param {Array} items - Array of item objects from state
 * @returns {string} - Formatted JSON string
 */
export const generateJSON = (items) => {
  const output = items.map((item) => generateItemJSON(item)).filter(Boolean);
  return JSON.stringify(output, null, 2);
};

/**
 * Generate JSON for a single item
 * @param {Object} item - Item object
 * @returns {Object} - MTMR-compatible item object
 */
const generateItemJSON = (item) => {
  if (!item || !item.type) return null;

  const { id: _editorId, ...preserved } = item;
  delete preserved.bordered;
  if (preserved.width == null) delete preserved.width;
  delete preserved.studioId;
  delete preserved.studioPreviewSignature;
  delete preserved.preserveStudioId;
  const result = { ...preserved, type: item.type };

  const containsMonitor = item.type === 'systemMonitor'
    || (item.type === 'group' && (item.items || []).some(containsSystemMonitor));
  if (containsMonitor && (item.preserveStudioId === true ? item.studioId != null : item.id != null || item.studioId != null)) {
    result.studioId = String(item.preserveStudioId === true ? item.studioId : item.id ?? item.studioId);
  }
  if (item.type === 'systemMonitor') result.studioPreviewSignature = systemMonitorConfigurationSignature(item);

  // Add common properties if they have values
  if (item.width !== undefined && item.width !== null) {
    result.width = item.width;
  }

  // Always include align property - MTMR needs this for positioning
  // Default to 'center' if not specified
  result.align = normalizeAlignment(item.align);

  if (item.bordered !== undefined && (item.bordered !== true || item.type === 'timeButton')) {
    result.bordered = item.bordered;
  }

  if (item.background) {
    result.background = item.background;
  }

  if (item.title) {
    result.title = item.title;
  }

  if (item.image) {
    result.image = item.image;
  }

  if (item.matchAppId) {
    result.matchAppId = item.matchAppId;
  }

  if (item.notchZone === 'leftWing' || item.notchZone === 'rightWing') {
    result.notchZone = item.notchZone;
  } else {
    delete result.notchZone;
  }

  // Add type-specific properties
  addTypeSpecificProperties(result, item);

  // Add actions if present
  if (item.actions && item.actions.length > 0) {
    result.actions = item.actions.map((action) => generateActionJSON(action));
  }

  // Handle group items recursively
  if (item.type === 'group' && item.items && item.items.length > 0) {
    result.items = item.items.map((subItem) => generateItemJSON(subItem)).filter(Boolean);
  }

  return result;
};

const containsSystemMonitor = item => item?.type === 'systemMonitor'
  || (item?.type === 'group' && (item.items || []).some(containsSystemMonitor));

/**
 * Add type-specific properties to the result
 */
const addTypeSpecificProperties = (result, item) => {
  switch (item.type) {
    case 'timeButton':
      if (item.formatTemplate) result.formatTemplate = item.formatTemplate;
      if (item.locale) result.locale = item.locale;
      if (item.timeZone) result.timeZone = item.timeZone;
      break;

    case 'currency':
      if (item.refreshInterval) result.refreshInterval = item.refreshInterval;
      if (item.from) result.from = item.from;
      if (item.to) result.to = item.to;
      if (item.full !== undefined) result.full = item.full;
      break;

    case 'weather':
      if (item.refreshInterval) result.refreshInterval = item.refreshInterval;
      if (item.units) result.units = item.units;
      if (item.icon_type) result.icon_type = item.icon_type;
      if (item.api_key) result.api_key = item.api_key;
      if (item.city) result.city = item.city;
      break;

    case 'yandexWeather':
      if (item.refreshInterval) result.refreshInterval = item.refreshInterval;
      break;

    case 'music':
      if (item.refreshInterval !== undefined) result.refreshInterval = item.refreshInterval;
      if (item.disableMarquee) result.disableMarquee = item.disableMarquee;
      break;

    case 'dock':
      if (item.filter) result.filter = item.filter;
      if (item.autoResize !== undefined) result.autoResize = item.autoResize;
      break;

    case 'appButton':
      result.bundleId = typeof item.bundleId === 'string' ? item.bundleId.trim() : '';
      if (item.showLabel) result.showLabel = true;
      else delete result.showLabel;
      break;

    case 'appBlock':
      result.apps = Array.isArray(item.apps)
        ? [...new Set(item.apps.map(id => (typeof id === 'string' ? id.trim() : '')).filter(Boolean))].slice(0, 12)
        : [];
      if (item.autoResize !== undefined) result.autoResize = item.autoResize;
      break;

    case 'windowSnap':
      result.mode = ['strip', 'leftHalf', 'rightHalf', 'maximize', 'center'].includes(item.mode) ? item.mode : 'strip';
      break;

    case 'quickShortcut':
      result.shortcut = typeof item.shortcut === 'string' ? item.shortcut.trim() : '';
      break;

    case 'pomodoro':
      if (item.workTime) result.workTime = item.workTime;
      if (item.restTime) result.restTime = item.restTime;
      break;

    case 'network':
      if (item.flip !== undefined) result.flip = item.flip;
      if (item.units) result.units = item.units;
      break;

    case 'upnext':
      if (item.from !== undefined) result.from = item.from;
      if (item.to !== undefined) result.to = item.to;
      if (item.maxToShow !== undefined) result.maxToShow = item.maxToShow;
      if (item.autoResize !== undefined) result.autoResize = item.autoResize;
      break;

    case 'resolveNumericDial':
      if (typeof item.title === 'string') result.title = item.title;
      if (item.step !== undefined) result.step = item.step;
      if (item.binding !== undefined) result.binding = item.binding;
      break;

    case 'staticButton':
      // title is already handled in common properties
      break;

    case 'appleScriptTitledButton':
      if (item.source) result.source = item.source;
      if (item.refreshInterval) result.refreshInterval = item.refreshInterval;
      if (item.alternativeImages && Object.keys(item.alternativeImages).length > 0) {
        result.alternativeImages = item.alternativeImages;
      }
      break;

    case 'shellScriptTitledButton':
      if (item.source) result.source = item.source;
      if (item.refreshInterval) result.refreshInterval = item.refreshInterval;
      break;

    case 'swipe':
      if (item.fingers) result.fingers = item.fingers;
      if (item.direction) result.direction = item.direction;
      if (item.minOffset) result.minOffset = item.minOffset;
      if (item.sourceApple) result.sourceApple = item.sourceApple;
      if (item.sourceBash) result.sourceBash = item.sourceBash;
      break;

    default:
      break;
  }
};

/**
 * Generate JSON for an action
 */
const generateActionJSON = (action) => {
  const { id: _editorId, ...preserved } = action;
  const result = {
    ...preserved,
    trigger: action.trigger,
    action: action.action,
  };

  switch (action.action) {
    case 'hidKey':
    case 'keyPress':
      if (action.keycode !== undefined) result.keycode = action.keycode;
      break;

    case 'appleScript':
      if (action.actionAppleScript) result.actionAppleScript = action.actionAppleScript;
      break;

    case 'shellScript':
      if (action.executablePath) result.executablePath = action.executablePath;
      if (action.shellArguments) result.shellArguments = action.shellArguments;
      break;

    case 'openUrl':
      if (action.url) result.url = action.url;
      break;

    default:
      break;
  }

  return result;
};

/**
 * Strip JavaScript-style comments from JSON string
 * Handles both single-line (//) and multi-line (/* *\/) comments
 * Preserves comments inside strings
 * @param {string} str - Input string with potential comments
 * @returns {string} - String with comments removed
 */
const stripComments = (str) => {
  let result = '';
  let i = 0;
  let inString = false;
  let stringChar = null;

  while (i < str.length) {
    const char = str[i];
    const nextChar = str[i + 1];

    // Handle string boundaries
    if (!inString && char === '"') {
      inString = true;
      stringChar = char;
      result += char;
      i++;
      continue;
    }

    // Handle end of string
    if (inString && char === stringChar) {
      // Check for escaped quote
      let escaped = false;
      let j = i - 1;
      while (j >= 0 && str[j] === '\\') {
        escaped = !escaped;
        j--;
      }
      if (!escaped) {
        inString = false;
        stringChar = null;
      }
      result += char;
      i++;
      continue;
    }

    // If inside string, just add the character
    if (inString) {
      result += char;
      i++;
      continue;
    }

    // Handle single-line comment
    if (char === '/' && nextChar === '/') {
      // Skip until end of line
      i += 2;
      while (i < str.length && str[i] !== '\n') {
        i++;
      }
      continue;
    }

    // Handle multi-line comment
    if (char === '/' && nextChar === '*') {
      const end = str.indexOf('*/', i + 2);
      if (end < 0) throw new SyntaxError('Unterminated block comment');
      i = end + 2;
      result += ' ';
      continue;
    }

    result += char;
    i++;
  }

  return result;
};

/**
 * Remove trailing commas from JSON string (another common non-standard feature)
 * @param {string} str - Input JSON string
 * @returns {string} - String with trailing commas removed
 */
const removeTrailingCommas = (str) => {
  // Remove trailing commas before ] or }
  let output = '', inString = false, escaped = false;
  for (let i=0;i<str.length;i++) {
    const c=str[i];
    if (inString) {
      output+=c;
      if(escaped) escaped=false;
      else if(c==='\\') escaped=true;
      else if(c==='"') inString=false;
      continue;
    }
    if(c==='"') inString=true;
    if(c===',') {
      let next=i+1;
      while(/\s/.test(str[next] || '') && next<str.length) next++;
      if(str[next]===']'||str[next]==='}')continue;
    }
    output+=c;
  }
  return output;
};

/**
 * Parse MTMR JSON string to internal state format
 * Handles JavaScript-style comments and trailing commas
 * @param {string} jsonString - MTMR JSON configuration
 * @returns {Object} - { items: [], error: null } or { items: [], error: 'message' }
 */
export const parseJSON = (jsonString) => {
  try {
    // Strip comments and trailing commas before parsing
    const cleanedJson = removeTrailingCommas(stripComments(jsonString));
    const parsed = JSON.parse(cleanedJson);

    if (!Array.isArray(parsed)) {
      return { items: [], error: 'Invalid format: expected an array of items' };
    }

    const check = list => list.forEach(item => {
      if(!item || typeof item !== 'object' || typeof item.type !== 'string' || !item.type) throw new Error('Every control needs a type. No controls were imported.');
      if(item.type==='group') {
        if(item.items!==undefined && !Array.isArray(item.items)) throw new Error('Group items must be an array.');
        check(item.items || []);
      }
    });
    check(parsed);
    const items = parsed.map((item, index) => parseItem(item, index));
    return { items, error: null };
  } catch (e) {
    return { items: [], error: `JSON parse error: ${e.message}` };
  }
};

/**
 * Parse a single item from JSON
 */
const parseItem = (item, index) => {
  if (!item || !item.type) {
    console.warn(`Item at index ${index} missing type property`);
    return null;
  }

  const result = {
    ...item,
    id: `item-${Date.now()}-${index}-${Math.random().toString(36).slice(2, 11)}`,
    type: item.type,
  };

  // Copy common properties
  if (item.width !== undefined) result.width = item.width;
  if (item.align !== undefined) result.align = normalizeAlignment(item.align);
  if (item.bordered !== undefined) result.bordered = item.bordered;
  if (item.background) result.background = item.background;
  if (item.title) result.title = item.title;
  if (item.image) result.image = item.image;
  if (item.matchAppId) result.matchAppId = item.matchAppId;
  if (item.notchZone === 'leftWing' || item.notchZone === 'rightWing') {
    result.notchZone = item.notchZone;
  } else {
    delete result.notchZone;
  }

  // Copy type-specific properties
  const typeSpecificProps = [
    'formatTemplate', 'locale', 'timeZone',
    'refreshInterval', 'from', 'to', 'full',
    'units', 'icon_type', 'api_key',
    'disableMarquee', 'filter', 'autoResize',
    'workTime', 'restTime', 'flip',
    'source', 'alternativeImages',
    'fingers', 'direction', 'minOffset', 'sourceApple', 'sourceBash',
    'step', 'binding',
  ];

  typeSpecificProps.forEach((prop) => {
    if (item[prop] !== undefined) {
      result[prop] = item[prop];
    }
  });

  // Handle upnext specific properties
  if (item.type === 'upnext') {
    if (item.from !== undefined) result.from = item.from;
    if (item.to !== undefined) result.to = item.to;
    if (item.maxToShow !== undefined) result.maxToShow = item.maxToShow;
  }

  // Parse actions
  if (item.actions && Array.isArray(item.actions)) {
    result.actions = item.actions.map(action => ({
      ...action,
      id: nextId(),
    }));
  }

  // Parse group items recursively
  if (item.type === 'group' && item.items && Array.isArray(item.items)) {
    result.items = item.items.map((subItem, subIndex) => parseItem(subItem, subIndex)).filter(Boolean);
  }

  return result;
};

/**
 * Validate MTMR JSON
 * Handles JavaScript-style comments and trailing commas
 * @param {string} jsonString - JSON string to validate
 * @returns {Object} - { valid: boolean, errors: [] }
 */
export const validateJSON = (jsonString) => {
  const errors = [];

  try {
    // Strip comments and trailing commas before validating
    const cleanedJson = removeTrailingCommas(stripComments(jsonString));
    const parsed = JSON.parse(cleanedJson);

    if (!Array.isArray(parsed)) {
      errors.push('Root element must be an array');
      return { valid: false, errors };
    }

    parsed.forEach((item, index) => {
      if (!item || typeof item !== 'object' || !item.type) {
        errors.push(`Item at index ${index} is missing required "type" property`);
      }
    });

    return { valid: errors.length === 0, errors };
  } catch (e) {
    errors.push(`JSON syntax error: ${e.message}`);
    return { valid: false, errors };
  }
};
