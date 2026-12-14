/* eslint-disable react-refresh/only-export-components */
import { createContext, useContext, useReducer, useCallback, useEffect, useState, useMemo } from 'react';
import { createElement, getElementDefinition } from '../data/elementDefinitions';
import { generateJSON, parseJSON } from '../utils/jsonGenerator';
import { restoreWorkspaceProfiles } from '../utils/workspaceValidation';
import {spacingGap,nextSpacedPosition,itemWidth,combineLegacySystemMetrics} from '../utils/positionLayout';
import { loadFromMTMR as loadFromMTMRFile, saveToMTMR as saveToMTMRFile, isServerRunning } from '../utils/mtmrFileSystem';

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
const loadAutoLoadPreference = () => {
  try { return JSON.parse(localStorage.getItem('mtmr-auto-load') ?? 'true'); }
  catch { return true; }
};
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
  activePreset: null, // Track which preset is currently loaded
  myPresets: [], // User's saved presets
  isDirty: false, // Track unsaved changes since last load/save
  mtmrItems: null, // Track what's currently in MTMR
  autoLoad: loadAutoLoadPreference(), // Auto-load items.json on startup
  history: {
    past: [],
    future: [],
  },
  settings: {
    autoSave: true,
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
  CLEAR_HISTORY: 'CLEAR_HISTORY',
  ADD_ITEM_TO_GROUP: 'ADD_ITEM_TO_GROUP',
  REMOVE_ITEM_FROM_GROUP: 'REMOVE_ITEM_FROM_GROUP',
  REORDER_GROUP_ITEMS: 'REORDER_GROUP_ITEMS',
  UPDATE_GROUP_ITEM: 'UPDATE_GROUP_ITEM',
  SET_ACTIVE_PRESET: 'SET_ACTIVE_PRESET',
  CLEAR_ACTIVE_PRESET: 'CLEAR_ACTIVE_PRESET',
  SAVE_MY_PRESET: 'SAVE_MY_PRESET',
  DELETE_MY_PRESET: 'DELETE_MY_PRESET',
  LOAD_MY_PRESETS: 'LOAD_MY_PRESETS',
  LOAD_FROM_MTM: 'LOAD_FROM_MTM',
  SAVE_TO_MTM: 'SAVE_TO_MTM',
  MARK_CLEAN: 'MARK_CLEAN',
  TOGGLE_AUTO_LOAD: 'TOGGLE_AUTO_LOAD',
};

