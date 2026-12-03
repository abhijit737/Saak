/// Client wrappers for organization, invitation and Slack-import callables.
///
/// The UI never calls `FirebaseFunctions` directly. Field names, callable ids
/// and failure copy live next to the other constants so a typo is one edit
/// rather than a silent not-found at runtime.
library;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:nochat_core/nochat_core.dart';

import '../connections/connections.dart';
import '../constants/callable_names.dart';

/// Why a callable did not complete.
enum FunctionsFailureKind {
  unauthenticated,
  permissionDenied,
  notFound,
  invalidArgument,
  failedPrecondition,
  resourceExhausted,
  unavailable,
  deadlineExceeded,
  unknown,
}

/// A callable failure that is safe to show.
@immutable
class FunctionsFailure implements Exception {
  const FunctionsFailure(this.kind, this.message);

  final FunctionsFailureKind kind;

  /// Safe to show a user. Never contains a stack or an internal path.
  final String message;

  @override
  String toString() => 'FunctionsFailure(${kind.name}): $message';
}

/// Result of creating an organization.
@immutable
class CreatedOrganization {
  const CreatedOrganization({
    required this.organizationId,
    required this.generalChannelId,
  });

  final String organizationId;
  final String generalChannelId;
}

/// An invitation that has been minted but not yet delivered.
@immutable
class IssuedInvite {
  const IssuedInvite({
    required this.inviteId,
    required this.token,
    required this.expiresAt,
    this.emailed = false,
  });

  final String inviteId;

  /// Shown once. The server stores only a hash.
  final String token;

  /// When the invitation stops being redeemable, milliseconds since epoch.
  final int expiresAt;

  /// True when Resend accepted the outbound message.
  final bool emailed;
}

/// Result of redeeming an invitation.
@immutable
class AcceptedInvite {
  const AcceptedInvite({required this.organizationId, required this.role});

  final String organizationId;
  final String role;
}

/// Preflight report returned before any history is written.
@immutable
class SlackImportPreflight {
  const SlackImportPreflight({
    required this.scope,
    required this.userCount,
    required this.channelCount,
    required this.directMessageCount,
    required this.matchedUserCount,
    required this.unmatchedUserCount,
    required this.warnings,
  });

  final String scope;
  final int userCount;
  final int channelCount;
  final int directMessageCount;
  final int matchedUserCount;
  final int unmatchedUserCount;
  final List<String> warnings;
}

/// Result of planning or starting an import.
@immutable
class SlackImportStart {
  const SlackImportStart({
    required this.previewOnly,
    required this.preflight,
    this.importId,
  });

  final bool previewOnly;
  final SlackImportPreflight preflight;

  /// Present only when [previewOnly] is false.
  final String? importId;
}

/// Live progress for one import job.
@immutable
class SlackImportProgress {
  const SlackImportProgress({
    required this.status,
    required this.channelsDone,
    required this.channelsTotal,
    required this.messagesImported,
    required this.filesCopied,
    required this.filesSkipped,
    required this.completed,
    this.startedAt,
    this.finishedAt,
    this.error,
  });

  final String status;
  final int channelsDone;
  final int channelsTotal;
  final int messagesImported;
  final int filesCopied;
  final int filesSkipped;
  final bool completed;
  final int? startedAt;
  final int? finishedAt;
  final String? error;

  bool get isRunning => status == ImportStatusValues.running;
  bool get isFailed => status == ImportStatusValues.failed;
  bool get isCompleted =>
      completed || status == ImportStatusValues.completed;
}

/// Organization lifecycle and Slack import, via HTTPS callables.
class FunctionsRepository {
  FunctionsRepository({
    AppConnections? connections,
    FirebaseFunctions? functions,
  }) : _functions =
           functions ??
           connections?.functions ??
           FirebaseFunctions.instanceFor(
             region: DatabaseConnections.functionsRegion,
           );

  final FirebaseFunctions _functions;

  /// Creates an organization with the caller as its first admin.
  Future<CreatedOrganization> createOrganization({
    required String name,
  }) async {
    final data = await _call(CallableNames.createOrganization, {
      CallableFields.name: name,
    });
    return CreatedOrganization(
      organizationId: _requireString(data, CallableFields.organizationId),
      generalChannelId: _requireString(data, CallableFields.generalChannelId),
    );
  }

  /// Mints an invitation. The plaintext token is returned once.
  Future<IssuedInvite> inviteMember({
    required String organizationId,
    required String email,
    String role = RoleValues.member,
  }) async {
    final data = await _call(CallableNames.inviteMember, {
      CallableFields.organizationId: organizationId,
      CallableFields.email: email,
      CallableFields.role: role,
    });
    return IssuedInvite(
      inviteId: _requireString(data, CallableFields.inviteId),
      token: _requireString(data, CallableFields.token),
      expiresAt: _requireInt(data, CallableFields.expiresAt),
      emailed: data[CallableFields.emailed] == true,
    );
  }

