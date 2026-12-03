/// Channel model.
library;

import 'package:meta/meta.dart';

import '../constants/field_keys.dart';
import '../constants/wire_values.dart';
import 'json_reader.dart';

/// What kind of conversation a channel is.
///
/// Direct and group messages are modelled as channels rather than as a separate
/// concept, so that threads, reactions, unread counts, search and the offline
/// outbox all work identically without a parallel code path for private messages.
enum ChannelKind {
  /// Readable by every member of the organization.
  public(ChannelKindValues.public),

  /// Readable only by an explicit member list.
  private(ChannelKindValues.private),

  /// One-to-one conversation.
  direct(ChannelKindValues.direct),

  /// Group conversation between named people, with no channel name.
  groupDirect(ChannelKindValues.groupDirect);

  /// Associates the enum value with its stored representation.
  const ChannelKind(this.wireName);

  /// The value stored in the database and compared by the security rules.
  final String wireName;

  /// Whether this is a private conversation between named people.
  ///
  /// Used to decide where recording is permitted and how a channel is labelled,
  /// both of which treat one-to-one and small-group conversations alike.
  bool get isDirect => this == direct || this == groupDirect;

  /// Whether a channel of this kind needs an explicit member list.
  bool get requiresMemberList => this != public;

  /// Parses a stored value.
  ///
  /// Defaults to [private], the most restrictive kind, so a corrupt or
  /// unrecognised value fails closed rather than exposing a conversation to the
  /// whole organization.
  static ChannelKind fromWire(String? value) => ChannelKind.values.firstWhere(
    (kind) => kind.wireName == value,
    orElse: () => ChannelKind.private,
  );
}

/// A conversation.
@immutable
class Channel {
  /// Creates a channel.
  const Channel({
    required this.id,
    required this.organizationId,
    required this.kind,
    required this.name,
    required this.createdAt,
    this.topic,
    this.purpose,
    this.createdBy,
    this.archived = false,
    this.memberIds = const {},
    this.importedFromSlackId,
  });

  /// Stable identifier, in [IdFormat] shape.
  final String id;

  /// The organization this channel belongs to.
  final String organizationId;

  /// What kind of conversation this is.
  final ChannelKind kind;

  /// Channel name.
  ///
  /// For a direct conversation this is a generated label; the interface shows
  /// participant names instead.
  final String name;

  /// When the channel was created.
  final DateTime createdAt;

  /// Short topic line shown in the channel header.
  final String? topic;

  /// Longer description of what the channel is for.
  final String? purpose;

  /// User id of whoever created it.
  final String? createdBy;

  /// Whether the channel is archived.
  ///
  /// Archived channels remain readable and remain listed, dimmed and sorted last.
  /// Migrated workspaces are full of them and their history is frequently the
  /// reason somebody migrated in the first place.
  final bool archived;

  /// Explicit member set.
  ///
  /// Populated for private, direct and group-direct channels. Public channels
  /// leave this empty and rely on organization membership, which avoids a member
  /// record per person per channel for channels everybody can read anyway.
  final Set<String> memberIds;

  /// The Slack channel id this was imported from.
  ///
  /// Retained so that a second import maps to the same channel rather than
  /// creating a duplicate, and so links in migrated messages resolve to a real
  /// channel.
  final String? importedFromSlackId;

  /// Whether this channel came from a migration.
  bool get isImported => importedFromSlackId != null;

  /// Whether access is decided by [memberIds] rather than organization membership.
  bool get hasAuthoritativeMemberList =>
      kind.requiresMemberList || memberIds.isNotEmpty;

  /// Reads a channel from its database record.
  factory Channel.fromJson(
    String organizationId,
    String id,
    Map<String, Object?> json,
  ) {
    final reader = JsonReader(json);
    return Channel(
      id: id,
      organizationId: organizationId,
      kind: ChannelKind.fromWire(reader.stringOrNull(ChannelFields.kind)),
      name: reader.stringOr(ChannelFields.name, ''),
      createdAt: reader.timestampOrEpoch(ChannelFields.createdAt),
      topic: reader.stringOrNull(ChannelFields.topic),
      purpose: reader.stringOrNull(ChannelFields.purpose),
      createdBy: reader.stringOrNull(ChannelFields.createdBy),
      archived: reader.boolOr(ChannelFields.archived, false),
      memberIds: reader.keySet(ChannelFields.memberIds),
      importedFromSlackId: reader.stringOrNull(ChannelFields.slackChannelId),
    );
  }

  /// Writes this channel to its database record.
  ///
  /// [ChannelFields.slackChannelId] is deliberately omitted. It is written only by
  /// the importer through the Admin SDK, and the security rules reject it from a
  /// client, because a forged provenance marker would corrupt import idempotency.
  Map<String, Object?> toJson() => {
    ChannelFields.kind: kind.wireName,
    ChannelFields.name: name,
    ChannelFields.createdAt: createdAt.millisecondsSinceEpoch,
    if (topic != null) ChannelFields.topic: topic,
    if (purpose != null) ChannelFields.purpose: purpose,
    if (createdBy != null) ChannelFields.createdBy: createdBy,
    ChannelFields.archived: archived,
    if (memberIds.isNotEmpty)
      ChannelFields.memberIds: {for (final id in memberIds) id: true},
  };

  /// Returns a copy with the given fields replaced.
  ///
  /// [id], [organizationId], [kind] and [createdAt] are not replaceable: changing
  /// any of them would make this a different channel, and doing so through a copy
  /// would hide that.
  Channel copyWith({
    String? name,
    String? topic,
    String? purpose,
    bool? archived,
    Set<String>? memberIds,
  }) {
    return Channel(
      id: id,
      organizationId: organizationId,
      kind: kind,
      name: name ?? this.name,
      createdAt: createdAt,
      topic: topic ?? this.topic,
      purpose: purpose ?? this.purpose,
      createdBy: createdBy,
      archived: archived ?? this.archived,
      memberIds: memberIds ?? this.memberIds,
      importedFromSlackId: importedFromSlackId,
    );
  }
}
