export const keys = {
  A:0,S:1,D:2,F:3,H:4,G:5,Z:6,X:7,C:8,V:9,B:11,Q:12,W:13,E:14,R:15,Y:16,T:17,
  O:31,U:32,I:34,P:35,L:37,J:38,K:40,N:45,M:46,
  1:18,2:19,3:20,4:21,5:23,6:22,7:26,8:28,9:25,0:29,
  Return:36,Tab:48,Space:49,Left:123,Right:124,Down:125,Up:126,
};
export const modifiers = {command:'⌘',option:'⌥',control:'⌃',shift:'⇧'};
export const storageKey = 'studio-shortcut-library';
export function library() {
  try {
    const data = JSON.parse(localStorage.getItem(storageKey));
    if (Array.isArray(data?.widgets)) return {enabled:data.enabled===true,widgets:data.widgets.filter(valid)};
  } catch { /* Start with an empty library if local data is unreadable. */ }
  return {enabled:false,widgets:[]};
}
export function valid(w) {
  return typeof w?.name==='string' && w.name.trim().length>0 && w.name.trim().length<=12 &&
    Object.hasOwn(keys,w.key) && Array.isArray(w.mods) && w.mods.length>0 && new Set(w.mods).size===w.mods.length &&
    w.mods.every(m=>Object.hasOwn(modifiers,m));
}
export function shortcut(w) {
  return w.mods.map(m=>modifiers[m]).join('')+' '+w.key;
}
export function button(w) {
  if (!valid(w)) throw new Error('Invalid shortcut');
  return {title:w.name.trim(),width:Math.max(58,24+w.name.trim().length*10),
    actions:[{trigger:'singleTap',action:'keyPress',keycode:keys[w.key],modifiers:[...w.mods]}]};
}
