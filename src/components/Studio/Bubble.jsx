import {useEffect, useEffectEvent, useLayoutEffect, useRef, useState} from 'react';

const MARGIN = 14;

/**
 * A small bubble that hangs under a widget and points at it. It stays beside its
 * widget while the bar changes shape, and closes when you click anywhere else.
 * For a widget on the real notch, `at.x` says how far along the window it is above.
 */
export default function Bubble({anchor, at, label, width = 316, onClose, children, focus = true, className = ''}) {
  const ref = useRef(null);
  // Escape hands the keyboard back to the widget. Anything else has already moved on.
  const returnsFocus = useRef(false);
  const [place, setPlace] = useState(null);
  const measure = useEffectEvent(() => {
    let center;
    let bottom;
    if (at) {
      center = at.x ?? window.innerWidth / 2;
      bottom = document.querySelector('.studio-header').getBoundingClientRect().bottom;
    } else {
      const rect = document.querySelector(anchor)?.getBoundingClientRect();
      if (!rect) return;
      center = rect.left + rect.width / 2;
      bottom = rect.bottom;
    }
    const left = Math.round(Math.max(MARGIN, Math.min(window.innerWidth - width - MARGIN, center - width / 2)));
    const top = Math.round(bottom + 18);
    const arrow = Math.round(Math.max(26, Math.min(width - 26, center - left)));
    setPlace(now => now && now.left === left && now.top === top && now.arrow === arrow && now.room === window.innerHeight ? now
      : {left, top, arrow, room: window.innerHeight});
  });
  useLayoutEffect(() => { measure(); });
  useEffect(() => {
    const again = () => measure();
    const editor = document.querySelector('.keyboard-stage');
    const observer = new ResizeObserver(again);
    if (editor) observer.observe(editor);
    window.addEventListener('resize', again);
    editor?.addEventListener('scroll', again, true);
    editor?.addEventListener('transitionend', again);
    return () => {
      observer.disconnect();
      window.removeEventListener('resize', again);
      editor?.removeEventListener('scroll', again, true);
      editor?.removeEventListener('transitionend', again);
    };
  }, []);
  const close = useEffectEvent(onClose);
  useEffect(() => {
    const outside = event => {
      if (ref.current?.contains(event.target) || event.target.closest?.('[data-tile-id], .context-menu, dialog, .studio-feedback')) return;
      close();
    };
    document.addEventListener('pointerdown', outside);
    return () => document.removeEventListener('pointerdown', outside);
  }, []);
  const ready = Boolean(place);
  useEffect(() => {
    if (!ready || !focus) return undefined;
    ref.current?.focus({preventScroll: true});
    return () => { if (returnsFocus.current) document.querySelector(anchor)?.focus({preventScroll: true}); };
  }, [ready, focus, anchor]);
  return <div ref={ref} className={'bubble glass ' + className} role="dialog" aria-label={label} tabIndex={-1}
    style={place ? {left: place.left, top: place.top, width, maxHeight: Math.max(180, place.room - place.top - MARGIN), '--arrow': place.arrow + 'px'} : {visibility: 'hidden', width}}
    onKeyDown={event => {
      if (event.key !== 'Escape' || event.defaultPrevented) return;
      event.preventDefault();
      event.stopPropagation();
      returnsFocus.current = true;
      onClose();
    }}>
    <div className="bubble-scroll">{children}</div>
  </div>;
}
