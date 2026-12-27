/* eslint-disable react-refresh/only-export-components */
import { createContext, useContext, useReducer, useCallback, useEffect, useState, useMemo } from 'react';
import { createElement } from '../data/elementDefinitions.js';
import { spacingGap, nextSpacedPosition, itemWidth, combineLegacySystemMetrics, splitSystemMonitorMetrics } from '../utils/positionLayout.js';
import { ActionTypes as BaseActionTypes, appReducer, initialState, findItem, commitProfileItems, validGroupPath } from './appReducer.js';
import { everydayProfiles } from '../utils/everydayWorkspace.js';
import { needsSetup } from '../utils/widgetSetup.js';

const ActionTypes = {
  ...BaseActionTypes,
  CLEAR_NOTCH_WINGS: 'CLEAR_NOTCH_WINGS',
};

function studioAppReducer(state, action) {
  // Puts back layouts exactly as they were held, edits not yet applied and all.
  if (action.type === 'PROFILES_RESTORE') {
    const {profiles, profileId} = action.payload;
    return {...state, profiles, profileId, items: profiles[profileId].items, selectedItemId: null, history: {past: [], future: []}};
  }
  if (action.type === ActionTypes.CLEAR_NOTCH_WINGS) {
    const remaining = state.items.filter(item => !item.notchZone);
    if (remaining.length === state.items.length) return state;
    const next = appReducer(state, { type: BaseActionTypes.REORDER_ITEMS, payload: remaining });
    const removedSelected = state.selectedItemId && !findItem(remaining, state.selectedItemId);
    return removedSelected ? { ...next, selectedItemId: null } : next;
  }
  return appReducer(state, action);
}

// Create context
const AppContext = createContext(null);