  /// Redeems an invitation for the signed-in, verified address.
  Future<AcceptedInvite> acceptInvite({
    required String organizationId,
    required String inviteId,
    required String token,
  }) async {
    final data = await _call(CallableNames.acceptInvite, {
      CallableFields.organizationId: organizationId,
      CallableFields.inviteId: inviteId,
      CallableFields.token: token,
    });
    return AcceptedInvite(
      organizationId: _requireString(data, CallableFields.organizationId),
      role: _requireString(data, CallableFields.role),
    );
  }

  /// Plans a Slack import. Pass [previewOnly] false to write channels and start.
  Future<SlackImportStart> startSlackImport({
    required String organizationId,
    required String archivePrefix,
    bool previewOnly = true,
  }) async {
    final data = await _call(CallableNames.startSlackImport, {
      CallableFields.organizationId: organizationId,
      CallableFields.archivePrefix: archivePrefix,
      CallableFields.previewOnly: previewOnly,
    });
    return SlackImportStart(
      previewOnly: data[CallableFields.previewOnly] != false,
      importId: _optionalString(data, CallableFields.importId),
      preflight: _readPreflight(data[CallableFields.preflight]),
    );
  }

  /// Progress for one import, as an admin would watch it.
  Future<SlackImportProgress> getSlackImportStatus({
    required String organizationId,
    required String importId,
  }) async {
    final data = await _call(CallableNames.getSlackImportStatus, {
      CallableFields.organizationId: organizationId,
      CallableFields.importId: importId,
    });
    return _readProgress(data);
  }

  /// Walks daily JSON files and writes messages for a started import.
  ///
  /// Safe to call again if a previous pass timed out. Finished channels are
  /// skipped; remaining ones continue from the stored index.
  Future<SlackImportProgress> executeSlackImport({
    required String organizationId,
    required String importId,
  }) async {
    final data = await _call(CallableNames.executeSlackImport, {
      CallableFields.organizationId: organizationId,
      CallableFields.importId: importId,
    });
    return SlackImportProgress(
      status: data[CallableFields.completed] == true
          ? ImportStatusValues.completed
          : ImportStatusValues.running,
      channelsDone: _intField(data, CallableFields.channelsDone),
      channelsTotal: _intField(data, CallableFields.channelsTotal),
      messagesImported: _intField(data, CallableFields.messagesImported),
      filesCopied: _intField(data, CallableFields.filesCopied),
      filesSkipped: _intField(data, CallableFields.filesSkipped),
      completed: data[CallableFields.completed] == true,
    );
  }

  Future<Map<String, Object?>> _call(
    String name,
    Map<String, Object?> payload,
  ) async {
    try {
      final result = await _functions.httpsCallable(name).call(payload);
      return _asStringKeyed(result.data);
    } on FirebaseFunctionsException catch (error) {
      throw _mapFunctionsException(error);
    }
  }

  FunctionsFailure _mapFunctionsException(FirebaseFunctionsException error) {
    final serverMessage = error.message?.trim();
    final hasSafeMessage =
        serverMessage != null &&
        serverMessage.isNotEmpty &&
        !serverMessage.contains('INTERNAL');

    return switch (error.code) {
      'unauthenticated' => FunctionsFailure(
        FunctionsFailureKind.unauthenticated,
        FunctionsFailureMessages.unauthenticated,
      ),
      'permission-denied' => FunctionsFailure(
        FunctionsFailureKind.permissionDenied,
        hasSafeMessage
            ? serverMessage
            : FunctionsFailureMessages.permissionDenied,
      ),
      'not-found' => FunctionsFailure(
        FunctionsFailureKind.notFound,
        hasSafeMessage ? serverMessage : FunctionsFailureMessages.notFound,
      ),
      'invalid-argument' => FunctionsFailure(
        FunctionsFailureKind.invalidArgument,
        hasSafeMessage
            ? serverMessage
            : FunctionsFailureMessages.invalidArgument,
      ),
      'failed-precondition' => FunctionsFailure(
        FunctionsFailureKind.failedPrecondition,
        hasSafeMessage
            ? serverMessage
            : FunctionsFailureMessages.failedPrecondition,
      ),
      'resource-exhausted' => FunctionsFailure(
        FunctionsFailureKind.resourceExhausted,
        hasSafeMessage
            ? serverMessage
            : FunctionsFailureMessages.resourceExhausted,
      ),
      'unavailable' => FunctionsFailure(
        FunctionsFailureKind.unavailable,
        FunctionsFailureMessages.unavailable,
      ),
      'deadline-exceeded' => FunctionsFailure(
        FunctionsFailureKind.deadlineExceeded,
        FunctionsFailureMessages.deadlineExceeded,
      ),
      _ => FunctionsFailure(
        FunctionsFailureKind.unknown,
        hasSafeMessage ? serverMessage : FunctionsFailureMessages.unknown,
      ),
    };
  }

