import {conflictsWithRestoredRow} from '../data/controlAvailability.js';
import {createElement} from '../data/elementDefinitions.js';
import {restoreWorkspaceProfiles} from '../utils/workspaceValidation.js';
import {applySavedCities} from '../utils/savedCities.js';
const findItem = (items, id) => {
  for (const item of items) {
    if (item.id === id) return item;
    const nested = item.items && findItem(item.items, id);
    if (nested) return nested;
  }
  return null;
};
const mapTree = (items, fn) => items.map(item => fn(item.items ? {...item, items: mapTree(item.items, fn)} : item)).filter(Boolean);
import { everydayProfiles } from '../utils/everydayWorkspace.js';
const commitProfileItems = (profiles, id, items) =>
  profiles[id] ? {...profiles, [id]: {...profiles[id], items}} : profiles;

const seed = [
  createElement('timeButton', {align:'left'}),
  createElement('previous'), createElement('play'), createElement('next'),
  createElement('brightness', {align:'right'}), createElement('volume', {align:'right'}),
];
// Initial state
const initialState = {
  items: seed,
  profiles: {default: {id: "default", name: "Default", enabled: true, items: seed}},
  profileId: "default",
  resolvePageId: 'fallback',
  resolvePageReady: true,
  selectedItemId: null,
  isDirty: false, // Track unsaved changes since last load/save
  history: {
    past: [],
    future: [],
  },
};

// Action types
const ActionTypes = {
  ADD_ITEM: 'ADD_ITEM',
  REMOVE_ITEM: 'REMOVE_ITEM',
  UPDATE_ITEM: 'UPDATE_ITEM',
  REORDER_ITEMS: 'REORDER_ITEMS',
  SELECT_ITEM: 'SELECT_ITEM',
  DESELECT_ITEM: 'DESELECT_ITEM',
  LOAD_ITEMS: 'LOAD_ITEMS',
  UNDO: 'UNDO',
  REDO: 'REDO',
  ADD_ITEM_TO_GROUP: 'ADD_ITEM_TO_GROUP',
  REMOVE_ITEM_FROM_GROUP: 'REMOVE_ITEM_FROM_GROUP',
  REORDER_GROUP_ITEMS: 'REORDER_GROUP_ITEMS',
  UPDATE_GROUP_ITEM: 'UPDATE_GROUP_ITEM',
};

export {appReducer, initialState, ActionTypes, findItem, commitProfileItems};

export function validGroupPath(items, path) {
  const result = [];
  for (const id of path) {
    const group = items.find(item => item.id === id && item.type === 'group');
    if (!group) break;
    result.push(id);
    items = group.items ?? [];
  }
  return result;
}