// Provider component
export function AppProvider({ children }) {
  const [state, dispatch] = useReducer(studioAppReducer, initialState, base => {
    try {
      const saved = JSON.parse(localStorage.getItem('touchbar-studio-profiles'));
      if (saved?.default?.items) {
        const profiles = everydayProfiles(saved);
        return {...base, profiles, items:profiles.default.items};
      }
    } catch { /* Start from defaults if storage is damaged. */ }
    return base;
  });
  const [requestedPath, setGroupPath] = useState([]);
  const groupPath = useMemo(() => validGroupPath(state.items, requestedPath), [state.items, requestedPath]);
  if (groupPath.length !== requestedPath.length) setGroupPath(groupPath);
  const parentId = groupPath.at(-1);
  const currentItems = useMemo(()=>parentId ? (findItem(state.items,parentId)?.items || []) : state.items,[parentId,state.items]);
  const restoreWorkspace = useCallback(data => {setGroupPath([]); dispatch({type:'WORKSPACE_LOAD',payload:data});},[]);
  const restoreProfiles = useCallback((profiles, profileId) => {setGroupPath([]); dispatch({type:'PROFILES_RESTORE',payload:{profiles, profileId}});},[]);
  const applySavedCities = useCallback(changes => dispatch({type:'SAVED_CITIES',payload:changes}),[]);
  const profiles = useMemo(() => commitProfileItems(state.profiles, state.profileId, state.items), [state.profiles, state.profileId, state.items]);
  useEffect(() => {
    try { localStorage.setItem('touchbar-studio-profiles', JSON.stringify(profiles)); }
    catch { console.warn('Local preview storage is unavailable. Export a backup to keep edits.'); }
  }, [profiles]);
  // Actions
  // Selecting an item opens its settings, so only do that when it needs setting up.
  const addItem = useCallback((type, overrides = {}, targetParent = parentId, {select} = {}) => {
    const item = createElement(type, overrides);
    if (item) {
      const isWingItem = overrides?.notchZone === 'leftWing' || overrides?.notchZone === 'rightWing';
      const resolvedParent = isWingItem ? undefined : targetParent;
      if (isWingItem) {
        item.notchZone = overrides.notchZone;
        delete item.position;
        delete item.studioPosition;
        delete item.studioGap;
      } else {
        const siblings = resolvedParent === parentId ? currentItems : (resolvedParent ? findItem(state.items,resolvedParent)?.items || [] : state.items);
        const barSiblings = siblings.filter(sibling => !sibling.notchZone);
        const gap = spacingGap(barSiblings);
        if (gap !== null) {
          item.studioGap = gap;
          if (!Number.isFinite(item.studioPosition)) {
            const x = nextSpacedPosition(barSiblings,itemWidth(item),gap);
            if (x !== null) { item.studioPosition = x; item.width = itemWidth(item); }
          }
        }
      }
      dispatch({ type: ActionTypes.ADD_ITEM, payload: {item, parentId:resolvedParent, select:select ?? needsSetup(item)} });
    }
    return item;
  }, [parentId, currentItems, state.items]);

  const removeItem = useCallback((id) => {
    dispatch({ type: ActionTypes.REMOVE_ITEM, payload: id });
  }, []);

  const updateItem = useCallback((id, updates, layoutOptions) => {
    dispatch({ type: ActionTypes.UPDATE_ITEM, payload: { id, updates, layoutOptions } });
  }, []);

  const combineSystemMonitor = useCallback((id, options) => {
    const result = combineLegacySystemMetrics(currentItems, id, options);
    if (result) dispatch({type:'COMBINE_SYSTEM_MONITOR',payload:{...result,parentId}});
  }, [currentItems, parentId]);

  const splitSystemMonitor = useCallback((id, options) => {
    const result = splitSystemMonitorMetrics(currentItems, id, options);
    if (result) dispatch({type:'COMBINE_SYSTEM_MONITOR',payload:{...result,parentId}});
  }, [currentItems, parentId]);

  const reorderItems = useCallback((items) => {
    dispatch(parentId ? {type: ActionTypes.REORDER_GROUP_ITEMS, payload:{groupId:parentId,items}} : { type: ActionTypes.REORDER_ITEMS, payload: items });
  }, [parentId]);

  const reorderRootItems = useCallback((items) => {
    dispatch({ type: ActionTypes.REORDER_ITEMS, payload: items });
  }, []);

  const clearNotchWings = useCallback(() => {
    dispatch({ type: ActionTypes.CLEAR_NOTCH_WINGS });
  }, []);

  const selectItem = useCallback((id) => {
    dispatch({ type: ActionTypes.SELECT_ITEM, payload: id });
  }, []);

  const deselectItem = useCallback(() => {
    dispatch({ type: ActionTypes.DESELECT_ITEM });
  }, []);

  const undo = useCallback(() => {
    dispatch({ type: ActionTypes.UNDO });
  }, []);

  const redo = useCallback(() => {
    dispatch({ type: ActionTypes.REDO });
  }, []);

  const canUndo = state.history.past.length > 0;
  const canRedo = state.history.future.length > 0;

  const getSelectedItem = useCallback(() => {
    if (!state.selectedItemId) return null;
    return findItem(state.items, state.selectedItemId);
  }, [state.items, state.selectedItemId]);

  const value = useMemo(() => ({
    // State
    items: currentItems,
    rootItems: state.items,
    profiles,
    profileId: state.profileId,
    resolvePageId: state.resolvePageId,
    switchProfile: id => {setGroupPath([]); dispatch({type:'PROFILE_SWITCH',payload:id});},
    setProfiles: profiles => dispatch({type:'PROFILE_SET',payload:profiles}),
    restoreWorkspace,
    restoreProfiles,
    applySavedCities,
    groupPath,
    enterGroup: id => { deselectItem(); setGroupPath([...groupPath,id]); },
    leaveGroup: () => { deselectItem(); setGroupPath(groupPath.slice(0,-1)); },
    groupNames: groupPath.map(id => findItem(state.items,id)?.title || 'Submenu'),
    moveItem: (id,target) => dispatch({type:'MOVE_ITEM',payload:{id,target}}),
    selectedItemId: state.selectedItemId,
    canUndo,
    canRedo,
    isDirty: state.isDirty,

    // Actions
    addItem,
    removeItem,
    updateItem,
    combineSystemMonitor,
    splitSystemMonitor,
    reorderItems,
    reorderRootItems,
    clearNotchWings,
    selectItem,
    deselectItem,
    undo, redo, getSelectedItem,
    addProfile: choice => { setGroupPath([]); dispatch({type:'ADD_PROFILE',payload:choice}); },
  }), [currentItems, state, profiles, restoreWorkspace, restoreProfiles, applySavedCities, groupPath, deselectItem, canUndo, canRedo,
    addItem, removeItem, updateItem, combineSystemMonitor, splitSystemMonitor, reorderItems, reorderRootItems, clearNotchWings, selectItem, undo, redo, getSelectedItem]);

  return <AppContext.Provider value={value}>{children}</AppContext.Provider>;
}

const nothing = () => {};
/** Shows a layout without letting anything inside change it. */
export function TrialProvider({items, children}) {
  const app = useApp();
  const value = {...app, items, rootItems: items, groupPath: [], groupNames: [], selectedItemId: null,
    addItem: nothing, removeItem: nothing, updateItem: nothing, moveItem: nothing, reorderItems: nothing, reorderRootItems: nothing, clearNotchWings: nothing, selectItem: nothing};
  return <AppContext.Provider value={value}>{children}</AppContext.Provider>;
}

// Hook to use the context
export function useApp() {
  const context = useContext(AppContext);
  if (!context) {
    throw new Error('useApp must be used within an AppProvider');
  }
  return context;
}

export { ActionTypes };
