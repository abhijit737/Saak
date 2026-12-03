import { describe, expect, it } from 'vitest';

import { archiveFolderCandidates, isSlackDailyFile } from './archive-files';
import type { ChannelPlan } from './plan';

function channel(overrides: Partial<ChannelPlan> & Pick<ChannelPlan, 'slackId' | 'name'>): ChannelPlan {
  return {
    nochatId: '01H0000000000000000000000B',
    kind: 'public',
    archived: false,
    memberIds: [],
    createdAt: 0,
    ...overrides,
  };
}

describe('isSlackDailyFile', () => {
  it('accepts Slack date-named message files', () => {
    expect(isSlackDailyFile('2020-01-01.json')).toBe(true);
    expect(isSlackDailyFile('2026-08-23.json')).toBe(true);
  });

  it('rejects other files that sit in the same folder', () => {
    expect(isSlackDailyFile('canvas_in_the_conversation.json')).toBe(false);
    expect(isSlackDailyFile('users.json')).toBe(false);
    expect(isSlackDailyFile('2020-1-1.json')).toBe(false);
    expect(isSlackDailyFile('notes.txt')).toBe(false);
  });
});

describe('archiveFolderCandidates', () => {
  it('uses the channel name for a named channel', () => {
    expect(
      archiveFolderCandidates(channel({ slackId: 'C100', name: 'general' })),
    ).toEqual(['general', 'C100']);
  });

  it('falls back to the Slack id when the name is the id', () => {
    expect(
      archiveFolderCandidates(channel({ slackId: 'D400', name: 'D400' })),
    ).toEqual(['D400']);
  });
});
