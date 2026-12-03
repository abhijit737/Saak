/// Parsing of Slack workspace export archives.
///
/// An export is a directory tree: reference files at the root (`users.json`,
/// `channels.json` and so on) plus one folder per conversation containing
/// date-named files such as `2026-08-23.json`.
///
/// Which reference files are present reveals the source workspace's plan, which
/// is worth surfacing before an import runs. Free and Pro plans export public
/// channels only; private channels need Business+ with an approved application,
/// and direct messages effectively need Enterprise Grid. Telling somebody
/// afterwards that their DMs were never in the archive is a bad experience, so
/// [SlackExportManifest] reports it up front.
library;

import 'package:meta/meta.dart';

import '../models/channel.dart';

/// What a given archive actually contains.
enum SlackExportScope {
  /// `channels.json` only.
  publicChannelsOnly,

  /// `groups.json` present, so private channels came through.
  publicAndPrivateChannels,

  /// `dms.json` or `mpims.json` present.
  everythingIncludingDirectMessages,
}

@immutable
class SlackUser {
  const SlackUser({
    required this.id,
    required this.name,
    this.realName,
    this.email,
    this.isBot = false,
    this.deleted = false,
    this.isAdmin = false,
    this.isOwner = false,
    this.avatarUrl,
  });

  final String id;
  final String name;
  final String? realName;

  /// The join key for identity reconciliation. Slack ids mean nothing in nochat,
  /// so email is what links a Slack account to a nochat account.
  final String? email;

  final bool isBot;
  final bool deleted;
  final bool isAdmin;
  final bool isOwner;
  final String? avatarUrl;

  String get displayName =>
      (realName != null && realName!.isNotEmpty) ? realName! : name;

  factory SlackUser.fromJson(Map<String, Object?> json) {
    final profile =
        (json['profile'] as Map?)?.cast<String, Object?>() ?? const {};
    return SlackUser(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      realName:
          json['real_name'] as String? ?? profile['real_name'] as String?,
      email: profile['email'] as String?,
      isBot: json['is_bot'] as bool? ?? false,
      deleted: json['deleted'] as bool? ?? false,
      isAdmin: json['is_admin'] as bool? ?? false,
      isOwner: json['is_owner'] as bool? ?? false,
      avatarUrl:
          profile['image_192'] as String? ?? profile['image_72'] as String?,
    );
  }
}

@immutable
class SlackConversation {
  const SlackConversation({
    required this.id,
    required this.kind,
    required this.name,
    this.topic,
    this.purpose,
    this.memberSlackIds = const [],
    this.created,
    this.archived = false,
  });

  final String id;
  final ChannelKind kind;

  /// Empty for direct messages, which Slack identifies only by participants.
  final String name;

  final String? topic;
  final String? purpose;
  final List<String> memberSlackIds;
  final DateTime? created;
  final bool archived;

  /// Folder name inside the archive. Slack uses the channel name for channels
  /// and the conversation id for direct messages.
  String get folderName => name.isNotEmpty ? name : id;

  factory SlackConversation.fromJson(
    Map<String, Object?> json,
    ChannelKind kind,
  ) {
    String? nested(String outer, String inner) =>
        ((json[outer] as Map?)?.cast<String, Object?>())?[inner] as String?;

    final created = (json['created'] as num?)?.toInt();
    final members = json['members'];

    return SlackConversation(
      id: json['id'] as String? ?? '',
      kind: kind,
      name: json['name'] as String? ?? '',
      topic: nested('topic', 'value'),
      purpose: nested('purpose', 'value'),
      memberSlackIds: members is List
          ? members.map((value) => value.toString()).toList(growable: false)
          : const [],
      created: created == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(created * 1000, isUtc: true),
      archived: json['is_archived'] as bool? ?? false,
    );
  }
}

/// A single message from a date-named file.
@immutable
class SlackMessage {
  const SlackMessage({
    required this.ts,
    required this.userId,
    required this.text,
    this.threadTs,
    this.subtype,
    this.editedTs,
    this.reactions = const {},
    this.files = const [],
    this.botUsername,
  });

