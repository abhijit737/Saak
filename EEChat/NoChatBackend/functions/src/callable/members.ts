/**
 * Membership and role administration.
 *
 * These run as Functions rather than as client writes because the database rules refuse
 * all client writes to member records. That is not belt-and-braces: role assignment
 * needs invariants a rule cannot express, such as "an organization must always retain
 * at least one admin", which requires counting siblings.
 */

import { getDatabase } from 'firebase-admin/database';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { logger } from 'firebase-functions/v2';

import { resolveAuthority } from '../authz/authority';
import { writeAuditEntry } from '../authz/audit';
import {
  requireBoolean,
  requireCaller,
  requireObject,
  requirePermission,
  requireRecentMultiFactor,
} from '../authz/guards';
import {
  ASSIGNABLE_ROLES,
  isIndividuallyGrantable,
  isPermission,
  isRole,
  type Role,
} from '../authz/permissions';
import { MEMBER_FIELDS } from '../constants/field-keys';
import { ORGANIZATION_LIMITS } from '../constants/limits';
import { ERROR_MESSAGES } from '../constants/patterns';
import { DbPaths } from '../constants/paths';
import { ROLE_VALUES } from '../constants/wire-values';
import { mirrorMembership } from '../util/membership-mirror';
import {
  CALLABLE_OPTIONS,
  readOrganizationId,
  readTargetUserId,
} from './shared';

/** The subset of a member record these handlers read inside a transaction. */
interface MemberRecord {
  /** Role wire value. */
  [MEMBER_FIELDS.role]?: unknown;
  /** Deactivation flag. */
  [MEMBER_FIELDS.deactivated]?: unknown;
  /** Display name, present only for imported placeholders. */
  [MEMBER_FIELDS.displayName]?: unknown;
}

/** The payload field naming the role to assign. */
const FIELD_ROLE = 'role';

/** The payload field naming the permission to grant or revoke. */
const FIELD_PERMISSION = 'permission';

/** The payload field carrying whether that permission is being granted. */
const FIELD_GRANTED = 'granted';

/** Reads a member's stored role, degrading an unknown value to the least privileged. */
function roleOf(record: MemberRecord): Role {
  const stored = record[MEMBER_FIELDS.role];
  return isRole(stored) ? stored : ROLE_VALUES.member;
}

/**
 * Counts active admins other than [excludedUserId].
 *
 * Called from inside a transaction over the whole members node, which is what makes the
 * count trustworthy: reading it beforehand and acting on it afterwards is a race where
 * two concurrent demotions each see two admins and both proceed.
 */
function countOtherActiveAdmins(
  members: Record<string, MemberRecord>,
  excludedUserId: string,
): number {
  let count = 0;
  for (const [userId, record] of Object.entries(members)) {
    if (userId === excludedUserId) continue;
    if (roleOf(record) !== ROLE_VALUES.admin) continue;
    if (record[MEMBER_FIELDS.deactivated] === true) continue;
    count += 1;
  }
  return count;
}

/**
 * Changes a member's role.
 *
 * The guards here carry the whole permission model, so each is spelled out rather than
 * folded together:
 *
 *  - Only the roles in {@link ASSIGNABLE_ROLES} may be assigned. `superadmin` is
 *    granted out of band; were it reachable here, compromising any single organization
 *    admin would escalate to the entire platform.
 *  - An admin cannot demote themselves, which is otherwise the easiest way to strand an
 *    organization with nobody able to administer it.
 *  - The last admin cannot be demoted at all, checked inside a transaction.
 */
export const setMemberRole = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);

  const organizationId = readOrganizationId(data);
  const targetUserId = readTargetUserId(data);
  const requestedRole = data[FIELD_ROLE];

  if (!isRole(requestedRole) || !ASSIGNABLE_ROLES.includes(requestedRole)) {
    throw new HttpsError(
      'invalid-argument',
      `${FIELD_ROLE} must be one of: ${ASSIGNABLE_ROLES.join(', ')}.`,
    );
  }

  const authority = await resolveAuthority(caller, organizationId);
  requirePermission(authority, 'changeMemberRole');
  requireRecentMultiFactor(caller);

  if (targetUserId === authority.userId && requestedRole !== ROLE_VALUES.admin) {
    throw new HttpsError('failed-precondition', ERROR_MESSAGES.cannotDemoteSelf);
  }

  const membersReference = getDatabase().ref(DbPaths.members(organizationId));

  // The whole members node is the transaction scope, because the invariant spans
  // siblings: whether this member may be demoted depends on how many other admins
  // exist. Scoping to the single member being changed would let two concurrent
  // demotions both succeed.
  let previousRole: Role | null = null;
  const result = await membersReference.transaction(
    (members: Record<string, MemberRecord> | null) => {
      if (members === null) return members;

      const target = members[targetUserId];
      // Returning undefined aborts. The reasons are distinguished below by re-reading,
      // because a transaction cannot report why it aborted.
      if (target === undefined) return undefined;

      const currentRole = roleOf(target);
      previousRole = currentRole;
      if (currentRole === requestedRole) return undefined;

      const isDemotion =
        currentRole === ROLE_VALUES.admin && requestedRole !== ROLE_VALUES.admin;
      if (
        isDemotion &&
        countOtherActiveAdmins(members, targetUserId) <
          ORGANIZATION_LIMITS.minimumAdmins
      ) {
        return undefined;
      }

      return {
        ...members,
        [targetUserId]: { ...target, [MEMBER_FIELDS.role]: requestedRole },
      };
    },
  );

  if (!result.committed) {
    // Re-read to produce a message the admin can act on, rather than a generic failure
    // that sends them guessing at which of three preconditions failed.
    const snapshot = await membersReference.child(targetUserId).get();
    const target = snapshot.val() as MemberRecord | null;

    if (target === null) {
      throw new HttpsError('not-found', ERROR_MESSAGES.notAMember);
    }
    if (roleOf(target) === requestedRole) {
      throw new HttpsError(
        'already-exists',
        `They already have the ${requestedRole} role.`,
      );
    }
    throw new HttpsError('failed-precondition', ERROR_MESSAGES.lastAdmin);
  }

  await mirrorMembership(organizationId, targetUserId, {
    role: requestedRole,
    deactivated: false,
  });

  await writeAuditEntry({
    organizationId,
    action: 'member.role_changed',
    actorUserId: authority.userId,
    targetId: targetUserId,
    detail: { from: previousRole ?? 'unknown', to: requestedRole },
  });

  logger.info('Member role changed', {
    organizationId,
    actorUserId: authority.userId,
    targetUserId,
    from: previousRole,
    to: requestedRole,
  });

  return { role: requestedRole };
});

