/// Authorization decisions, in one place.
///
/// Every "may this person do this" question in the app routes through here.
/// Scattering these checks across widgets and repositories is how one code path
/// ends up forgetting the archived-channel case or the suspended-organization
/// case, so the rule is that UI asks this service and never reasons about roles
/// itself.
///
/// This is the *client-side* copy, used to disable buttons and avoid doomed
/// round trips. It is not the enforcement boundary. Realtime Database security
/// rules and the server-side authorization module are, because anything running
/// on a user's device can be modified by that user.
library;

import 'package:meta/meta.dart';

import '../models/channel.dart';
import '../models/message.dart';
import '../models/organization.dart';
import 'role.dart';

/// Why an action was refused. Carrying a reason lets the UI explain itself
/// instead of silently disabling a control, which is a common source of
/// "the app is broken" reports.
enum DenialReason {
  notAuthenticated,
  notAMember,
  wrongOrganization,
  organizationSuspended,
  missingPermission,
  channelArchived,
  notAChannelMember,
  messageDeleted,
  notTheAuthor,
  recordingDisabled,
  recordingNotAllowedInDirectMessages,
}

@immutable
sealed class Decision {
  const Decision();

  const factory Decision.allow() = Allowed;
  const factory Decision.deny(DenialReason reason, [String? detail]) = Denied;

  bool get isAllowed => this is Allowed;
}

@immutable
final class Allowed extends Decision {
  const Allowed();
}

@immutable
final class Denied extends Decision {
  const Denied(this.reason, [this.detail]);

  final DenialReason reason;
  final String? detail;
}

/// Resolves and checks authority. Construct one per signed-in session.
class AuthorizationService {
  const AuthorizationService();

  /// Builds the authority for [userId] within [organization].
  ///
  /// Returns null when there is no membership, which the caller must treat as
  /// "no access" rather than as "default member". Failing open here would hand
  /// every signed-in user access to every organization.
  Authority? resolve({
    required String userId,
    required Organization organization,
    required Membership? membership,
  }) {
    if (membership == null || membership.deactivated) return null;
    if (membership.organizationId != organization.id) return null;
    return membership.toAuthority(organizationSuspended: organization.suspended);
  }

  Decision _requirePermission(Authority authority, Permission permission) {
    if (authority.organizationSuspended &&
        !authority.can(permission) &&
        permissionsForRole(authority.role).contains(permission)) {
      return const Decision.deny(DenialReason.organizationSuspended);
    }
    if (!authority.can(permission)) {
      return Decision.deny(DenialReason.missingPermission, permission.name);
    }
    return const Decision.allow();
  }

  /// Whether [authority] may act inside [organizationId] at all.
  ///
  /// Superadmins fail this deliberately. Their remit is platform metadata, so
  /// letting them pass a tenant check would grant every organization's content
  /// in one step.
  Decision canActInOrganization(Authority authority, String organizationId) {
    if (authority.isSuperadmin) {
      return const Decision.deny(
        DenialReason.wrongOrganization,
        'Platform staff hold no organization-scoped access',
      );
    }
    if (!authority.isScopedTo(organizationId)) {
      return const Decision.deny(DenialReason.wrongOrganization);
    }
    return const Decision.allow();
  }

  Decision canReadChannel(Authority authority, Channel channel) {
    final scope = canActInOrganization(authority, channel.organizationId);
    if (scope is Denied) return scope;

    final permission = _requirePermission(authority, Permission.readMessages);
    if (permission is Denied) return permission;

    // Public channels are readable by any member of the organization, so there
    // is no per-channel member record to consult.
    if (channel.kind == ChannelKind.public && channel.memberIds.isEmpty) {
      return const Decision.allow();
    }
    if (!channel.memberIds.contains(authority.userId)) {
      return const Decision.deny(DenialReason.notAChannelMember);
    }
    return const Decision.allow();
  }

  Decision canPostToChannel(Authority authority, Channel channel) {
    final read = canReadChannel(authority, channel);
    if (read is Denied) return read;
    if (channel.archived) {
      return const Decision.deny(DenialReason.channelArchived);
    }
    return _requirePermission(authority, Permission.postMessages);
  }

  Decision canEditMessage(Authority authority, Channel channel, Message message) {
    final post = canPostToChannel(authority, channel);
    if (post is Denied) return post;
    if (message.isDeleted) {
      return const Decision.deny(DenialReason.messageDeleted);
    }
    // Editing is author-only regardless of role. An admin who could rewrite
    // somebody else's words would make the transcript untrustworthy; admins get
    // deletion instead, which is visible.
    if (message.authorId != authority.userId) {
      return const Decision.deny(DenialReason.notTheAuthor);
    }
    return _requirePermission(authority, Permission.editOwnMessage);
  }