  /// Slack's `ts`, which is both the timestamp and the unique key. Deriving the
  /// nochat message id from it is what makes an import idempotent.
  final String ts;

  final String userId;
  final String text;

  /// Present on both thread parents and replies. On a parent it equals [ts], so
  /// callers must compare the two rather than treating its presence as proof of
  /// being a reply.
  final String? threadTs;

  /// Slack's message subtype, such as `channel_join`. These are generated
  /// events, not user messages, and importing them verbatim fills a migrated
  /// channel with noise.
  final String? subtype;

  final String? editedTs;
  final Map<String, List<String>> reactions;
  final List<SlackFile> files;
  final String? botUsername;

  bool get isThreadReply => threadTs != null && threadTs != ts;

  /// Whether this is a generated event rather than something a person typed.
  bool get isSystemEvent {
    final value = subtype;
    if (value == null) return false;
    return value != 'bot_message' && value != 'me_message' &&
        value != 'thread_broadcast' && value != 'file_share';
  }

  DateTime get createdAt {
    final seconds = double.tryParse(ts) ?? 0;
    return DateTime.fromMillisecondsSinceEpoch(
      (seconds * 1000).round(),
      isUtc: true,
    );
  }

  factory SlackMessage.fromJson(Map<String, Object?> json) {
    final reactionList = (json['reactions'] as List?) ?? const [];
    final reactions = <String, List<String>>{};
    for (final raw in reactionList.whereType<Map>()) {
      final entry = raw.cast<String, Object?>();
      final name = entry['name'] as String?;
      if (name == null) continue;
      final users = (entry['users'] as List?) ?? const [];
      reactions[name] = users.map((value) => value.toString()).toList();
    }

    return SlackMessage(
      ts: json['ts'] as String? ?? '',
      // Bot messages carry `bot_id` instead of `user`.
      userId: json['user'] as String? ?? json['bot_id'] as String? ?? '',
      text: json['text'] as String? ?? '',
      threadTs: json['thread_ts'] as String?,
      subtype: json['subtype'] as String?,
      editedTs:
          ((json['edited'] as Map?)?.cast<String, Object?>())?['ts'] as String?,
      reactions: reactions,
      files: ((json['files'] as List?) ?? const [])
          .whereType<Map>()
          .map((raw) => SlackFile.fromJson(raw.cast<String, Object?>()))
          .toList(growable: false),
      botUsername: json['username'] as String?,
    );
  }
}

/// A file referenced by a message.
///
/// Exports contain *links*, not bytes. [urlPrivate] needs an `Authorization:
/// Bearer` header to fetch and stops working once the source workspace goes
/// away, so an import has to copy the content into our own storage while it
/// still can.
@immutable
class SlackFile {
  const SlackFile({
    required this.id,
    required this.name,
    this.urlPrivate,
    this.mimeType,
    this.sizeBytes,
    this.isExternal = false,
  });

  final String id;
  final String name;
  final String? urlPrivate;
  final String? mimeType;
  final int? sizeBytes;
  final bool isExternal;

  /// Files deleted in Slack, or hosted elsewhere, cannot be fetched.
  bool get isFetchable =>
      !isExternal && urlPrivate != null && urlPrivate!.isNotEmpty;

  factory SlackFile.fromJson(Map<String, Object?> json) => SlackFile(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? json['title'] as String? ?? 'file',
    urlPrivate:
        json['url_private_download'] as String? ??
        json['url_private'] as String?,
    mimeType: json['mimetype'] as String?,
    sizeBytes: (json['size'] as num?)?.toInt(),
    isExternal: (json['is_external'] as bool? ?? false) ||
        (json['mode'] as String?) == 'external',
  );
}