/**
 * Grants or revokes a single permission for one member, on top of their role.
 *
 * The motivating case is recording: an admin wants a named producer or team lead to be
 * able to record huddles without handing them the whole admin role, which would also
 * grant member removal and audit access.
 *
 * The grantable set is an allowlist rather than "anything except platform permissions".
 * A denylist would silently start granting anything added to the permission table
 * later, including something that should never have been delegable.
 */
export const setMemberPermission = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);

  const organizationId = readOrganizationId(data);
  const targetUserId = readTargetUserId(data);
  const permission = data[FIELD_PERMISSION];
  const granted = requireBoolean(data, FIELD_GRANTED);

  if (!isPermission(permission)) {
    throw new HttpsError('invalid-argument', 'Unknown permission.');
  }
  if (!isIndividuallyGrantable(permission)) {
    throw new HttpsError(
      'invalid-argument',
      `The ${permission} permission cannot be granted individually.`,
    );
  }

  const authority = await resolveAuthority(caller, organizationId);
  requirePermission(authority, 'changeMemberRole');

  const database = getDatabase();
  const memberReference = database.ref(DbPaths.member(organizationId, targetUserId));
  const snapshot = await memberReference.get();
  if (!snapshot.exists()) {
    throw new HttpsError('not-found', ERROR_MESSAGES.notAMember);
  }

  // A revoke writes null rather than false, which removes the key entirely. Storing
  // false would leave a growing record of permissions somebody once had, and the rules
  // check for key existence.
  await database
    .ref(DbPaths.memberPermission(organizationId, targetUserId, permission))
    .set(granted ? true : null);

  await writeAuditEntry({
    organizationId,
    action: granted ? 'member.permission_granted' : 'member.permission_revoked',
    actorUserId: authority.userId,
    targetId: targetUserId,
    detail: { permission },
  });

  return { permission, granted };
});

/**
 * Removes somebody from an organization.
 *
 * Deactivation rather than deletion. Removing the member record would leave every
 * message they ever wrote attributed to an id with no name attached, so one departure
 * would silently damage the history of every channel they posted in.
 */
export const removeMember = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);

  const organizationId = readOrganizationId(data);
  const targetUserId = readTargetUserId(data);

  const authority = await resolveAuthority(caller, organizationId);
  requirePermission(authority, 'removeMember');
  requireRecentMultiFactor(caller);

  const database = getDatabase();
  const membersReference = database.ref(DbPaths.members(organizationId));

  // Captured from inside the transaction so the Firestore mirror can be updated without
  // a second read. The transaction already holds the record.
  let removedRole: Role = ROLE_VALUES.member;

  const result = await membersReference.transaction(
    (members: Record<string, MemberRecord> | null) => {
      if (members === null) return members;

      const target = members[targetUserId];
      if (target === undefined || target[MEMBER_FIELDS.deactivated] === true) {
        return undefined;
      }

      removedRole = roleOf(target);
      if (
        removedRole === ROLE_VALUES.admin &&
        countOtherActiveAdmins(members, targetUserId) <
          ORGANIZATION_LIMITS.minimumAdmins
      ) {
        return undefined;
      }

      return {
        ...members,
        [targetUserId]: { ...target, [MEMBER_FIELDS.deactivated]: true },
      };
    },
  );

  if (!result.committed) {
    throw new HttpsError(
      'failed-precondition',
      'That person is not an active member, or they are the last remaining admin.',
    );
  }

  // Order matters. The index is what a client uses to decide which organizations to
  // subscribe to, so deactivating first means a removed member never sees a window
  // where they are still listed but every read is rejected.
  await database.ref(DbPaths.userOrgEntry(targetUserId, organizationId)).remove();

  await mirrorMembership(organizationId, targetUserId, {
    role: removedRole,
    deactivated: true,
  });

  await writeAuditEntry({
    organizationId,
    action: 'member.removed',
    actorUserId: authority.userId,
    targetId: targetUserId,
    detail: { role: removedRole },
  });

  logger.info('Member removed', {
    organizationId,
    actorUserId: authority.userId,
    targetUserId,
  });

  return { removed: true };
});
