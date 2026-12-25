// Small line icons for the editor's own controls. Widgets use WidgetSymbol.
const paths = {
  Studio: 'M4 5h16M4 12h16M4 19h16M8 3v4m8 3v4M9 17v4',
  Browse: 'M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z',
  Tips: 'M9 17c0-3-4-4-4-8a7 7 0 1 1 14 0c0 4-4 5-4 8zM10 21h4',
  Settings: 'm10 2 4 0 .7 2.5 2 .9 2.4-1.1 2 3.5-1.9 1.8.1 2.5 2 1.6-2 3.8-2.5-.7-2.1 1.4L14 21h-4l-.7-2.8-2.1-1.4-2.5.7-2-3.8 2-1.6.1-2.5-1.9-1.8 2-3.5 2.4 1.1 2-.9zM15.4 11.6a3.4 3.4 0 1 1-6.8 0 3.4 3.4 0 1 1 6.8 0',
  undo: 'M10 4L4 10l6 6M4 10h10a6 6 0 0 1 6 6v3',
  redo: 'M14 4l6 6-6 6M20 10H10a6 6 0 0 0-6 6v3',
  plus: 'M12 5v14M5 12h14',
  minus: 'M5 12h14',
  check: 'm5 12 5 5L20 6',
  close: 'M6 6l12 12M18 6 6 18',
  chevron: 'm9 5 7 7-7 7',
  more: 'M5 12h.01M12 12h.01M19 12h.01',
  search: 'M17 10a7 7 0 1 1-14 0 7 7 0 1 1 14 0Zm-2 5 6 6',
  eye: 'M2 12s3.5-6.5 10-6.5S22 12 22 12s-3.5 6.5-10 6.5S2 12 2 12ZM15 12a3 3 0 1 1-6 0 3 3 0 1 1 6 0',
  arrange: 'M4 4v16M20 4v16M8 9h8v6H8z',
  Appearance: 'M12 3a9 9 0 1 0 0 18c1.5 0 2-1 2-2 0-1.5-1-1.5-1-2.7 0-1 .8-1.8 2-1.8h2a4 4 0 0 0 4-4c0-4.2-4-7.5-9-7.5ZM7.5 12h.01M10 7.5h.01M15 7.5h.01',
  Notch: 'M3 5h4v3a3 3 0 0 0 3 3h4a3 3 0 0 0 3-3V5h4v14H3z',
  'Touch Bar': 'M4 7h16q2 0 2 2v6q0 2-2 2H4q-2 0-2-2V9q0-2 2-2M6 10v4m5-4v4m5-4v4',
  Permissions: 'M12 3l8 3v6c0 5-3.5 8-8 9.5C7.5 20 4 17 4 12V6zM9 12l2.2 2.2L15.5 10',
  Backup: 'M4 13v6h16v-6M12 3v12M7.5 10.5 12 15l4.5-4.5',
  More: 'M4 7h16M4 12h16M4 17h10',
};
export default function StudioIcon({name, size = 18}) {
  return <svg className="line-icon" width={size} height={size} viewBox="0 0 24 24" aria-hidden="true"><path d={paths[name]}/></svg>;
}
