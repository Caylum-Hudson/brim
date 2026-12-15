import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import {
  DAY_MS,
  MIN_DAYS_BEFORE_PROMPT,
  MIN_SAVES_WITHOUT_WAIT,
  SNOOZE_DAYS,
  completeStarPrompt,
  parseStarPromptState,
  recordStarPromptSave,
  shouldShowStarPrompt,
  snoozeStarPrompt,
} from './starPrompt.js';

describe('starPrompt', () => {
  const t0 = 1_700_000_000_000;

  it('never shows on first install or corrupt storage', () => {
    assert.equal(shouldShowStarPrompt(parseStarPromptState(null, t0), t0), false);
    assert.equal(shouldShowStarPrompt(parseStarPromptState('{broken', t0), t0), false);
    assert.equal(shouldShowStarPrompt(parseStarPromptState('[]', t0), t0), false);
  });

  it('shows after enough days and a couple of saves', () => {
    let state = parseStarPromptState(null, t0);
    state = recordStarPromptSave(state, t0);
    assert.equal(shouldShowStarPrompt(state, t0 + MIN_DAYS_BEFORE_PROMPT * DAY_MS), false);

    state = recordStarPromptSave(state, t0 + DAY_MS);
    assert.equal(shouldShowStarPrompt(state, t0 + 2 * DAY_MS), false);
    assert.equal(shouldShowStarPrompt(state, t0 + MIN_DAYS_BEFORE_PROMPT * DAY_MS), true);
  });

  it('shows after enough saves even within the first days', () => {
    let state = parseStarPromptState(null, t0);
    for (let i = 0; i < MIN_SAVES_WITHOUT_WAIT - 1; i += 1) {
      state = recordStarPromptSave(state, t0 + i * 1000);
      assert.equal(shouldShowStarPrompt(state, t0 + i * 1000), false);
    }
    state = recordStarPromptSave(state, t0 + 10_000);
    assert.equal(shouldShowStarPrompt(state, t0 + 10_000), true);
  });

  it('snoozes for 30 days and reappears only after snooze expires', () => {
    let state = parseStarPromptState(null, t0);
    for (let i = 0; i < MIN_SAVES_WITHOUT_WAIT; i += 1) state = recordStarPromptSave(state, t0);
    assert.equal(shouldShowStarPrompt(state, t0), true);

    const snoozed = snoozeStarPrompt(state, t0);
    assert.equal(shouldShowStarPrompt(snoozed, t0 + (SNOOZE_DAYS - 1) * DAY_MS), false);
    assert.equal(shouldShowStarPrompt(snoozed, t0 + SNOOZE_DAYS * DAY_MS), true);
  });

  it('permanently suppresses the prompt once starred or opted out', () => {
    let state = parseStarPromptState(null, t0);
    for (let i = 0; i < MIN_SAVES_WITHOUT_WAIT; i += 1) state = recordStarPromptSave(state, t0);
    const done = completeStarPrompt(state, t0);
    assert.equal(shouldShowStarPrompt(done, t0 + 365 * DAY_MS), false);
  });
});
