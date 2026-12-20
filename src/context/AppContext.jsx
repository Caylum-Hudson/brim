/* eslint-disable react-refresh/only-export-components */
import { createContext, useContext, useReducer, useCallback, useEffect, useState, useMemo } from 'react';
import { createElement } from '../data/elementDefinitions.js';
import { spacingGap, nextSpacedPosition, itemWidth, combineLegacySystemMetrics, splitSystemMonitorMetrics } from '../utils/positionLayout.js';
import { ActionTypes, appReducer, initialState, findItem, commitProfileItems, validGroupPath } from './appReducer.js';
import { everydayProfiles } from '../utils/everydayWorkspace.js';

// Create context
const AppContext = createContext(null);

// Provider component
export function AppProvider({ children }) {
  const [state, dispatch] = useReducer(appReducer, initialState, base => {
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
  const profiles = useMemo(() => commitProfileItems(state.profiles, state.profileId, state.items), [state.profiles, state.profileId, state.items]);
  useEffect(() => {
    try { localStorage.setItem('touchbar-studio-profiles', JSON.stringify(profiles)); }
    catch { console.warn('Local preview storage is unavailable. Export a backup to keep edits.'); }
  }, [profiles]);
  // Actions
  const addItem = useCallback((type, overrides = {}, targetParent = parentId) => {
    const item = createElement(type, overrides);
    if (item) {
      const siblings = targetParent === parentId ? currentItems : (targetParent ? findItem(state.items,targetParent)?.items || [] : state.items);
      const gap = spacingGap(siblings);
      if (gap !== null) {
        item.studioGap = gap;
        if (!Number.isFinite(item.studioPosition)) {
          const x = nextSpacedPosition(siblings,itemWidth(item),gap);
          if (x !== null) { item.studioPosition = x; item.width = itemWidth(item); }
        }
      }
      dispatch({ type: ActionTypes.ADD_ITEM, payload: {item, parentId:targetParent} });
    }
    return item;
  }, [parentId, currentItems, state.items]);

  const removeItem = useCallback((id) => {
    dispatch({ type: ActionTypes.REMOVE_ITEM, payload: id });
  }, []);

  const updateItem = useCallback((id, updates) => {
    dispatch({ type: ActionTypes.UPDATE_ITEM, payload: { id, updates } });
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
    selectItem,
    deselectItem,
    undo, redo, getSelectedItem,
    addProfile: choice => { setGroupPath([]); dispatch({type:'ADD_PROFILE',payload:choice}); },
  }), [currentItems, state, profiles, restoreWorkspace, groupPath, deselectItem, canUndo, canRedo,
    addItem, removeItem, updateItem, combineSystemMonitor, splitSystemMonitor, reorderItems, selectItem, undo, redo, getSelectedItem]);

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