/// The result of inspecting an archive before importing anything.
///
/// Produced by a preflight pass so an admin can be told exactly what will and
/// will not migrate, rather than discovering the gaps afterwards.
@immutable
class SlackExportManifest {
  const SlackExportManifest({
    required this.scope,
    required this.users,
    required this.conversations,
    this.warnings = const [],
  });

  final SlackExportScope scope;
  final List<SlackUser> users;
  final List<SlackConversation> conversations;

  /// Human-readable notes to show the admin before they commit to an import.
  final List<String> warnings;

  int get channelCount =>
      conversations.where((conversation) => !conversation.kind.isDirect).length;

  int get directMessageCount =>
      conversations.where((conversation) => conversation.kind.isDirect).length;

  /// Builds a manifest from already-decoded reference files.
  ///
  /// Takes decoded JSON rather than a path so it stays pure Dart and unit
  /// testable, with file reading left to the caller.
  factory SlackExportManifest.fromReferenceFiles({
    required List<Map<String, Object?>> usersJson,
    List<Map<String, Object?>>? channelsJson,
    List<Map<String, Object?>>? groupsJson,
    List<Map<String, Object?>>? dmsJson,
    List<Map<String, Object?>>? mpimsJson,
  }) {
    final users = usersJson
        .map(SlackUser.fromJson)
        .where((user) => user.id.isNotEmpty)
        .toList(growable: false);

    final conversations = <SlackConversation>[
      for (final raw in channelsJson ?? const [])
        SlackConversation.fromJson(raw, ChannelKind.public),
      for (final raw in groupsJson ?? const [])
        SlackConversation.fromJson(raw, ChannelKind.private),
      for (final raw in dmsJson ?? const [])
        SlackConversation.fromJson(raw, ChannelKind.direct),
      for (final raw in mpimsJson ?? const [])
        SlackConversation.fromJson(raw, ChannelKind.groupDirect),
    ];

    final hasDirectMessages =
        (dmsJson?.isNotEmpty ?? false) || (mpimsJson?.isNotEmpty ?? false);
    final hasPrivate = groupsJson?.isNotEmpty ?? false;

    final scope = hasDirectMessages
        ? SlackExportScope.everythingIncludingDirectMessages
        : hasPrivate
            ? SlackExportScope.publicAndPrivateChannels
            : SlackExportScope.publicChannelsOnly;

    final warnings = <String>[];
    if (scope == SlackExportScope.publicChannelsOnly) {
      warnings.add(
        'This archive contains public channels only. Private channels and '
        'direct messages are not included, which is expected on Slack Free and '
        'Pro plans. Exporting them requires Business+ with an approved '
        'application, or Enterprise Grid for direct messages.',
      );
    } else if (scope == SlackExportScope.publicAndPrivateChannels) {
      warnings.add(
        'This archive includes private channels but no direct messages. '
        'Exporting direct messages requires Enterprise Grid with Discovery API '
        'approval.',
      );
    }

    final withoutEmail = users
        .where((user) => !user.isBot && !user.deleted && (user.email == null))
        .length;
    if (withoutEmail > 0) {
      warnings.add(
        '$withoutEmail Slack accounts have no email address in the export and '
        'cannot be matched to nochat accounts automatically. Their messages '
        'will be attributed to placeholder members so history stays intact.',
      );
    }

    final unfetchableNote = users.any((user) => user.isBot)
        ? 'Bot messages will be imported and attributed to placeholder bot '
              'members.'
        : null;
    if (unfetchableNote != null) warnings.add(unfetchableNote);

    return SlackExportManifest(
      scope: scope,
      users: users,
      conversations: conversations,
      warnings: warnings,
    );
  }

  /// Slack user id to nochat user id, for everyone who matched an existing
  /// account by email.
  Map<String, String> resolveUserIdMap(Map<String, String> nochatIdByEmail) {
    final mapping = <String, String>{};
    for (final user in users) {
      final email = user.email?.toLowerCase();
      if (email == null) continue;
      final nochatId = nochatIdByEmail[email];
      if (nochatId != null) mapping[user.id] = nochatId;
    }
    return mapping;
  }
}
