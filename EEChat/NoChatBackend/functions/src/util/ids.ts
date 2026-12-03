/**
 * Identifier generation, server side.
 *
 * Produces the same 26-character Crockford base32 shape as `IdGenerator` in
 * `nochat_core`, because the security rules validate ids against
 * {@link PATTERNS.id}. A server-minted id in any other format would be accepted
 * here, since the Admin SDK bypasses rules, and then rejected when a client tried to
 * reply to it.
 */

import { randomBytes } from 'node:crypto';

import { ID_FORMAT } from '../constants/patterns';

/**
 * The millisecond the last identifier was generated in.
 *
 * Module-level rather than per-call state, so that identifiers created within the
 * same millisecond can be made monotonic. Realtime Database orders children by key
 * and message ordering is derived from that, so losing monotonicity would let two
 * messages sent in the same instant appear in the wrong order.
 */
let lastTimestampMillis = -1;

/** The random component of the last identifier, as base32 digit values. */
let lastRandomDigits: number[] = [];

/**
 * Encodes a millisecond timestamp as the fixed-width prefix of an identifier.
 *
 * Fixed width matters more than it appears: a variable-width encoding would break
 * lexicographic ordering at every digit boundary, and ordering is the whole reason
 * for this format.
 */
function encodeTimestamp(millis: number): string {
  const digits = new Array<number>(ID_FORMAT.timestampChars).fill(0);
  let remaining = millis;
  for (let index = ID_FORMAT.timestampChars - 1; index >= 0; index -= 1) {
    digits[index] = remaining % ID_FORMAT.radix;
    remaining = Math.floor(remaining / ID_FORMAT.radix);
  }
  return digits.map((digit) => ID_FORMAT.alphabet[digit]).join('');
}

/**
 * Adds one to the random component, treating it as a base32 integer.
 *
 * Carries from the least significant digit upward, so repeated calls inside one
 * millisecond still sort in the order they were made.
 */
function incrementRandomDigits(): void {
  for (let index = ID_FORMAT.randomChars - 1; index >= 0; index -= 1) {
    const current = lastRandomDigits[index] ?? 0;
    if (current < ID_FORMAT.radix - 1) {
      lastRandomDigits[index] = current + 1;
      return;
    }
    lastRandomDigits[index] = 0;
  }
}

/**
 * Encodes a non-negative integer as a fixed number of base32 digits.
 *
 * Truncates from the left if the value does not fit, which is acceptable for the
 * sub-millisecond components it is used for: the leading timestamp already
 * establishes ordering, and these digits only need to distinguish siblings.
 */
function encodeFixedWidth(value: number, width: number): string {
  let remaining = value;
  const digits: string[] = [];
  for (let index = 0; index < width; index += 1) {
    digits.unshift(ID_FORMAT.alphabet[remaining % ID_FORMAT.radix] ?? '0');
    remaining = Math.floor(remaining / ID_FORMAT.radix);
  }
  return digits.join('');
}

/**
 * Returns a new identifier.
 *
 * @param at Overrides the clock, for tests and for encoding a known time.
 */
export function generateId(at: number = Date.now()): string {
  if (at === lastTimestampMillis) {
    incrementRandomDigits();
  } else {
    lastTimestampMillis = at;
    const bytes = randomBytes(ID_FORMAT.randomChars);
    lastRandomDigits = Array.from(bytes, (byte) => byte % ID_FORMAT.radix);
  }
  return (
    encodeTimestamp(at) +
    lastRandomDigits.map((digit) => ID_FORMAT.alphabet[digit]).join('')
  );
}

/** Characters reserved for the sub-millisecond remainder of a Slack timestamp. */
const SLACK_REMAINDER_CHARS = 2;

/**
 * Characters carrying the full Slack timestamp.
 *
 * Chosen so that the timestamp prefix, the provenance marker, the remainder and this
 * field together come to exactly {@link ID_FORMAT.totalChars}.
 */
const SLACK_TIMESTAMP_CHARS =
  ID_FORMAT.totalChars -
  ID_FORMAT.timestampChars -
  1 -
  SLACK_REMAINDER_CHARS;

/** Microseconds in a millisecond, for splitting a Slack timestamp. */
const MICROS_PER_MILLI = 1000;

/** Microseconds in a second. */
const MICROS_PER_SECOND = 1_000_000;

/**
 * Derives a message id from a Slack `ts` value such as `1690000000.123456`.
 *
 * Slack's `ts` is both the timestamp and the unique key of a message, so basing the
 * id on it makes an import idempotent: re-running an import that died halfway
 * overwrites the same rows instead of duplicating history. Imports of tens of
 * thousands of messages do fail halfway, and duplicated history is unrecoverable
 * without manual surgery.
 *
 * The leading characters still encode the time, so imported messages interleave
 * correctly with anything written natively afterwards. The result is exactly
 * {@link ID_FORMAT.totalChars} characters from the alphabet the rules accept, so an
 * imported message is a legal reply target.
 *
 * Never throws. Export archives contain surprises, and refusing one malformed record
 * should not abort an import of a hundred thousand good ones.
 */
export function messageIdFromSlackTs(slackTs: string): string {
  const [secondsPart = '0', microsPart = '0'] = slackTs.split('.');
  const seconds = Number.parseInt(secondsPart, 10) || 0;
  const micros =
    Number.parseInt(microsPart.padEnd(6, '0').slice(0, 6), 10) || 0;
  const millis = seconds * MICROS_PER_MILLI + Math.floor(micros / MICROS_PER_MILLI);

  // The sub-millisecond remainder distinguishes two Slack messages written in the
  // same millisecond, which does happen with bursty integrations. Collapsing them
  // would silently lose messages.
  const remainder = encodeFixedWidth(
    micros % MICROS_PER_MILLI,
    SLACK_REMAINDER_CHARS,
  );
  const fullTimestamp = encodeFixedWidth(
    seconds * MICROS_PER_SECOND + micros,
    SLACK_TIMESTAMP_CHARS,
  );

  return `${encodeTimestamp(millis)}${ID_FORMAT.importedMarker}${remainder}${fullTimestamp}`;
}
