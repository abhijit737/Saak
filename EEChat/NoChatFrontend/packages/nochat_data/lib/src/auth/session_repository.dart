/// Resolving which organizations a signed-in person belongs to, and with what
/// authority.
///
/// Kept separate from [AuthRepository] because signing in and having authority
/// somewhere are different things: a verified account with no membership is a
/// valid signed-in state that the UI has to handle, not an error.
library;

import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:nochat_core/nochat_core.dart';

import '../connections/connections.dart';
import '../paths.dart';

/// One organization the current user can act in, with their authority resolved.
@immutable
class OrganizationSession {
  const OrganizationSession({
    required this.organization,
    required this.membership,
    required this.authority,
  });

  final Organization organization;
  final Membership membership;
  final Authority authority;

  String get id => organization.id;
}

class SessionRepository {
  SessionRepository({
    AppConnections? connections,
    FirebaseDatabase? database,
    AuthorizationService authorization = const AuthorizationService(),
  }) : _database = database ?? connections?.database ?? FirebaseDatabase.instance,
       _authorization = authorization;

  final FirebaseDatabase _database;
  final AuthorizationService _authorization;

  /// The organizations [userId] belongs to, kept live.
  ///
  /// Membership and organization metadata are two separate nodes, so this watches
  /// the index and then reads each organization. A role change made by an admin
  /// therefore reaches the client on the next event rather than at the next
  /// restart, which is the behaviour that makes a demotion meaningful.
  Stream<List<OrganizationSession>> watchOrganizations(String userId) {
    return _database.ref(DbPaths.userOrgs(userId)).onValue.asyncMap((event) async {
      final value = event.snapshot.value;
      if (value is! Map) return const <OrganizationSession>[];

      final organizationIds = value.keys.map((key) => key.toString()).toList();

      // Fetched together rather than in sequence. A user in eight organizations
      // would otherwise wait for eight sequential round trips before seeing
      // anything at all.
      final sessions = await Future.wait(
        organizationIds.map((id) => _loadOrganization(id, userId)),
      );
      final resolved = sessions.whereType<OrganizationSession>().toList()
        ..sort(
          (a, b) => a.organization.name.toLowerCase().compareTo(
            b.organization.name.toLowerCase(),
          ),
        );
      return resolved;
    });
  }

  Future<OrganizationSession?> _loadOrganization(
    String organizationId,
    String userId,
  ) async {
    final results = await Future.wait([
      _database.ref(DbPaths.orgMeta(organizationId)).get(),
      _database.ref(DbPaths.member(organizationId, userId)).get(),
    ]);

    final metaValue = results[0].value;
    final memberValue = results[1].value;
    if (metaValue is! Map || memberValue is! Map) {
      // The index can lag behind a removal: the entry under userOrgs is deleted
      // separately from the member record. Skipping rather than throwing means a
      // stale index entry degrades to "that organization is not listed" instead
      // of breaking the whole list.
      return null;
    }

    final organization = Organization.fromJson(
      organizationId,
      metaValue.cast<String, Object?>(),
    );
    final membership = Membership.fromJson(
      organizationId,
      userId,
      memberValue.cast<String, Object?>(),
    );

    final authority = _authorization.resolve(
      userId: userId,
      organization: organization,
      membership: membership,
    );
    if (authority == null) return null;

    return OrganizationSession(
      organization: organization,
      membership: membership,
      authority: authority,
    );
  }

  /// Display names for an organization's members, including the deactivated
  /// placeholders created by a Slack import.
  ///
  /// Deactivated members are included deliberately. They are what stops migrated
  /// history from a departed colleague rendering as an unknown id, which is the
  /// difference between an import that looks complete and one that looks broken.
  Stream<Map<String, String>> watchMemberNames(String organizationId) {
    return _database.ref(DbPaths.members(organizationId)).onValue.map((event) {
      final value = event.snapshot.value;
      if (value is! Map) return const <String, String>{};

      final names = <String, String>{};
      for (final entry in value.entries) {
        final record = entry.value;
        if (record is! Map) continue;
        final displayName = record[MemberFields.displayName];
        if (displayName is String && displayName.isNotEmpty) {
          names[entry.key.toString()] = displayName;
        }
      }
      return names;
    });
  }

  /// Live membership records for admin screens.
  Stream<List<Membership>> watchMembers(String organizationId) {
    return _database.ref(DbPaths.members(organizationId)).onValue.map((event) {
      final value = event.snapshot.value;
      if (value is! Map) return const <Membership>[];
      final members = <Membership>[];
      for (final entry in value.entries) {
        final record = entry.value;
        if (record is! Map) continue;
        members.add(
          Membership.fromJson(
            organizationId,
            entry.key.toString(),
            record.cast<String, Object?>(),
          ),
        );
      }
      members.sort((a, b) {
        if (a.deactivated != b.deactivated) return a.deactivated ? 1 : -1;
        return (a.displayName ?? a.userId).toLowerCase().compareTo(
          (b.displayName ?? b.userId).toLowerCase(),
        );
      });
      return members;
    });
  }
}
