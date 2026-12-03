/**
 * Invitation token minting and verification.
 *
 * Separated from the organization handlers because it is the one piece of
 * cryptography in the codebase, and cryptography wants to be in a small module with a
 * narrow surface rather than inlined among request validation.
 */

import { createHash, randomBytes, timingSafeEqual } from 'node:crypto';

import { INVITE_POLICY } from '../constants/limits';

/** The hash algorithm used to store a token digest. */
const TOKEN_HASH_ALGORITHM = 'sha256';

/** The encoding used for a token digest at rest. */
const TOKEN_HASH_ENCODING = 'hex';

/** A freshly minted invitation token, with the parts that get stored. */
export interface MintedInviteToken {
  /**
   * The token to email to the invited person.
   *
   * Returned exactly once and never persisted. Whoever holds it can join, so it is
   * treated like a password reset link.
   */
  readonly token: string;

  /**
   * The digest stored in Firestore in place of the token.
   *
   * If the database were ever exposed, stored tokens would be immediately usable to
   * join organizations. Digests are not.
   */
  readonly tokenHash: string;

  /** When the invitation stops being redeemable, milliseconds since epoch. */
  readonly expiresAt: number;
}

/** Mints an invitation token and its stored digest. */
export function mintInviteToken(now: number = Date.now()): MintedInviteToken {
  const token = randomBytes(INVITE_POLICY.tokenBytes).toString('base64url');
  return {
    token,
    tokenHash: hashToken(token),
    expiresAt: now + INVITE_POLICY.ttlMillis,
  };
}

/** Returns the stored digest for [token]. */
export function hashToken(token: string): string {
  return createHash(TOKEN_HASH_ALGORITHM).update(token).digest(TOKEN_HASH_ENCODING);
}

/**
 * Whether [presentedToken] matches [storedHash].
 *
 * Uses a constant-time comparison. A plain `===` on a secret leaks length and prefix
 * information through timing, which is free to get right here and awkward to retrofit
 * once the endpoint is in production.
 *
 * Returns false rather than throwing on a malformed stored hash, so that a corrupt
 * record fails closed.
 */
export function verifyInviteToken(
  presentedToken: string,
  storedHash: unknown,
): boolean {
  if (typeof storedHash !== 'string' || storedHash.length === 0) return false;

  const presented = createHash(TOKEN_HASH_ALGORITHM)
    .update(presentedToken)
    .digest();
  const stored = Buffer.from(storedHash, TOKEN_HASH_ENCODING);

  // Length is checked first because timingSafeEqual throws on a length mismatch. The
  // length of a digest is fixed and not secret, so this leaks nothing.
  if (stored.length !== presented.length) return false;
  return timingSafeEqual(stored, presented);
}
