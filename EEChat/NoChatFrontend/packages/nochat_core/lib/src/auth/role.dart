/// Roles and the permissions they carry.
///
/// Roles are modelled as an enum resolving to an explicit permission set
/// rather than as boolean flags, so that adding a role later (`guest`, a
/// channel-level moderator) is a change in one place instead of a rewrite of
/// every call site that asks "is this person an admin?".
library;

import 'package:meta/meta.dart';

import '../constants/wire_values.dart';

/// A single capability that can be checked before an action is allowed.
///
/// Code should branch on a [Permission], never on a [Role] directly. Asking
/// "may this member do X" survives the introduction of new roles; asking "is
/// this member an admin" does not.
enum Permission {
  // Messaging.
  readMessages,
  postMessages,
  editOwnMessage,
  deleteOwnMessage,
  deleteAnyMessage,

  // Channels.
  createChannel,
  archiveChannel,
  joinPublicChannel,
  managePrivateChannelMembers,

  // Members.
  inviteMember,
  removeMember,
  changeMemberRole,

  // Huddles and recording.
  startHuddle,
  startRecording,

  /// Stopping a recording started by somebody else. The member who started a
  /// recording may always stop their own; this covers the case where they have
  /// walked away and left it running.
  stopAnyRecording,

  // Integrations and migration.
  installApp,
  runMigration,

  // Organization administration.
  manageOrganizationSettings,
  viewAuditLog,

  // Platform level, reserved for the service provider.
  managePlatformMetadata,
  suspendOrganization,
  viewPlatformUsage,
}

/// Who somebody is, relative to an organization or to the platform.
enum Role {
  /// nochat's own staff. Cross-tenant, and deliberately limited to platform
  /// metadata: a superadmin can see that an organization exists, what it is
  /// paying for and how much it is using, but holds no permission that would
  /// let them read a message.
  superadmin(RoleValues.superadmin),

  /// Organization administrator.
  admin(RoleValues.admin),

  /// Ordinary organization member.
  member(RoleValues.member);

  /// Associates the enum value with its stored representation.
  const Role(this.wireName);

  /// The value stored in the database and compared by the security rules.
  ///
  /// Never persist [Enum.name] or [Enum.index]: renaming or reordering the enum
  /// would silently repoint every stored role.
  final String wireName;

  /// Parses a stored role, returning null if [value] is absent or unrecognised.
  ///
  /// Returns null rather than a default on purpose. The caller has to decide what
  /// an unknown role means, and for membership that decision is "the least
  /// privileged role"; a default baked in here could be wrong at a call site that
  /// needed to refuse instead.
  static Role? tryParse(String? value) {
    if (value == null) return null;
    for (final role in Role.values) {
      if (role.wireName == value) return role;
    }
    return null;
  }

  /// Roles that an organization admin may assign.
  ///
  /// [superadmin] is absent deliberately. Platform staff are granted out of band;
  /// were the role assignable from inside an organization, compromising any single
  /// admin account would escalate to the entire platform.
  static const List<Role> assignableWithinOrganization = [admin, member];
}

/// Permissions granted to an ordinary member.
const Set<Permission> _memberPermissions = {
  Permission.readMessages,
  Permission.postMessages,
  Permission.editOwnMessage,
  Permission.deleteOwnMessage,
  Permission.createChannel,
  Permission.joinPublicChannel,
  Permission.startHuddle,
};

/// Permissions granted to an organization administrator.
///
/// A superset of [_memberPermissions]: an admin can always do what a member
/// can. Note the absence of any platform-level permission, so an admin cannot
/// reach across into another tenant.
const Set<Permission> _adminPermissions = {
  ..._memberPermissions,
  Permission.deleteAnyMessage,
  Permission.archiveChannel,
  Permission.managePrivateChannelMembers,
  Permission.inviteMember,
  Permission.removeMember,
  Permission.changeMemberRole,
  Permission.startRecording,
  Permission.stopAnyRecording,
  Permission.installApp,
  Permission.runMigration,
  Permission.manageOrganizationSettings,
  Permission.viewAuditLog,
};

/// Permissions granted to platform staff.
///
/// Deliberately *not* a superset of [_adminPermissions]. A superadmin holds no
/// messaging permission at all, which is what makes "our staff cannot read
/// your conversations" a property of the permission table rather than a promise
/// that has to be remembered at each call site.
const Set<Permission> _superadminPermissions = {
  Permission.managePlatformMetadata,
  Permission.suspendOrganization,
  Permission.viewPlatformUsage,
};

/// The base permissions carried by [role], before per-member grants.
Set<Permission> permissionsForRole(Role role) => switch (role) {
  Role.superadmin => _superadminPermissions,
  Role.admin => _adminPermissions,
  Role.member => _memberPermissions,
};

/// The resolved authority of one signed-in identity inside one organization.
///
/// Construct this once per request or per screen and pass it down. Recomputing
/// authority ad hoc is how privilege checks drift apart.
@immutable
class Authority {
  const Authority({
    required this.userId,
    required this.organizationId,
    required this.role,
    this.extraPermissions = const {},
    this.organizationSuspended = false,
  });

  /// Platform staff, who are not scoped to an organization.
  const Authority.platform({required this.userId})
    : organizationId = null,
      role = Role.superadmin,
      extraPermissions = const {},
      organizationSuspended = false;

  final String userId;

  /// Null only for [Role.superadmin], which exists outside any tenant.
  final String? organizationId;

  final Role role;

  /// Permissions granted to this individual on top of their role, such as an
  /// admin allowing a specific member to start recordings.
  final Set<Permission> extraPermissions;

  /// A suspended organization is readable but frozen, so that a billing lapse
  /// does not look like data loss to the customer.
  final bool organizationSuspended;

  Set<Permission> get permissions => {
    ...permissionsForRole(role),
    ...extraPermissions,
  };

  /// Write permissions that are withheld while an organization is suspended.
  ///
  /// Administration stays available so an admin can resolve the suspension.
  static const Set<Permission> _blockedWhileSuspended = {
    Permission.postMessages,
    Permission.editOwnMessage,
    Permission.createChannel,
    Permission.startHuddle,
    Permission.startRecording,
    Permission.installApp,
    Permission.runMigration,
  };

  bool can(Permission permission) {
    if (organizationSuspended && _blockedWhileSuspended.contains(permission)) {
      return false;
    }
    return permissions.contains(permission);
  }

  /// Whether this identity may act inside [targetOrganizationId] at all.
  ///
  /// Superadmins deliberately fail this check. Their permissions cover platform
  /// metadata, and metadata access is authorised separately; letting them pass
  /// a tenant-scope check would quietly open every organization's content.
  bool isScopedTo(String targetOrganizationId) =>
      organizationId == targetOrganizationId;

  bool get isSuperadmin => role == Role.superadmin;
  bool get isAdmin => role == Role.admin;
}
