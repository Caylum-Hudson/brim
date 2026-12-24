import {useEffect, useRef} from 'react';

export default function LibrarySearch({label, query, setQuery, modalOpen = false}) {
  const input = useRef(null);
  useEffect(() => {
    function find(event) {
      if (modalOpen || document.querySelector('dialog[open]')) return;
      if (event.defaultPrevented || event.altKey || event.shiftKey ||
          !(event.metaKey || event.ctrlKey) || event.key.toLowerCase() !== 'f') return;
      event.preventDefault();
      input.current?.focus();
      input.current?.select();
    }
    window.addEventListener('keydown', find);
    return () => window.removeEventListener('keydown', find);
  }, [modalOpen]);
  return <label className="widget-search">
    <svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="10" cy="10" r="7"/><path d="m15 15 6 6"/></svg>
    <input ref={input} type="search" aria-label={label} aria-keyshortcuts="Meta+F Control+F"
      placeholder={label} value={query} onChange={e=>setQuery(e.target.value)}
      onKeyDown={e=>{
        if (e.key !== 'Escape' || e.nativeEvent.isComposing) return;
        e.preventDefault();
        if (query) setQuery(''); else e.target.blur();
      }}/>
    {!query && <kbd aria-hidden="true">⌘F</kbd>}
  </label>;
}