  Decision canDeleteMessage(
    Authority authority,
    Channel channel,
    Message message,
  ) {
    final read = canReadChannel(authority, channel);
    if (read is Denied) return read;
    if (message.isDeleted) {
      return const Decision.deny(DenialReason.messageDeleted);
    }
    if (message.authorId == authority.userId) {
      return _requirePermission(authority, Permission.deleteOwnMessage);
    }
    return _requirePermission(authority, Permission.deleteAnyMessage);
  }

  Decision canChangeRole({
    required Authority actor,
    required Membership target,
    required Role newRole,
    required int currentAdminCount,
  }) {
    final scope = canActInOrganization(actor, target.organizationId);
    if (scope is Denied) return scope;

    final permission = _requirePermission(actor, Permission.changeMemberRole);
    if (permission is Denied) return permission;

    // No path may mint platform staff from inside an organization. Superadmin
    // is granted out of band by an existing superadmin; if this were reachable
    // here, compromising any admin account would compromise the platform.
    if (newRole == Role.superadmin) {
      return const Decision.deny(
        DenialReason.missingPermission,
        'Platform staff cannot be granted from within an organization',
      );
    }

    // Removing the last admin locks the customer out of their own organization
    // and leaves only us able to fix it.
    final demotingAnAdmin = target.role == Role.admin && newRole != Role.admin;
    if (demotingAnAdmin && currentAdminCount <= 1) {
      return const Decision.deny(
        DenialReason.missingPermission,
        'An organization must retain at least one admin',
      );
    }
    return const Decision.allow();
  }

  Decision canStartRecording({
    required Authority authority,
    required Organization organization,
    required Channel channel,
  }) {
    final scope = canActInOrganization(authority, organization.id);
    if (scope is Denied) return scope;

    if (!organization.recording.enabled) {
      return const Decision.deny(DenialReason.recordingDisabled);
    }
    if (channel.kind.isDirect &&
        !organization.recording.allowDirectMessageHuddles) {
      return const Decision.deny(
        DenialReason.recordingNotAllowedInDirectMessages,
      );
    }

    final read = canReadChannel(authority, channel);
    if (read is Denied) return read;

    // Either the role carries it, or an admin has granted it to this individual.
    if (authority.can(Permission.startRecording) ||
        organization.recording.allowedRecorders.contains(authority.userId)) {
      if (authority.organizationSuspended) {
        return const Decision.deny(DenialReason.organizationSuspended);
      }
      return const Decision.allow();
    }
    return Decision.deny(
      DenialReason.missingPermission,
      Permission.startRecording.name,
    );
  }

  /// Stopping a recording. The member who started it may always stop it; an
  /// admin may stop anybody's, which is the case that matters when somebody
  /// starts a recording and walks away.
  Decision canStopRecording({
    required Authority authority,
    required String startedByUserId,
  }) {
    if (authority.userId == startedByUserId) return const Decision.allow();
    return _requirePermission(authority, Permission.stopAnyRecording);
  }

  Decision canRunMigration(Authority authority, String organizationId) {
    final scope = canActInOrganization(authority, organizationId);
    if (scope is Denied) return scope;
    return _requirePermission(authority, Permission.runMigration);
  }

  Decision canInstallApp(Authority authority, String organizationId) {
    final scope = canActInOrganization(authority, organizationId);
    if (scope is Denied) return scope;
    return _requirePermission(authority, Permission.installApp);
  }

  Decision canCreateChannel(Authority authority, String organizationId) {
    final scope = canActInOrganization(authority, organizationId);
    if (scope is Denied) return scope;
    return _requirePermission(authority, Permission.createChannel);
  }

  Decision canInviteMember(Authority authority, String organizationId) {
    final scope = canActInOrganization(authority, organizationId);
    if (scope is Denied) return scope;
    return _requirePermission(authority, Permission.inviteMember);
  }

  Decision canStartHuddle(Authority authority, Channel channel) {
    final read = canReadChannel(authority, channel);
    if (read is Denied) return read;
    return _requirePermission(authority, Permission.startHuddle);
  }

  Decision canArchiveChannel(Authority authority, Channel channel) {
    final read = canReadChannel(authority, channel);
    if (read is Denied) return read;
    return _requirePermission(authority, Permission.archiveChannel);
  }
}
