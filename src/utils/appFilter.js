// The Dock widget's "App name pattern", judged as the Mac judges it (StudioStore.safeRegex).
const MAX_CHARACTERS = 128;
const NESTED_REPEAT = /\([^)]*[+*?][^)]*\)[+*?{]/;

export const TOO_LONG = `Use ${MAX_CHARACTERS} characters or fewer.`;
export const UNSAFE = 'Remove the *, +, ? or {…} right after the ( ) group. Repeating a repeat can freeze Brim.';
export const INVALID = 'This isn’t a valid pattern. Check for an unmatched ( ) or [ ], or a stray * + ? { }.';

// The Mac reads patterns with ICU, so JavaScript may only refuse one that uses nothing of ICU's own:
// (? groups such as (?i), a++, ^*, \ before 0 or a letter but b d s w, a range ending \b or \1, sets inside sets, [:, []…], --, emoji.
const ICU_ONLY = /\(\?(?![:=!])|[*+?}]\+|[$^][*+?{]|\\(?![bdsw])[a-z0]|-\\[b1-9]|\[:|\[\^?\]|\[(?:\\.|[^\\\]])*\[|--|[\ud800-\udfff]/i;

/** False only for a sure mistake. The Mac checks the rest at Apply. */
function mayBePattern(pattern) {
  if (ICU_ONLY.test(pattern)) return true;
  try { return Boolean(new RegExp(pattern)); } catch { return false; }
}

/** Why the Mac can't use this pattern, or null. An empty one is no filter at all. */
export function appFilterProblem(pattern) {
  if (typeof pattern !== 'string' || !pattern) return null;
  if ([...new Intl.Segmenter().segment(pattern)].length > MAX_CHARACTERS) return TOO_LONG;
  if (NESTED_REPEAT.test(pattern)) return UNSAFE;
  return mayBePattern(pattern) ? null : INVALID;
}

/** For Apply: names the Dock widget's filter when it is what would stop the layout being saved. */
export function dockFilterError(workspace) {
  const isUnusable = items => (items ?? []).some(item =>
    (item.type === 'dock' && appFilterProblem(item.filter) !== null) || isUnusable(item.items));
  for (const [id, profile] of Object.entries(workspace.profiles)) {
    if (![profile.items, profile.legacyItems, ...Object.values(profile.resolvePageLayouts ?? {})].some(isUnusable)) continue;
    const where = id !== 'default' && profile.name ? ` in “${profile.name}”` : '';
    return `The Dock widget’s app filter${where} can’t be used. Fix or clear its App name pattern, then Apply again.`;
  }
  return null;
}