// Reducer
function appReducer(state, action) {
  if (action.type === 'PROFILE_SWITCH') {
    const profiles = commitProfileItems(state.profiles, state.profileId, state.items);
    const profile = profiles[action.payload];
    if (!profile) return state;
    return {...state, profiles, profileId: action.payload, items:profile.items, selectedItemId:null, history:{past:[],future:[]}};
  }
  if (action.type === 'PROFILE_SET') return {...state, profiles:action.payload};
  if (action.type === 'WORKSPACE_LOAD') {
    const restored = restoreWorkspaceProfiles(action.payload);
    if (!restored) return state;
    const profiles = everydayProfiles(restored);
    return {...state, profiles, profileId:'default', resolvePageId:'fallback', resolvePageReady:true, items: profiles.default.items, selectedItemId:null, history:{past:[],future:[]}};
  }
  if (['ADD_ITEM', 'REMOVE_ITEM', 'UPDATE_ITEM', 'ADD_ITEM_TO_GROUP', 'REMOVE_ITEM_FROM_GROUP', 'REORDER_GROUP_ITEMS', 'UPDATE_GROUP_ITEM', 'COMBINE_SYSTEM_MONITOR'].includes(action.type)) {
    let items = state.items;
    const p = action.payload;
    if (action.type === 'ADD_ITEM') items = p.parentId ? mapTree(items, i => i.id === p.parentId ? {...i, items:[...(i.items || []),p.item]} : i) : [...items,p.item];
    if (action.type === 'REMOVE_ITEM') items = mapTree(items, i => i.id === p ? null : i);
    if (action.type === 'UPDATE_ITEM') items = mapTree(items, i => i.id === p.id ? {...i,...p.updates} : i);
    if (action.type === 'ADD_ITEM_TO_GROUP') items = mapTree(items, i => i.id === p.groupId ? {...i,items:[...(i.items || []),p.item]} : i);
    if (action.type === 'REORDER_GROUP_ITEMS') items = mapTree(items, i => i.id === p.groupId ? {...i,items:p.items} : i);
    if (action.type === 'COMBINE_SYSTEM_MONITOR') items = p.parentId
      ? mapTree(items, i => i.id === p.parentId ? {...i, items:p.items} : i)
      : p.items;
    if (action.type === 'MOVE_ITEM') return state;
    return {...state, items, isDirty:true, selectedItemId:action.type === 'REMOVE_ITEM' ? null : action.type === 'ADD_ITEM' ? p.item.id : action.type === 'COMBINE_SYSTEM_MONITOR' ? p.selectedId : state.selectedItemId, history:{past:[...state.history.past,state.items],future:[]}};
  }
  if (action.type === 'MOVE_ITEM') {
    const item = findItem(state.items, action.payload.id);
    if (!item || item.id === action.payload.target || findItem(item.items || [], action.payload.target)) return state;
    let items = mapTree(state.items, i => i.id === item.id ? null : i);
    items = action.payload.target ? mapTree(items, i => i.id === action.payload.target ? {...i,items:[...(i.items || []),item]} : i) : [...items,item];
    return {...state,items,isDirty:true,history:{past:[...state.history.past,state.items],future:[]}};
  }
  switch (action.type) {
    case ActionTypes.ADD_ITEM: {
      const newItems = [...state.items, action.payload];
      return {
        ...state,
        items: newItems,
        selectedItemId: action.payload.id,
        isDirty: true,
        history: {
          past: [...state.history.past, state.items],
          future: [],
        },
      };
    }

    case ActionTypes.REMOVE_ITEM: {
      const newItems = state.items.filter((item) => item.id !== action.payload);
      return {
        ...state,
        items: newItems,
        selectedItemId: state.selectedItemId === action.payload ? null : state.selectedItemId,
        isDirty: true,
        history: {
          past: [...state.history.past, state.items],
          future: [],
        },
      };
    }

    case ActionTypes.UPDATE_ITEM: {
      const newItems = state.items.map((item) =>
        item.id === action.payload.id ? { ...item, ...action.payload.updates } : item
      );
      return {
        ...state,
        items: newItems,
        isDirty: true,
        history: {
          past: [...state.history.past, state.items],
          future: [],
        },
      };
    }

    case ActionTypes.REORDER_ITEMS: {
      return {
        ...state,
        items: action.payload,
        isDirty: true,
        history: {
          past: [...state.history.past, state.items],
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
        isDirty: true,
        history: {
          past: newPast,
          future: [...future, state.items],
        },
      };
    }

    case ActionTypes.REDO: {
      const { past, future } = state.history;
      if (future.length === 0) return state;
      const next = future[future.length - 1];
      const newFuture = future.slice(0, future.length - 1);
      return {
        ...state,
        items: next,
        isDirty: true,
        history: {
          past: [...past, state.items],
          future: newFuture,
        },
      };
    }

    case ActionTypes.CLEAR_HISTORY:
      return {
        ...state,
        history: {
          past: [],
          future: [],
        },
      };

    case ActionTypes.ADD_ITEM_TO_GROUP: {
      const { groupId, item } = action.payload;
      const newItems = state.items.map((groupItem) => {
        if (groupItem.id === groupId && groupItem.type === 'group') {
          return {
            ...groupItem,
            items: [...(groupItem.items || []), item],
          };
        }
        return groupItem;
      });
      return {
        ...state,
        items: newItems,
        isDirty: true,
        history: {
          past: [...state.history.past, state.items],
          future: [],
        },
      };
    }

    case ActionTypes.REMOVE_ITEM_FROM_GROUP: {
      const { groupId, itemId } = action.payload;
      const newItems = state.items.map((groupItem) => {
        if (groupItem.id === groupId && groupItem.type === 'group') {
          return {
            ...groupItem,
            items: (groupItem.items || []).filter((item) => item.id !== itemId),
          };
        }
        return groupItem;
      });
      return {
        ...state,
        items: newItems,
        isDirty: true,
        history: {
          past: [...state.history.past, state.items],
          future: [],
        },
      };
    }

    case ActionTypes.REORDER_GROUP_ITEMS: {
      const { groupId, items: newGroupItems } = action.payload;
      const newItems = state.items.map((groupItem) => {
        if (groupItem.id === groupId && groupItem.type === 'group') {
          return {
            ...groupItem,
            items: newGroupItems,
          };
        }
        return groupItem;
      });
      return {
        ...state,
        items: newItems,
        isDirty: true,
        history: {
          past: [...state.history.past, state.items],
          future: [],
        },
      };
    }

    case ActionTypes.UPDATE_GROUP_ITEM: {
      const { groupId, itemId, updates } = action.payload;
      const newItems = state.items.map((groupItem) => {
        if (groupItem.id === groupId && groupItem.type === 'group') {
          return {
            ...groupItem,
            items: (groupItem.items || []).map((item) =>
              item.id === itemId ? { ...item, ...updates } : item
            ),
          };
        }
        return groupItem;
      });
      return {
        ...state,
        items: newItems,
        isDirty: true,
        history: {
          past: [...state.history.past, state.items],
          future: [],
        },
      };
    }

    case ActionTypes.SET_ACTIVE_PRESET:
      return {
        ...state,
        activePreset: action.payload,
      };

    case ActionTypes.CLEAR_ACTIVE_PRESET:
      return {
        ...state,
        activePreset: null,
      };

    case ActionTypes.SAVE_MY_PRESET: {
      const { key, name, items } = action.payload;
      const existingIndex = state.myPresets.findIndex((p) => p.key === key);
      let newMyPresets;
      if (existingIndex >= 0) {
        // Update existing preset
        newMyPresets = state.myPresets.map((p, i) =>
          i === existingIndex ? { key, name, items } : p
        );
      } else {
        // Add new preset
        newMyPresets = [...state.myPresets, { key, name, items }];
      }
      // Save to localStorage
      localStorage.setItem('mtmr-my-presets', JSON.stringify(newMyPresets));
      return {
        ...state,
        myPresets: newMyPresets,
        activePreset: { key, type: 'my-preset', name },
        isDirty: false,
      };
    }

    case ActionTypes.DELETE_MY_PRESET: {
      const newMyPresets = state.myPresets.filter((p) => p.key !== action.payload);
      localStorage.setItem('mtmr-my-presets', JSON.stringify(newMyPresets));
      return {
        ...state,
        myPresets: newMyPresets,
        activePreset: state.activePreset?.key === action.payload ? null : state.activePreset,
      };
    }

    case ActionTypes.LOAD_MY_PRESETS:
      return {
        ...state,
        myPresets: action.payload,
      };

    case ActionTypes.LOAD_FROM_MTM:
      return {
        ...state,
        items: action.payload,
        mtmrItems: JSON.parse(JSON.stringify(action.payload)), // Deep copy for comparison
        selectedItemId: null,
        activePreset: null,
        isDirty: false,
        history: {
          past: [],
          future: [],
        },
      };

    case ActionTypes.MARK_CLEAN:
      return {
        ...state,
        isDirty: false,
      };

    case ActionTypes.TOGGLE_AUTO_LOAD: {
      const newAutoLoad = !state.autoLoad;
      localStorage.setItem('mtmr-auto-load', JSON.stringify(newAutoLoad));
      return {
        ...state,
        autoLoad: newAutoLoad,
      };
    }

    default:
      return state;
  }
}

// Create context
const AppContext = createContext(null);

// Provider component
export function AppProvider({ children }) {
  const [state, dispatch] = useReducer(appReducer, initialState, base => {
    try {
      const saved = JSON.parse(localStorage.getItem('touchbar-studio-profiles'));
      if (saved?.default?.items) {
        const profiles = everydayProfiles(saved);
        return {...base, profiles, items:profiles.default.items, autoLoad:false};
      }
    } catch { /* Start from defaults if storage is damaged. */ }
    return {...base, autoLoad:false};
  });
  const [groupPath, setGroupPath] = useState([]);
  const parentId = groupPath.at(-1);
  const currentItems = useMemo(()=>parentId ? (findItem(state.items,parentId)?.items || []) : state.items,[parentId,state.items]);
  const restoreWorkspace = useCallback(data => {setGroupPath([]); dispatch({type:'WORKSPACE_LOAD',payload:data});},[]);
  const profiles = commitProfileItems(state.profiles, state.profileId, state.items);
  useEffect(() => {
    localStorage.setItem('touchbar-studio-profiles',JSON.stringify(commitProfileItems(state.profiles,state.profileId,state.items)));
  }, [state.items, state.profiles, state.profileId]);

  // Load items on mount: from MTMR (if autoLoad) or localStorage
  useEffect(() => {
    const loadInitialItems = async () => {
      if (state.profiles.default.items !== seed) { loadMyPresets(); return; }
      if (state.autoLoad) {
        // Try loading from MTMR items.json
        try {
          const serverRunning = await isServerRunning();
          if (serverRunning) {
            const result = await loadFromMTMRFile();
            if (result.success && result.data && result.data.length > 0) {
              const items = processMTMRItems(result.data);
              dispatch({ type: ActionTypes.LOAD_FROM_MTM, payload: items });
              // Skip localStorage fallback
              loadMyPresets();
              return;
            }
          }
        } catch (e) {
          console.error('Failed to auto-load from MTMR:', e);
        }
      }

      // Fallback: load from localStorage
      const saved = localStorage.getItem('mtmr-designer-items');
      if (saved) {
        try {
          const { items } = parseJSON(saved);
          if (items.length > 0) {
            dispatch({ type: ActionTypes.LOAD_ITEMS, payload: everydayProfiles({default:{items}}).default.items });
          }
        } catch (e) {
          console.error('Failed to load saved items:', e);
        }
      }

      loadMyPresets();
    };

    const loadMyPresets = () => {
      const savedPresets = localStorage.getItem('mtmr-my-presets');
      if (savedPresets) {
        try {
          const presets = JSON.parse(savedPresets);
          if (Array.isArray(presets) && presets.length > 0) {
            dispatch({ type: ActionTypes.LOAD_MY_PRESETS, payload: presets });
          }
        } catch (e) {
          console.error('Failed to load saved presets:', e);
        }
      }
    };

    loadInitialItems();
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Save to localStorage when items change
  useEffect(() => {
    if (state.settings.autoSave && state.items.length > 0) {
      const json = generateJSON(state.items);
      localStorage.setItem('mtmr-designer-items', json);
    }
  }, [state.items, state.settings.autoSave]);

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

  const reorderItems = useCallback((items) => {
    dispatch(parentId ? {type: ActionTypes.REORDER_GROUP_ITEMS, payload:{groupId:parentId,items}} : { type: ActionTypes.REORDER_ITEMS, payload: items });
  }, [parentId]);

  const selectItem = useCallback((id) => {
    dispatch({ type: ActionTypes.SELECT_ITEM, payload: id });
  }, []);

  const deselectItem = useCallback(() => {
    dispatch({ type: ActionTypes.DESELECT_ITEM });
  }, []);

  const loadItems = useCallback((items) => {
    dispatch({ type: ActionTypes.LOAD_ITEMS, payload: everydayProfiles({default:{items}}).default.items });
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

  const importJSON = useCallback((jsonString) => {
    const { items, error } = parseJSON(jsonString);
    if (error) {
      return { success: false, error };
    }
    dispatch({ type: ActionTypes.LOAD_ITEMS, payload: everydayProfiles({default:{items}}).default.items });
    return { success: true };
  }, []);

  const exportJSON = useCallback(() => {
    return generateJSON(state.items);
  }, [state.items]);

  const clearAll = useCallback(() => {
    dispatch({ type: ActionTypes.LOAD_ITEMS, payload: [] });
    dispatch({ type: ActionTypes.CLEAR_ACTIVE_PRESET });
  }, []);

  // Preset actions
  const setActivePreset = useCallback((preset) => {
    dispatch({ type: ActionTypes.SET_ACTIVE_PRESET, payload: preset });
  }, []);

  const clearActivePreset = useCallback(() => {
    dispatch({ type: ActionTypes.CLEAR_ACTIVE_PRESET });
  }, []);

  const saveMyPreset = useCallback((name) => {
    const key = `my-preset-${Date.now()}`;
    const items = state.items.map((item) => {
      // Strip IDs to create clean preset data
      const { id: _id, ...rest } = item;
      return rest;
    });
    dispatch({ type: ActionTypes.SAVE_MY_PRESET, payload: { key, name, items } });
    return key;
  }, [state.items]);

  const overwriteMyPreset = useCallback((key) => {
    const existing = state.myPresets.find((p) => p.key === key);
    if (!existing) return;
    const items = state.items.map((item) => {
      const { id: _id, ...rest } = item;
      return rest;
    });
    dispatch({ type: ActionTypes.SAVE_MY_PRESET, payload: { key, name: existing.name, items } });
  }, [state.items, state.myPresets]);

  const deleteMyPreset = useCallback((key) => {
    dispatch({ type: ActionTypes.DELETE_MY_PRESET, payload: key });
  }, []);

  const toggleAutoLoad = useCallback(() => {
    dispatch({ type: ActionTypes.TOGGLE_AUTO_LOAD });
  }, []);

  // Helper function to safely process MTMR items without recursion
  const processMTMRItems = useCallback((items, processedIds = new Set()) => {
    return items.map((item) => {
      // Generate unique ID if not present
      const id = item.id || `item-${Date.now()}-${Math.random().toString(36).substr(2, 9)}`;
      
      // Prevent infinite recursion by tracking processed items
      if (processedIds.has(id)) {
        console.warn('Duplicate item detected, skipping:', id);
        return null;
      }
      processedIds.add(id);

      // Get element definition
      const definition = getElementDefinition(item.type);
      
      // For unknown types, create a generic element preserving all properties
      if (!definition) {
        return {
          id,
          type: item.type,
          ...item,
        };
      }

      // Create element with default properties and overrides
      const element = {
        id,
        type: item.type,
        ...definition.defaultProps,
        ...item,
      };

      // Handle nested items (groups) separately to avoid recursion
      if (item.items && Array.isArray(item.items)) {
        element.items = processMTMRItems(item.items, processedIds);
      }

      return element;
    }).filter(Boolean);
  }, []);

  const loadFromMTMR = useCallback(async () => {
    try {
      // Check if server is running
      const serverRunning = await isServerRunning();
      if (!serverRunning) {
        return {
          success: false,
          error: 'MTMR Designer Server is not running. Please start the server and try again.'
        };
      }

      const result = await loadFromMTMRFile();
      if (result.success) {
        // Convert items to full items with IDs, handling nested structures safely
        const items = processMTMRItems(result.data);
        dispatch({ type: ActionTypes.LOAD_FROM_MTM, payload: items });
        return { success: true };
      } else {
        return { success: false, error: result.error };
      }
    } catch (error) {
      return { success: false, error: error.message };
    }
  }, [processMTMRItems]);

  const saveToMTMR = useCallback(async () => {
    try {
      const jsonContent = generateJSON(state.items);
      const result = await saveToMTMRFile(jsonContent);
      if (result.success) {
        dispatch({ type: ActionTypes.MARK_CLEAN });
        // Update mtmrItems after successful save
        dispatch({
          type: ActionTypes.LOAD_FROM_MTM,
          payload: JSON.parse(JSON.stringify(state.items))
        });
      }
      return result;
    } catch (error) {
      return { success: false, error: error.message };
    }
  }, [state.items]);

  // Helper function to compare items for deep equality
  const itemsEqual = useCallback((a, b) => {
    return JSON.stringify(a) === JSON.stringify(b);
  }, []);

  // Determine if save button should be enabled
  const shouldEnableSave = state.isDirty ||
    (state.mtmrItems !== null && !itemsEqual(state.items, state.mtmrItems));

  const value = {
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
    activePreset: state.activePreset,
    myPresets: state.myPresets,
    isDirty: state.isDirty,
    shouldEnableSave,
    autoLoad: state.autoLoad,

    // Actions
    addItem,
    removeItem,
    updateItem,
    combineSystemMonitor,
    reorderItems,
    selectItem,
    deselectItem,
    loadItems,
    undo,
    redo,
    getSelectedItem,
    importJSON,
    exportJSON,
    clearAll,
    setActivePreset,
    clearActivePreset,
    saveMyPreset,
    overwriteMyPreset,
    deleteMyPreset,
    loadFromMTMR,
    saveToMTMR,
    toggleAutoLoad,
  };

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
