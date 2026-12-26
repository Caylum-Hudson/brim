// The Liquid Glass slider: 0 is clear, 1 is tinted, null follows macOS.
const KEY = 'studio-glass-amount';
const OLD_KEY = 'studio-liquid-glass';
const SEND_EVERY = 50;

export const clampGlass = value => (Number.isFinite(value) ? Math.min(1, Math.max(0, value)) : null);

export function storeGlass(amount) {
  try {
    if (amount === null) localStorage.removeItem(KEY);
    else localStorage.setItem(KEY, String(amount));
  } catch { console.warn('Could not save local Studio preferences.'); }
}

// The old on/off switch moves over once: off is fully tinted, on follows macOS.
export function storedGlass() {
  try {
    const old = localStorage.getItem(OLD_KEY);
    if (old !== null) {
      if (old === 'off') storeGlass(1);
      localStorage.removeItem(OLD_KEY);
    }
    const kept = localStorage.getItem(KEY);
    return kept === null ? null : clampGlass(Number(kept));
  } catch { return null; }
}

// Keeps the slider and the Mac in step. Without a Mac that knows the slider, this browser keeps the value.
export function createGlassLink(send, setGlass, onError) {
  let native = false, value = null, timer = 0, sentAt = -SEND_EVERY, waiting = 0;
  // While dragging, the Mac hears at most one value every 50 ms, and always the last one.
  const push = amount => {
    value = amount;
    timer ||= setTimeout(() => {
      timer = 0;
      sentAt = performance.now();
      waiting += 1;
      send(value).then(
        reply => { waiting -= 1; adopt(reply); },
        error => { waiting -= 1; onError(error.message); },
      );
    }, Math.max(0, SEND_EVERY - (performance.now() - sentAt)));
  };
  const adopt = reply => {
    if (!('glassAmount' in reply) && !('systemGlassAmount' in reply)) return;
    native = true;
    let own = clampGlass(reply.glassAmount);
    // Anything kept here before the Mac could keep it moves over once.
    const kept = storedGlass();
    if (kept !== null) {
      storeGlass(null);
      if (own === null) { own = kept; push(kept); }
    }
    // A reply about an older position must not move the knob back.
    const busy = Boolean(timer || waiting);
    const system = clampGlass(reply.systemGlassAmount) ?? 0;
    setGlass(current => {
      const amount = busy ? current.amount : own;
      return amount === current.amount && system === current.system ? current : {amount, system};
    });
  };
  return {
    adopt,
    choose(amount) {
      setGlass(current => ({...current, amount}));
      if (native) push(amount);
      else storeGlass(amount);
    },
  };
}
