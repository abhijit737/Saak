/**
 * Options and argument readers shared by every callable Function.
 *
 * Each handler used to repeat its own `{ region: 'us-central1', enforceAppCheck: true }`
 * and its own organization-and-user extraction. Repetition in a deployment option is
 * worse than ordinary duplication: a handler that is accidentally missing
 * `enforceAppCheck` is an open endpoint, and nothing about the code looks wrong.
 */

import type { CallableOptions } from 'firebase-functions/v2/https';

import { REQUEST_LIMITS, RUNTIME } from '../constants/limits';
import {
  assertOrganizationId,
  assertUserId,
} from '../authz/authority';
import { requireString } from '../authz/guards';

/**
 * Options for an ordinary callable.
 *
 * `enforceAppCheck` is on for all of them. Without it these endpoints can be driven
 * from any script, and the cost of an abused write path is charged to us.
 */
export const CALLABLE_OPTIONS: CallableOptions = {
  region: RUNTIME.region,
  enforceAppCheck: true,
  maxInstances: RUNTIME.maxInstances,
  timeoutSeconds: RUNTIME.defaultTimeoutSeconds,
};

/**
 * Options for a callable that reads and plans a migration.
 *
 * Longer timeout and more memory, because parsing a large workspace export's
 * reference files is measured in seconds and tens of megabytes. Kept separate so the
 * ordinary endpoints are not provisioned for the worst case, which would be paid for
 * on every invocation.
 */
export const MIGRATION_CALLABLE_OPTIONS: CallableOptions = {
  region: RUNTIME.region,
  enforceAppCheck: true,
  maxInstances: RUNTIME.maxInstances,
  timeoutSeconds: RUNTIME.migrationTimeoutSeconds,
  memory: RUNTIME.migrationMemory,
};

/** The standard field name carrying the organization in scope. */
export const FIELD_ORGANIZATION_ID = 'organizationId';

/** The standard field name carrying the user being acted upon. */
export const FIELD_USER_ID = 'userId';

/**
 * Reads and validates the organization id from a callable payload.
 *
 * Validated before it is used, because organization ids are concatenated into
 * database paths and an id containing a slash or `..` would be a path traversal.
 */
export function readOrganizationId(data: Record<string, unknown>): string {
  const organizationId = requireString(data, FIELD_ORGANIZATION_ID, {
    maxLength: REQUEST_LIMITS.maxIdLength,
  });
  assertOrganizationId(organizationId);
  return organizationId;
}

/** Reads and validates the target user id from a callable payload. */
export function readTargetUserId(data: Record<string, unknown>): string {
  const userId = requireString(data, FIELD_USER_ID, {
    maxLength: REQUEST_LIMITS.maxUserIdLength,
  });
  assertUserId(userId);
  return userId;
}
