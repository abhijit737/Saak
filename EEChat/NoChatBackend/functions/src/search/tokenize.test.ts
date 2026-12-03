import { describe, expect, it } from 'vitest';

import { tokenizeMessageBody } from './tokenize';

describe('tokenizeMessageBody', () => {
  it('lowercases and splits words', () => {
    expect(tokenizeMessageBody('Hello Release Notes')).toEqual([
      'hello',
      'release',
      'notes',
    ]);
  });

  it('strips mention markup so the user id is still searchable', () => {
    const tokens = tokenizeMessageBody('see <@01H0000000000000000000000A> later');
    expect(tokens).toContain('see');
    expect(tokens).toContain('later');
  });

  it('drops single-character noise', () => {
    expect(tokenizeMessageBody('a b ok')).toEqual(['ok']);
  });
});