const pushHistory = state => [...state.history.past.slice(-99), state.items];
function appReducer(state, action) {
  if (action.type === 'ADD_PROFILE') {
    const {id, name, bundleId} = action.payload;
    const normalizedBundleId = typeof bundleId === 'string' ? bundleId.trim() : bundleId;
    const profiles = commitProfileItems(state.profiles, state.profileId, state.items);
    const existing = Object.keys(profiles).find(key => typeof profiles[key].bundleId === 'string' && profiles[key].bundleId.trim() === normalizedBundleId);
    const nextProfiles = existing
      ? {...profiles, [existing]: {...profiles[existing], bundleId: normalizedBundleId, enabled: true}}
      : {...profiles, [id]: {id, name, bundleId: normalizedBundleId, enabled:true, items:structuredClone(profiles.default.items)}};
    return appReducer({...state, profiles: nextProfiles}, {type:'PROFILE_SWITCH', payload:existing ?? id});
  }
  if (action.type === 'PROFILE_SWITCH') {
    const profiles = commitProfileItems(state.profiles, state.profileId, state.items);
    const profile = profiles[action.payload];
    if (!profile) return state;
    return {...state, profiles, profileId: action.payload, items:profile.items, selectedItemId:null, history:{past:[],future:[]}};
  }
  if (action.type === 'PROFILE_SET') return {...state, profiles:action.payload};
  // Already saved on the Mac, so it is no edit and undo doesn't take it back.
  if (action.type === 'SAVED_CITIES') {
    const update = (items, id) => applySavedCities(items, id, action.payload);
    const current = items => update(items, state.profileId);
    return {...state, items: current(state.items),
      profiles: Object.fromEntries(Object.entries(state.profiles).map(([id, profile]) => [id, {...profile, items: update(profile.items, id)}])),
      history: {past: state.history.past.map(current), future: state.history.future.map(current)}};
  }
  if (action.type === 'WORKSPACE_LOAD') {
    const restored = restoreWorkspaceProfiles(action.payload);
    if (!restored) return state;
    const profiles = everydayProfiles(restored);
    return {...state, profiles, profileId:'default', resolvePageId:'fallback', resolvePageReady:true, items: profiles.default.items, selectedItemId:null, history:{past:[],future:[]}};
  }
  if (['ADD_ITEM', 'REMOVE_ITEM', 'UPDATE_ITEM', 'ADD_ITEM_TO_GROUP', 'REMOVE_ITEM_FROM_GROUP', 'REORDER_GROUP_ITEMS', 'UPDATE_GROUP_ITEM', 'COMBINE_SYSTEM_MONITOR'].includes(action.type)) {
    let items = state.items;
    const p = action.payload;
    if (action.type === 'UPDATE_GROUP_ITEM' || action.type === 'REMOVE_ITEM_FROM_GROUP') {
      const group = findItem(items, p.groupId);
      if (!group?.items?.some(child => child.id === p.itemId)) return state;
      return action.type === 'UPDATE_GROUP_ITEM'
        ? appReducer(state, {type:'UPDATE_ITEM', payload:{id:p.itemId, updates:p.updates}})
        : appReducer(state, {type:'REMOVE_ITEM', payload:p.itemId});
    }
    if (action.type === 'ADD_ITEM') items = p.parentId ? mapTree(items, i => i.id === p.parentId ? {...i, items:[...(i.items || []),p.item]} : i) : [...items,p.item];
    if (action.type === 'REMOVE_ITEM') items = mapTree(items, i => i.id === p ? null : i);
    if (action.type === 'UPDATE_ITEM' && conflictsWithRestoredRow(items, p.id, p.updates, p.layoutOptions)) return state;
    if (action.type === 'UPDATE_ITEM') items = mapTree(items, i => i.id === p.id ? {...i,...p.updates} : i);
    if (action.type === 'ADD_ITEM_TO_GROUP') items = mapTree(items, i => i.id === p.groupId ? {...i,items:[...(i.items || []),p.item]} : i);
    if (action.type === 'REORDER_GROUP_ITEMS') items = mapTree(items, i => i.id === p.groupId ? {...i,items:p.items} : i);
    if (action.type === 'COMBINE_SYSTEM_MONITOR') items = p.parentId
      ? mapTree(items, i => i.id === p.parentId ? {...i, items:p.items} : i)
      : p.items;
    return {...state, items, isDirty:true, selectedItemId:action.type === 'REMOVE_ITEM' ? (state.selectedItemId === p ? null : state.selectedItemId) : action.type === 'ADD_ITEM' ? (p.select === false ? null : p.item.id) : action.type === 'COMBINE_SYSTEM_MONITOR' ? p.selectedId : state.selectedItemId, history:{past:pushHistory(state),future:[]}};
  }
  if (action.type === 'MOVE_ITEM') {
    const item = findItem(state.items, action.payload.id);
    if (action.payload.target && findItem(state.items, action.payload.target)?.type !== "group") return state;
    if (!item || item.id === action.payload.target || findItem(item.items || [], action.payload.target)) return state;
    let items = mapTree(state.items, i => i.id === item.id ? null : i);
    // A side or a position only means something at the top level.
    const child = {...item};
    if (action.payload.target) for (const key of ['notchZone', 'position', 'studioPosition', 'studioGap']) delete child[key];
    items = action.payload.target ? mapTree(items, i => i.id === action.payload.target ? {...i,items:[...(i.items || []),child]} : i) : [...items,child];
    return {...state,items,isDirty:true,history:{past:pushHistory(state),future:[]}};
  }
  switch (action.type) {
    case ActionTypes.REORDER_ITEMS: {
      return {
        ...state,
        items: action.payload,
        isDirty: true,
        history: {
          past: pushHistory(state),
          future: [],
        },
      };
    }

    case ActionTypes.SELECT_ITEM:
      return {
        ...state,
        selectedItemId: action.payload,
      };

    case ActionTypes.DESELECT_ITEM:
      return {
        ...state,
        selectedItemId: null,
      };

    case ActionTypes.LOAD_ITEMS:
      return {
        ...state,
        items: action.payload,
        selectedItemId: null,
        isDirty: false,
        history: {
          past: [],
          future: [],
        },
      };

    case ActionTypes.UNDO: {
      const { past, future } = state.history;
      if (past.length === 0) return state;
      const previous = past[past.length - 1];
      const newPast = past.slice(0, past.length - 1);
      return {
        ...state,
        items: previous,
        selectedItemId: state.selectedItemId && findItem(previous, state.selectedItemId) ? state.selectedItemId : null,
        isDirty: true,
        history: {
          past: newPast,
          future: [...future, state.items],
        },
      };
    }

    case ActionTypes.REDO: {
      const { future } = state.history;
      if (future.length === 0) return state;
      const next = future[future.length - 1];
      const newFuture = future.slice(0, future.length - 1);
      return {
        ...state,
        items: next,
        selectedItemId: state.selectedItemId && findItem(next, state.selectedItemId) ? state.selectedItemId : null,
        isDirty: true,
        history: {
          past: pushHistory(state),
          future: newFuture,
        },
      };
    }


    default:
      return state;
  }
}

