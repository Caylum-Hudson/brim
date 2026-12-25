import palettes from '../data/palettes.json' with {type:'json'};
export {palettes};

const clamp = value => Math.max(0, Math.min(255, Math.round(value)));
const parseHex = value => {
  let hex = /^#([0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})$/i.exec(value || '')?.[1];
  if (!hex) return [20, 21, 29];
  // Older workspaces also allow shorthand RGB and RGBA. Match native hue and luma.
  if (hex.length <= 4) hex = [...hex].map(digit => digit + digit).join('');
  return [0, 2, 4].map(index => parseInt(hex.slice(index, index + 2), 16));
};
const toHex = rgb => `#${rgb.map(channel => clamp(channel).toString(16).padStart(2, '0')).join('')}`;
const mix = (color, target, amount) => toHex(parseHex(color).map((channel, index) => channel * (1 - amount) + target[index] * amount));
const luminance = color => parseHex(color).map(value => value / 255).map(value => value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4).reduce((sum, value, index) => sum + value * [0.2126, 0.7152, 0.0722][index], 0);
const contrast = (a, b) => {
  const [lighter, darker] = [luminance(a), luminance(b)].sort((first, second) => second - first);
  return (lighter + 0.05) / (darker + 0.05);
};
const foreground = color => contrast(color, '#000000') >= contrast(color, '#ffffff') ? '#000000' : '#ffffff';
const readableAccent = (accent, background) => {
  if (contrast(accent, background) >= 4.5) return accent;
  const target = foreground(background) === '#000000' ? [0, 0, 0] : [255, 255, 255];
  for (let amount = 0.1; amount <= 1; amount += 0.1) {
    const adjusted = mix(accent, target, amount);
    if (contrast(adjusted, background) >= 4.5) return adjusted;
  }
  return toHex(target);
};
const hue = color => {
  const [red, green, blue] = parseHex(color).map(value => value / 255);
  const max = Math.max(red, green, blue), min = Math.min(red, green, blue), delta = max - min;
  if (!delta) return 0;
  const raw = max === red ? (green - blue) / delta : max === green ? (blue - red) / delta + 2 : (red - green) / delta + 4;
  return (raw * 60 + 360) % 360;
};

export function themeTokens(background, accent) {
  const bg = /^#(?:[0-9a-f]{6})$/i.test(background || '') ? background : '#14151d';
  const primary = /^#(?:[0-9a-f]{6})$/i.test(accent || '') ? accent : '#a78bfa';
  const textColor = foreground(bg);
  const light = textColor === '#000000';
  const target = light ? [0, 0, 0] : [255, 255, 255];
  const accentText = foreground(primary);
  const surface = mix(bg, [255,255,255], light ? 0.82 : 0.055);
  const defaultRaised = mix(bg, target, light ? 0.055 : 0.105);
  const surfaceRaised = contrast(textColor, defaultRaised) >= 4.5
    ? defaultRaised
    : mix(bg, light ? [255, 255, 255] : [0, 0, 0], 0.12);
  const mutedCandidate = light ? '#626572' : '#b9bac4';
  const mutedColor = contrast(mutedCandidate, bg) >= 4.5 && contrast(mutedCandidate, surfaceRaised) >= 4.5 ? mutedCandidate : textColor;
  return {
    '--studio-bg': bg,
    '--studio-surface': surface,
    '--studio-surface-raised': surfaceRaised,
    '--studio-input': mix(bg, target, light ? 0.025 : 0.07),
    '--studio-text': textColor,
    '--studio-danger': light ? '#a32e21' : '#ffad9f',
    '--studio-warning': light ? '#953b06' : '#ffcb88',
    '--studio-muted': mutedColor,
    '--studio-border': light ? '#1924391b' : '#ffffff21',
    '--studio-sep': light ? 'rgba(40, 35, 31, 0.10)' : 'rgba(255, 255, 255, 0.09)',
    '--studio-control-border': light ? 'rgba(40, 35, 31, 0.15)' : 'rgba(255, 255, 255, 0.15)',
    '--studio-control-border-strong': light ? 'rgba(40, 35, 31, 0.25)' : 'rgba(255, 255, 255, 0.24)',
    '--studio-accent': primary,
    '--studio-accent-text-color': readableAccent(primary, bg),
    '--studio-accent-soft': `${primary}24`,
    '--studio-accent-border': `${primary}80`,
    '--studio-accent-text': accentText,
    '--studio-primary-text': accentText,
    '--studio-accent-icon-rotation': `${Math.round(hue(primary) - 265)}deg`,
  };
}

// Both renderers use the same swatches. Keep the legacy hex fields in exported workspaces.
export function paletteFor(settings = {}) {
  const exact = palettes.find(p => p.id === settings.palette);
  if (exact) return exact;
  if (luminance(settings.background) > 0.45) return palettes.find(p => p.id === 'daybreak');
  const angle = hue(settings.accent);
  return palettes.find(p => p.id === (angle >= 245 && angle <= 320 ? 'iris' : 'tide'));
}

export function withPalette(settings, palette = paletteFor(settings)) {
  return {...settings, palette:palette.id, background:palette.background, accent:palette.accent, image:null};
}

export function paletteTokens(palette) {
  const base = themeTokens(palette.background, palette.accent);
  return {
    ...base,
    ...(palette.surface ? {'--studio-surface': palette.surface} : null),
    ...(palette.raised ? {'--studio-surface-raised': palette.raised} : null),
    ...(palette.input ? {'--studio-input': palette.input} : null),
    '--studio-muted': palette.muted,
    '--studio-border': palette.border,
    '--notch-rim': palette.rim,
    '--notch-wing': palette.wing,
    '--notch-end': palette.end,
    '--piece-left-1': palette.pieceLeft[0],
    '--piece-left-2': palette.pieceLeft[1],
    '--piece-middle': palette.pieceMiddle[0],
    '--piece-right-1': palette.pieceRight[0],
    '--piece-right-2': palette.pieceRight[1],
    '--piece-right-rim': palette.pieceRightRim,
  };
}
