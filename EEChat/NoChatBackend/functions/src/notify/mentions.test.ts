import { describe, expect, it } from 'vitest';

import { hasBroadcastMention, mentionedUserIds } from './mentions';

describe('mentionedUserIds', () => {
  it('collects unique ids', () => {
    expect(
      mentionedUserIds('<@01H0000000000000000000000A> and <@01H0000000000000000000000B> and <@01H0000000000000000000000A>'),
    ).toEqual(['01H0000000000000000000000A', '01H0000000000000000000000B']);
  });
});

describe('hasBroadcastMention', () => {
  it('detects channel broadcasts', () => {
    expect(hasBroadcastMention('heads up <!channel>')).toBe(true);
    expect(hasBroadcastMention('just text')).toBe(false);
  });
});
