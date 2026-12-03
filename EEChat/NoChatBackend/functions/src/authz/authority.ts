/**
 * Resolving who a caller is and what they may do.
 *
 * Every callable Function begins by building an {@link Authority} here. The rule is
 * that a handler never reads `auth.token` or a member record itself: doing so is how
 * one handler ends up checking `deactivated` and another forgetting to.
 */

import { getDatabase } from 'firebase-admin/database';
import { HttpsError } from 'firebase-functions/v2/https';

import { MEMBER_FIELDS } from '../constants/field-keys';
import { ERROR_MESSAGES, PATTERNS } from '../constants/patterns';
import { DbPaths } from '../constants/paths';
import { REQUEST_LIMITS } from '../constants/limits';
import { CLAIM_KEYS, ROLE_VALUES } from '../constants/wire-values';
import {
  isBlockedWhileSuspended,
  isPermission,
  isRole,
  permissionsForRole,
  type Permission,
  type Role,
} from './permissions';

/** The resolved authority of one caller inside one organization. */
export interface Authority {
  /** The caller's user id. */
  readonly userId: string;
  /** The organization in scope, or null for platform staff. */
  readonly organizationId: string | null;
  /** The caller's role in that organization. */
  readonly role: Role;
  /** Permissions granted to this individual on top of their role. */
  readonly extraPermissions: ReadonlySet<Permission>;
  /** Whether the organization's writes are currently frozen. */
  readonly organizationSuspended: boolean;
}

/** The authenticated caller, extracted from a callable request. */
export interface CallerIdentity {
  /** Firebase user id. */
  readonly uid: string;
  /** Decoded ID token claims. */
  readonly token: Record<string, unknown>;
}

/** The raw shape of a member record in the Realtime Database. */
interface MemberRecord {
  /** Role wire value. */
  [MEMBER_FIELDS.role]?: unknown;
  /** Deactivation flag. */
  [MEMBER_FIELDS.deactivated]?: unknown;
  /** Individually granted permissions. */
  [MEMBER_FIELDS.extraPermissions]?: unknown;
}

/**
 * Decodes the individually granted permission set.
 *
 * Unknown names are dropped rather than causing a failure, so a permission removed
 * in a later release does not make existing member records unreadable.
 */
function decodeExtraPermissions(raw: unknown): ReadonlySet<Permission> {
  if (raw === null || typeof raw !== 'object') return new Set();

  const granted = new Set<Permission>();
  for (const [key, value] of Object.entries(raw as Record<string, unknown>)) {
    if (value === true && isPermission(key)) granted.add(key);
  }
  return granted;
}

/**
 * Builds the authority for a caller inside one organization.
 *
 * Throws rather than returning null. A caller who cannot be resolved has no business
 * proceeding, and making the failure an exception means a handler cannot accidentally
 * continue with an undefined authority.
 */
export async function resolveAuthority(
  caller: CallerIdentity,
  organizationId: string,
): Promise<Authority> {
  assertOrganizationId(organizationId);

  // Platform staff are refused organization-scoped authority outright. Their remit is
  // platform metadata, and letting the superadmin claim satisfy a tenant check would
  // turn one compromised staff account into access to every customer's messages.
  if (caller.token[CLAIM_KEYS.superadmin] === true) {
    throw new HttpsError(
      'permission-denied',
      ERROR_MESSAGES.platformStaffNoTenantAccess,
    );
  }

  const database = getDatabase();

  // Issued together. Sequentially these would double the latency of every call in
  // the API, since one is needed for the role and the other for the suspension flag.
  const [memberSnapshot, suspendedSnapshot] = await Promise.all([
    database.ref(DbPaths.member(organizationId, caller.uid)).get(),
    database.ref(DbPaths.orgSuspended(organizationId)).get(),
  ]);

  const member = memberSnapshot.val() as MemberRecord | null;

  // Both branches use the same message deliberately. A distinguishable response
  // would let an outsider enumerate which organizations a given user belongs to.
  if (member === null || member[MEMBER_FIELDS.deactivated] === true) {
    throw new HttpsError('permission-denied', ERROR_MESSAGES.notAMember);
  }

  // An unrecognised stored role degrades to the least privileged one, so a role added
  // by a newer deployment does not lock people out mid-rollout. It must never degrade
  // upward.
  const storedRole = member[MEMBER_FIELDS.role];
  const role: Role = isRole(storedRole) ? storedRole : ROLE_VALUES.member;

  // A superadmin value inside a tenant's member list should be impossible, since no
  // code path writes it. If it appears, something has tampered with the database and
  // the safe response is to refuse rather than to honour it.
  if (role === ROLE_VALUES.superadmin) {
    throw new HttpsError(
      'permission-denied',
      ERROR_MESSAGES.invalidMembershipRecord,
    );
  }

  return {
    userId: caller.uid,
    organizationId,
    role,
    extraPermissions: decodeExtraPermissions(member[MEMBER_FIELDS.extraPermissions]),
    organizationSuspended: suspendedSnapshot.val() === true,
  };
}

/**
 * Returns authority for a platform staff caller.
 *
 * Used only by the superadmin surface. Synchronous because the claim on the token is
 * the whole answer: there is no tenant membership to look up.
 */
export function resolvePlatformAuthority(caller: CallerIdentity): Authority {
  if (caller.token[CLAIM_KEYS.superadmin] !== true) {
    throw new HttpsError('permission-denied', 'Platform staff access required.');
  }
  return {
    userId: caller.uid,
    organizationId: null,
    role: ROLE_VALUES.superadmin,
    extraPermissions: new Set(),
    organizationSuspended: false,
  };
}

/** Whether [authority] holds [permission], accounting for suspension. */
export function can(authority: Authority, permission: Permission): boolean {
  if (authority.organizationSuspended && isBlockedWhileSuspended(permission)) {
    return false;
  }
  return (
    permissionsForRole(authority.role).has(permission) ||
    authority.extraPermissions.has(permission)
  );
}

/**
 * Asserts that [value] is a well-formed organization id.
 *
 * Organization ids are concatenated into database paths, so an unvalidated id
 * containing a slash or `..` would be a path traversal: it would let a caller point a
 * read or a write at a node of their choosing.
 */
export function assertOrganizationId(value: unknown): asserts value is string {
  if (typeof value !== 'string' || !PATTERNS.id.test(value)) {
    throw new HttpsError(
      'invalid-argument',
      ERROR_MESSAGES.organizationIdRequired,
    );
  }
}

/**
 * Asserts that [value] is a well-formed user id.
 *
 * Same path-injection concern as {@link assertOrganizationId}. User ids are not in
 * our own identifier format, since Firebase issues them, so the check is a character
 * class and a length bound rather than an exact shape.
 */
export function assertUserId(value: unknown): asserts value is string {
  const valid =
    typeof value === 'string' &&
    value.length > 0 &&
    value.length <= REQUEST_LIMITS.maxUserIdLength &&
    PATTERNS.userId.test(value);

  if (!valid) {
    throw new HttpsError('invalid-argument', ERROR_MESSAGES.userIdRequired);
  }
}
