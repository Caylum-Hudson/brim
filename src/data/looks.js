/** The notch looks, as Settings and first launch name them. */
export const LOOKS = [['glass', 'Glass'], ['dials', 'Dials'], ['blocks', 'Color Blocks'], ['classic', 'Classic']];

/** A look a backup or a website link may name, or null. */
export const knownLook = id => LOOKS.some(([look]) => look === id) ? id : null;

/** The look is the Mac's preference: a backup carries it, but it is never kept with the layout's settings. */
export const withoutLook = settings => {
  const next = {...settings};
  delete next.notchLook;
  return next;
};
