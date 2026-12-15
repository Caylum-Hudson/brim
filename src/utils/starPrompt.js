export const STAR_PROMPT_KEY = 'studio-star-prompt';
export const GITHUB_REPO_URL = 'https://github.com/Caylum-Hudson/touch-bar-studio';

export const DAY_MS = 24 * 60 * 60 * 1000;
export const MIN_DAYS_BEFORE_PROMPT = 3;
export const MIN_SAVES_AFTER_DAYS = 2;
export const MIN_SAVES_WITHOUT_WAIT = 5;
export const SNOOZE_DAYS = 30;

function validTimestamp(value, fallback) {
  return typeof value === 'number' && Number.isFinite(value) && value >= 0 ? value : fallback;
}

function validCount(value) {
  return typeof value === 'number' && Number.isInteger(value) && value >= 0 ? value : 0;
}

export function parseStarPromptState(raw, now = Date.now()) {
  const fallback = { firstSeenAt: now, saves: 0, dismissedUntil: 0, permanent: false };
  if (!raw || typeof raw !== 'string') return fallback;
  try {
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return fallback;
    return {
      firstSeenAt: validTimestamp(parsed.firstSeenAt, now),
      saves: validCount(parsed.saves),
      dismissedUntil: validTimestamp(parsed.dismissedUntil, 0),
      permanent: parsed.permanent === true,
    };
  } catch {
    return fallback;
  }
}

export function recordStarPromptSave(state, now = Date.now()) {
  const current = state || { firstSeenAt: now, saves: 0, dismissedUntil: 0, permanent: false };
  return {
    ...current,
    firstSeenAt: validTimestamp(current.firstSeenAt, now),
    saves: validCount(current.saves) + 1,
  };
}

export function shouldShowStarPrompt(state, now = Date.now()) {
  if (!state || state.permanent) return false;
  if (now < validTimestamp(state.dismissedUntil, 0)) return false;
  const saves = validCount(state.saves);
  if (saves >= MIN_SAVES_WITHOUT_WAIT) return true;
  const elapsed = now - validTimestamp(state.firstSeenAt, now);
  return elapsed >= MIN_DAYS_BEFORE_PROMPT * DAY_MS && saves >= MIN_SAVES_AFTER_DAYS;
}

export function snoozeStarPrompt(state, now = Date.now()) {
  const current = state || { firstSeenAt: now, saves: 0, dismissedUntil: 0, permanent: false };
  return {
    ...current,
    dismissedUntil: now + SNOOZE_DAYS * DAY_MS,
  };
}

export function completeStarPrompt(state, now = Date.now()) {
  const current = state || { firstSeenAt: now, saves: 0, dismissedUntil: 0, permanent: false };
  return {
    ...current,
    permanent: true,
  };
}
