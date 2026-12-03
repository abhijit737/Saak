import { describe, expect, it } from 'vitest';

import { generateId, messageIdFromSlackTs } from './ids';

/**
 * The exact pattern the database rules enforce on message and channel ids. If an
 * id generated here fails this, the Admin SDK will happily write it (it bypasses
 * rules) and a client will then be unable to reply to it, which is a confusing
 * failure to trace back.
 */
const RULES_ID_PATTERN = /^[0-9A-HJKMNP-TV-Z]{26}$/;

describe('generateId', () => {
  it('produces ids the database rules accept', () => {
    for (let index = 0; index < 200; index += 1) {
      expect(generateId()).toMatch(RULES_ID_PATTERN);
    }
  });

  it('sorts lexicographically in creation order', () => {
    // Realtime Database orders children by key, so message ordering is derived
    // from this property rather than from a sort on the client.
    const earlier = generateId(1_700_000_000_000);
    const later = generateId(1_700_000_001_000);
    expect(earlier < later).toBe(true);
  });

  it('stays monotonic within a single millisecond', () => {
    const at = 1_700_000_000_000;
    const ids = Array.from({ length: 50 }, () => generateId(at));
    const sorted = [...ids].sort();
    expect(ids).toEqual(sorted);
    expect(new Set(ids).size).toBe(ids.length);
  });

  it('does not collide across many calls', () => {
    const ids = new Set(Array.from({ length: 5000 }, () => generateId()));
    expect(ids.size).toBe(5000);
  });
});

describe('messageIdFromSlackTs', () => {
  it('produces ids the database rules accept', () => {
    const samples = [
      '1690000000.123456',
      '0.000001',
      '1503435956.000247',
      '1234567890.000000',
      '1690000000',
    ];
    for (const ts of samples) {
      expect(messageIdFromSlackTs(ts)).toMatch(RULES_ID_PATTERN);
    }
  });

  it('is deterministic, which is what makes a re-run idempotent', () => {
    // The property the whole import design rests on: an import that dies halfway
    // and is re-run overwrites the same rows instead of duplicating history.
    expect(messageIdFromSlackTs('1690000000.123456')).toBe(
      messageIdFromSlackTs('1690000000.123456'),
    );
  });

  it('orders imported messages chronologically', () => {
    const first = messageIdFromSlackTs('1690000000.000100');
    const second = messageIdFromSlackTs('1690000001.000100');
    expect(first < second).toBe(true);
  });

  it('distinguishes two messages in the same millisecond', () => {
    // Bursty integrations do post several messages inside one millisecond, and
    // collapsing them would silently lose messages.
    const first = messageIdFromSlackTs('1690000000.000100');
    const second = messageIdFromSlackTs('1690000000.000200');
    expect(first).not.toBe(second);
    expect(first < second).toBe(true);
  });

  it('keeps imported ids distinguishable from native ones', () => {
    // The marker at position 10 is what lets a client tell migrated history from
    // messages composed here, without consulting the record body.
    expect(messageIdFromSlackTs('1690000000.123456')[10]).toBe('S');
  });

  it('interleaves correctly with a native id from the same moment', () => {
    // After a migration, people keep talking. Imported history and new messages
    // share one ordering, so a reply written today must sort after history from
    // last year.
    const imported = messageIdFromSlackTs('1690000000.000000');
    const native = generateId(1_700_000_000_000);
    expect(imported < native).toBe(true);
  });

  it('tolerates a malformed timestamp without throwing', () => {
    // Export archives contain surprises. Refusing to parse one bad record should
    // not abort an import of a hundred thousand good ones.
    expect(messageIdFromSlackTs('not-a-timestamp')).toMatch(RULES_ID_PATTERN);
    expect(messageIdFromSlackTs('')).toMatch(RULES_ID_PATTERN);
  });
});
