// Small line icons for editor navigation. The hardware preview keeps its native symbols.
const paths = {
  Studio: 'M4 5h16M4 12h16M4 19h16M8 3v4m8 3v4M9 17v4',
  Browse: 'M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z',
  Tips: 'M9 17c0-3-4-4-4-8a7 7 0 1 1 14 0c0 4-4 5-4 8zM10 21h4',
  Settings: 'm10 2 4 0 .7 2.5 2 .9 2.4-1.1 2 3.5-1.9 1.8.1 2.5 2 1.6-2 3.8-2.5-.7-2.1 1.4L14 21h-4l-.7-2.8-2.1-1.4-2.5.7-2-3.8 2-1.6.1-2.5-1.9-1.8 2-3.5 2.4 1.1 2-.9zM15.4 11.6a3.4 3.4 0 1 1-6.8 0 3.4 3.4 0 1 1 6.8 0',
  study: 'M12 6Q7 3 2 5v14q5-2 10 1 5-3 10-1V5q-5-2-10 1v14',
  work: 'M4 7h16q2 0 2 2v9q0 2-2 2H4q-2 0-2-2V9q0-2 2-2M8 7V4h8v3M2 12q10 4 20 0m-10 1v3',
  undo: 'M10 4L4 10l6 6M4 10h10a6 6 0 0 1 6 6v3',
  redo: 'M14 4l6 6-6 6M20 10H10a6 6 0 0 0-6 6v3',
  save: 'm5 12 5 5L20 6',
  bar: 'M4 6h16q2 0 2 2v8q0 2-2 2H4q-2 0-2-2V8q0-2 2-2M6 10v4m4-4v4m4-4v4m4-4v4',
};
export default function StudioIcon({name,size=18}) {
  return <svg width={size} height={size} viewBox="0 0 24 24" aria-hidden="true"><path d={paths[name]}/></svg>;
}