  SlackImportPreflight _readPreflight(Object? raw) {
    final data = _asStringKeyed(raw);
    final warningsRaw = data[CallableFields.warnings];
    return SlackImportPreflight(
      scope: _optionalString(data, CallableFields.scope) ?? '',
      userCount: _intField(data, CallableFields.userCount),
      channelCount: _intField(data, CallableFields.channelCount),
      directMessageCount: _intField(data, CallableFields.directMessageCount),
      matchedUserCount: _intField(data, CallableFields.matchedUserCount),
      unmatchedUserCount: _intField(data, CallableFields.unmatchedUserCount),
      warnings: warningsRaw is List
          ? warningsRaw.map((value) => value.toString()).toList(growable: false)
          : const [],
    );
  }

  SlackImportProgress _readProgress(Map<String, Object?> data) {
    final status =
        _optionalString(data, CallableFields.status) ??
        ImportStatusValues.running;
    return SlackImportProgress(
      status: status,
      channelsDone: _intField(data, CallableFields.channelsDone),
      channelsTotal: _intField(data, CallableFields.channelsTotal),
      messagesImported: _intField(data, CallableFields.messagesImported),
      filesCopied: _intField(data, CallableFields.filesCopied),
      filesSkipped: _intField(data, CallableFields.filesSkipped),
      completed: status == ImportStatusValues.completed,
      startedAt: _optionalInt(data, CallableFields.startedAt),
      finishedAt: _optionalInt(data, CallableFields.finishedAt),
      error: _optionalString(data, CallableFields.error),
    );
  }

  Map<String, Object?> _asStringKeyed(Object? value) {
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return const {};
  }

  String _requireString(Map<String, Object?> data, String key) {
    final value = data[key];
    if (value is String && value.isNotEmpty) return value;
    throw const FunctionsFailure(
      FunctionsFailureKind.unknown,
      FunctionsFailureMessages.unknown,
    );
  }

  String? _optionalString(Map<String, Object?> data, String key) {
    final value = data[key];
    return value is String && value.isNotEmpty ? value : null;
  }

  int _requireInt(Map<String, Object?> data, String key) {
    final value = data[key];
    if (value is num) return value.toInt();
    throw const FunctionsFailure(
      FunctionsFailureKind.unknown,
      FunctionsFailureMessages.unknown,
    );
  }

  int _intField(Map<String, Object?> data, String key) {
    final value = data[key];
    return value is num ? value.toInt() : 0;
  }

  int? _optionalInt(Map<String, Object?> data, String key) {
    final value = data[key];
    return value is num ? value.toInt() : null;
  }

  /// Mints a LiveKit token and records the caller as in the huddle.
  Future<HuddleJoinCredentials> joinHuddle({
    required String organizationId,
    required String channelId,
  }) async {
    final data = await _call(CallableNames.joinHuddle, {
      CallableFields.organizationId: organizationId,
      CallableFields.channelId: channelId,
    });
    return HuddleJoinCredentials(
      url: _requireString(data, CallableFields.url),
      token: _requireString(data, CallableFields.token),
      roomName: _requireString(data, CallableFields.roomName),
      topic: _optionalString(data, CallableFields.topic),
      recording: data[CallableFields.recording] == true,
    );
  }

  Future<void> leaveHuddle({
    required String organizationId,
    required String channelId,
  }) async {
    await _call(CallableNames.leaveHuddle, {
      CallableFields.organizationId: organizationId,
      CallableFields.channelId: channelId,
    });
  }

  Future<void> setHuddleTopic({
    required String organizationId,
    required String channelId,
    required String topic,
  }) async {
    await _call(CallableNames.setHuddleTopic, {
      CallableFields.organizationId: organizationId,
      CallableFields.channelId: channelId,
      CallableFields.topic: topic,
    });
  }

  Future<void> startHuddleRecording({
    required String organizationId,
    required String channelId,
  }) async {
    await _call(CallableNames.startHuddleRecording, {
      CallableFields.organizationId: organizationId,
      CallableFields.channelId: channelId,
    });
  }

