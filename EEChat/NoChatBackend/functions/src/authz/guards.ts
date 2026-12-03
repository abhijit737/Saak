/**
 * Assertions used at the top of every callable Function.
 *
 * These exist so that a handler reads as a list of preconditions followed by the work,
 * rather than as work interleaved with checks. The interleaved version is how a check
 * ends up after the first write.
 */

import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';

import { REQUEST_LIMITS } from '../constants/limits';
import { ERROR_MESSAGES } from '../constants/patterns';
import { TOKEN_KEYS } from '../constants/wire-values';
import { can, type Authority } from './authority';
import type { CallerIdentity } from './authority';
import type { Permission } from './permissions';

/**
 * Extracts the authenticated caller, refusing unverified app instances.
 *
 * App Check is required rather than merely consulted. Without it these callables are
 * an open endpoint anybody can drive from a script, and the cost of an abused write
 * path is charged to us. Token consumption is deliberately not enabled: replay
 * protection would break the legitimate retry a client performs after a transient
 * failure.
 */
export function requireCaller(request: CallableRequest<unknown>): CallerIdentity {
  if (request.auth === undefined) {
    throw new HttpsError('unauthenticated', ERROR_MESSAGES.signInRequired);
  }
  if (request.app === undefined) {
    throw new HttpsError('failed-precondition', ERROR_MESSAGES.unverifiedApp);
  }
  return { uid: request.auth.uid, token: request.auth.token };
}

/**
 * Requires that the caller actually completed a second factor during this sign-in.
 *
 * Distinct from having one enrolled. Applied to the destructive administrative actions
 * rather than to everything: demanding a second factor to post a message would train
 * people to switch it off, while demanding one to remove a member or export history is
 * proportionate.
 */
export function requireRecentMultiFactor(caller: CallerIdentity): void {
  const firebaseClaims = caller.token[TOKEN_KEYS.firebase];
  const secondFactor =
    firebaseClaims !== null && typeof firebaseClaims === 'object'
      ? (firebaseClaims as Record<string, unknown>)[TOKEN_KEYS.signInSecondFactor]
      : undefined;

  if (typeof secondFactor !== 'string' || secondFactor.length === 0) {
    throw new HttpsError(
      'permission-denied',
      ERROR_MESSAGES.secondFactorRequired,
    );
  }
}

/**
 * Requires that [authority] holds [permission].
 *
 * The suspended case is reported separately, which is worth the extra branch:
 * "your organization is suspended" is actionable, whereas a bare permission error
 * sends an admin looking for a role problem that does not exist.
 */
export function requirePermission(
  authority: Authority,
  permission: Permission,
): void {
  if (can(authority, permission)) return;

  if (authority.organizationSuspended) {
    throw new HttpsError(
      'failed-precondition',
      ERROR_MESSAGES.organizationSuspended,
    );
  }
  throw new HttpsError(
    'permission-denied',
    `This action requires the ${permission} permission.`,
  );
}

/** Narrows an unknown callable payload to an object before reading fields off it. */
export function requireObject(data: unknown): Record<string, unknown> {
  if (data === null || typeof data !== 'object' || Array.isArray(data)) {
    throw new HttpsError('invalid-argument', ERROR_MESSAGES.bodyRequired);
  }
  return data as Record<string, unknown>;
}

/**
 * Reads a required non-empty string field.
 *
 * @param maxLength Upper bound, defaulting to {@link REQUEST_LIMITS.maxGenericStringLength}.
 *   Every string field needs one: an unbounded field is a way to make us store and
 *   re-serve arbitrary data.
 */
export function requireString(
  data: Record<string, unknown>,
  field: string,
  { maxLength = REQUEST_LIMITS.maxGenericStringLength }: { maxLength?: number } = {},
): string {
  const value = data[field];
  if (typeof value !== 'string' || value.length === 0) {
    throw new HttpsError('invalid-argument', `${field} must be a non-empty string.`);
  }
  if (value.length > maxLength) {
    throw new HttpsError(
      'invalid-argument',
      `${field} must be at most ${maxLength} characters.`,
    );
  }
  return value;
}

/** Reads a required identifier field in nochat's own id format. */
export function requireId(data: Record<string, unknown>, field: string): string {
  return requireString(data, field, { maxLength: REQUEST_LIMITS.maxIdLength });
}

/**
 * Reads an optional boolean field.
 *
 * Returns undefined when absent, which callers distinguish from `false`. A partial
 * settings update needs to tell "leave this alone" apart from "set this to false".
 */
export function optionalBoolean(
  data: Record<string, unknown>,
  field: string,
): boolean | undefined {
  const value = data[field];
  if (value === undefined) return undefined;
  if (typeof value !== 'boolean') {
    throw new HttpsError('invalid-argument', `${field} must be a boolean.`);
  }
  return value;
}

/** Reads a required boolean field. */
export function requireBoolean(
  data: Record<string, unknown>,
  field: string,
): boolean {
  const value = optionalBoolean(data, field);
  if (value === undefined) {
    throw new HttpsError('invalid-argument', `${field} must be a boolean.`);
  }
  return value;
}

/**
 * Reads an optional whole-number field within an inclusive range.
 *
 * Rejects a non-integer rather than rounding it. Silently accepting `90.5` days of
 * retention would store something nobody asked for.
 */
export function optionalInteger(
  data: Record<string, unknown>,
  field: string,
  { min, max }: { min: number; max: number },
): number | undefined {
  const value = data[field];
  if (value === undefined) return undefined;
  if (typeof value !== 'number' || !Number.isInteger(value)) {
    throw new HttpsError('invalid-argument', `${field} must be a whole number.`);
  }
  if (value < min || value > max) {
    throw new HttpsError(
      'invalid-argument',
      `${field} must be between ${min} and ${max}.`,
    );
  }
  return value;
}
