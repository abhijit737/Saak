/**
 * Roles and permissions, server side.
 *
 * This mirrors `nochat_core/lib/src/auth/role.dart`. Two copies of a permission table
 * is a real maintenance cost, so it is worth being explicit about why: the Dart copy
 * runs on the user's device and can only ever be advisory, while this copy runs
 * somewhere the user cannot reach and is the one that decides. Generating one from the
 * other was considered and rejected, because a codegen step in the authorization path
 * is a place for a silent mismatch to hide.
 *
 * Code should branch on a {@link Permission}, never on a {@link Role} directly. Asking
 * "may this person do X" survives the introduction of a new role; asking "is this
 * person an admin" does not.
 */

import { ROLE_VALUES } from '../constants/wire-values';

/** Every role, as stored. */
export const ROLES = [
  ROLE_VALUES.superadmin,
  ROLE_VALUES.admin,
  ROLE_VALUES.member,
] as const;

/** A role identifier. */
export type Role = (typeof ROLES)[number];

/** Whether [value] is a recognised role. */
export function isRole(value: unknown): value is Role {
  return typeof value === 'string' && (ROLES as readonly string[]).includes(value);
}

/**
 * Roles an organization admin may assign.
 *
 * `superadmin` is absent deliberately. Platform staff are granted out of band; were
 * the role assignable from inside an organization, compromising any single admin
 * account would escalate to the entire platform.
 */
export const ASSIGNABLE_ROLES: readonly Role[] = [
  ROLE_VALUES.admin,
  ROLE_VALUES.member,
];

/** Every capability that can be checked before an action is allowed. */
export const PERMISSIONS = [
  // Messaging.
  'readMessages',
  'postMessages',
  'editOwnMessage',
  'deleteOwnMessage',
  'deleteAnyMessage',

  // Channels.
  'createChannel',
  'archiveChannel',
  'joinPublicChannel',
  'managePrivateChannelMembers',

  // Members.
  'inviteMember',
  'removeMember',
  'changeMemberRole',

  // Huddles and recording.
  'startHuddle',
  'startRecording',
  'stopAnyRecording',

  // Integrations and migration.
  'installApp',
  'runMigration',

  // Organization administration.
  'manageOrganizationSettings',
  'viewAuditLog',

  // Platform level, reserved for nochat staff.
  'managePlatformMetadata',
  'suspendOrganization',
  'viewPlatformUsage',
] as const;

/** A capability identifier. */
export type Permission = (typeof PERMISSIONS)[number];

/** Whether [value] is a recognised permission. */
export function isPermission(value: unknown): value is Permission {
  return (
    typeof value === 'string' && (PERMISSIONS as readonly string[]).includes(value)
  );
}

/** Permissions granted to an ordinary member. */
const MEMBER_PERMISSIONS: readonly Permission[] = [
  'readMessages',
  'postMessages',
  'editOwnMessage',
  'deleteOwnMessage',
  'createChannel',
  'joinPublicChannel',
  'startHuddle',
];

/**
 * Permissions granted to an organization administrator.
 *
 * A superset of the member set: an admin can always do what a member can. Note the
 * absence of any platform-level permission, so an admin cannot reach into another
 * tenant.
 */
const ADMIN_PERMISSIONS: readonly Permission[] = [
  ...MEMBER_PERMISSIONS,
  'deleteAnyMessage',
  'archiveChannel',
  'managePrivateChannelMembers',
  'inviteMember',
  'removeMember',
  'changeMemberRole',
  'startRecording',
  'stopAnyRecording',
  'installApp',
  'runMigration',
  'manageOrganizationSettings',
  'viewAuditLog',
];

/**
 * Permissions granted to nochat staff.
 *
 * Deliberately not a superset of the admin set. Platform staff hold no messaging
 * permission at all, which is what turns "our staff cannot read your conversations"
 * into a property of this table rather than a promise honoured at each call site.
 */
const SUPERADMIN_PERMISSIONS: readonly Permission[] = [
  'managePlatformMetadata',
  'suspendOrganization',
  'viewPlatformUsage',
];

/** The permission set carried by each role. */
const PERMISSIONS_BY_ROLE: Record<Role, ReadonlySet<Permission>> = {
  [ROLE_VALUES.member]: new Set(MEMBER_PERMISSIONS),
  [ROLE_VALUES.admin]: new Set(ADMIN_PERMISSIONS),
  [ROLE_VALUES.superadmin]: new Set(SUPERADMIN_PERMISSIONS),
};

/** Returns the base permissions carried by [role], before individual grants. */
export function permissionsForRole(role: Role): ReadonlySet<Permission> {
  return PERMISSIONS_BY_ROLE[role];
}

/**
 * Write permissions withheld while an organization is suspended.
 *
 * Administration stays available on purpose, so an admin can resolve whatever caused
 * the suspension instead of being locked out by it.
 */
const BLOCKED_WHILE_SUSPENDED: ReadonlySet<Permission> = new Set<Permission>([
  'postMessages',
  'editOwnMessage',
  'createChannel',
  'startHuddle',
  'startRecording',
  'installApp',
  'runMigration',
]);

/** Whether [permission] is withheld from a suspended organization. */
export function isBlockedWhileSuspended(permission: Permission): boolean {
  return BLOCKED_WHILE_SUSPENDED.has(permission);
}

/**
 * Permissions an admin may grant to one member individually.
 *
 * A narrow allowlist rather than "anything except platform permissions". The
 * motivating case is letting a named producer record huddles without promoting them
 * to admin, which would also hand them member removal and audit access. Anything not
 * listed here can only be obtained through a role.
 */
export const INDIVIDUALLY_GRANTABLE: readonly Permission[] = [
  'startRecording',
  'stopAnyRecording',
  'deleteAnyMessage',
  'archiveChannel',
  'inviteMember',
  'installApp',
  'managePrivateChannelMembers',
];

/** Whether [permission] may be granted to an individual member. */
export function isIndividuallyGrantable(permission: Permission): boolean {
  return INDIVIDUALLY_GRANTABLE.includes(permission);
}