  Future<void> stopHuddleRecording({
    required String organizationId,
    required String channelId,
  }) async {
    await _call(CallableNames.stopHuddleRecording, {
      CallableFields.organizationId: organizationId,
      CallableFields.channelId: channelId,
    });
  }

  Future<void> setMemberRole({
    required String organizationId,
    required String userId,
    required String role,
  }) async {
    await _call(CallableNames.setMemberRole, {
      CallableFields.organizationId: organizationId,
      CallableFields.userId: userId,
      CallableFields.role: role,
    });
  }

  Future<void> removeMember({
    required String organizationId,
    required String userId,
  }) async {
    await _call(CallableNames.removeMember, {
      CallableFields.organizationId: organizationId,
      CallableFields.userId: userId,
    });
  }

  Future<void> setMemberPermission({
    required String organizationId,
    required String userId,
    required String permission,
    required bool granted,
  }) async {
    await _call(CallableNames.setMemberPermission, {
      CallableFields.organizationId: organizationId,
      CallableFields.userId: userId,
      CallableFields.permission: permission,
      CallableFields.granted: granted,
    });
  }

  Future<void> setRecordingPolicy({
    required String organizationId,
    bool? enabled,
    String? consentMode,
    bool? allowDirectMessageHuddles,
  }) async {
    await _call(CallableNames.setRecordingPolicy, {
      CallableFields.organizationId: organizationId,
      if (enabled != null) CallableFields.enabled: enabled,
      if (consentMode != null) CallableFields.consentMode: consentMode,
      if (allowDirectMessageHuddles != null)
        CallableFields.allowDirectMessageHuddles: allowDirectMessageHuddles,
    });
  }

  Future<void> archiveChannel({
    required String organizationId,
    required String channelId,
    required bool archived,
  }) async {
    await _call(CallableNames.archiveChannel, {
      CallableFields.organizationId: organizationId,
      CallableFields.channelId: channelId,
      CallableFields.archived: archived,
    });
  }

  Future<List<SearchHit>> searchMessages({
    required String organizationId,
    required String query,
    String? channelId,
  }) async {
    final data = await _call(CallableNames.searchMessages, {
      CallableFields.organizationId: organizationId,
      CallableFields.query: query,
      if (channelId != null) CallableFields.channelId: channelId,
    });
    final raw = data[CallableFields.hits];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map)
          SearchHit(
            messageId: item[CallableFields.messageId]?.toString() ?? '',
            channelId: item[CallableFields.channelId]?.toString() ?? '',
            authorId: item[CallableFields.authorId]?.toString() ?? '',
            body: item[CallableFields.body]?.toString() ?? '',
            createdAt: item[CallableFields.createdAt] is num
                ? (item[CallableFields.createdAt] as num).toInt()
                : 0,
          ),
    ];
  }

  Future<JiraConnectStart> startJiraOAuth({
    required String organizationId,
  }) async {
    final data = await _call(CallableNames.startJiraOAuth, {
      CallableFields.organizationId: organizationId,
    });
    return JiraConnectStart(
      url: _requireString(data, CallableFields.url),
      redirectUri: _optionalString(data, CallableFields.redirectUri),
    );
  }

  Future<JiraStatus> getJiraStatus({
    required String organizationId,
  }) async {
    final data = await _call(CallableNames.getJiraStatus, {
      CallableFields.organizationId: organizationId,
    });
    return JiraStatus(
      connected: data[CallableFields.connected] == true,
      siteUrl: _optionalString(data, CallableFields.siteUrl),
    );
  }

  Future<void> disconnectJira({
    required String organizationId,
  }) async {
    await _call(CallableNames.disconnectJira, {
      CallableFields.organizationId: organizationId,
    });
  }
}

/// Credentials the Flutter LiveKit client needs to connect.
@immutable
class HuddleJoinCredentials {
  const HuddleJoinCredentials({
    required this.url,
    required this.token,
    required this.roomName,
    required this.recording,
    this.topic,
  });

  final String url;
  final String token;
  final String roomName;
  final String? topic;
  final bool recording;
}

@immutable
class SearchHit {
  const SearchHit({
    required this.messageId,
    required this.channelId,
    required this.authorId,
    required this.body,
    required this.createdAt,
  });

  final String messageId;
  final String channelId;
  final String authorId;
  final String body;
  final int createdAt;
}

@immutable
class JiraConnectStart {
  const JiraConnectStart({required this.url, this.redirectUri});

  final String url;
  final String? redirectUri;
}

@immutable
class JiraStatus {
  const JiraStatus({required this.connected, this.siteUrl});

  final bool connected;
  final String? siteUrl;
}
