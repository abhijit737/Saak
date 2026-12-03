/// Every Realtime Database field key used by nochat, in one place.
///
/// The keys are one or two characters rather than readable words on purpose.
/// Realtime Database bills bytes transferred, and a field name is re-sent with
/// every copy of every record, so field names are a recurring cost rather than a
/// one-off. A channel with a hundred thousand messages pays for `authorId`
/// a hundred thousand times; it pays for `a` once per message instead.
///
/// The trade-off is that the keys are meaningless on sight, which is exactly why
/// they are declared here with names next to them rather than written inline as
/// string literals. A literal `'tr'` in a serialiser is unreviewable, and a typo
/// in one does not throw: it reads an absent field and looks like missing data.
///
/// These names are also duplicated on the server, in
/// `functions/src/constants/field-keys.ts`. Both files are the wire format, so a
/// change to either without the other is a data corruption, not a compile error.
library;

/// Field keys for `/orgs/$orgId/meta`.
abstract final class OrgFields {
  /// Organization display name. String.
  static const String name = 'n';

  /// Creation time, milliseconds since epoch. Number.
  static const String createdAt = 'c';

  /// Billing plan identifier. String.
  static const String plan = 'p';

  /// Whether writes are frozen for non-payment or policy. Boolean.
  ///
  /// Read by the security rules on every write, which is why it sits at the top
  /// of `meta` rather than inside a nested settings object: rules pay for the
  /// depth of every path they traverse.
  static const String suspended = 's';

  /// Nested recording policy. Object, keyed by [RecordingFields].
  static const String recording = 'rec';
}

/// Field keys for the recording policy nested under `/orgs/$orgId/meta/rec`.
abstract final class RecordingFields {
  /// Whether recording is available at all in this organization. Boolean.
  static const String enabled = 'e';

  /// Consent mode wire value, one of [ConsentModeValues]. String.
  static const String consentMode = 'cm';

  /// How many days a recording is retained before deletion. Number.
  static const String retentionDays = 'rd';

  /// Set of user ids individually permitted to record. Object of id to `true`.
  static const String allowedRecorders = 'ar';

  /// Whether direct-message huddles may be recorded. Boolean.
  static const String allowDirectMessageHuddles = 'dm';
}

/// Field keys for `/orgs/$orgId/members/$userId`.
abstract final class MemberFields {
  /// Role wire value, one of [RoleValues]. String.
  ///
  /// Never writable by a client. The security rules refuse writes to this key at
  /// every level, so privilege escalation is impossible from a device regardless
  /// of application bugs.
  static const String role = 'r';

  /// Join time, milliseconds since epoch. Number.
  static const String joinedAt = 'j';

  /// Display name. String.
  ///
  /// Normally absent, because a real member's name comes from their account. It
  /// is populated for the placeholder members a migration creates, which is what
  /// keeps imported history from a departed colleague readable.
  static const String displayName = 'dn';

  /// Whether this membership is revoked. Boolean.
  ///
  /// Departure is a deactivation rather than a deletion. Removing the record
  /// would leave every message the person wrote attributed to an id with no name,
  /// silently damaging the history of every channel they posted in.
  static const String deactivated = 'd';

  /// Permissions granted to this individual on top of their role.
  ///
  /// Object of permission name to `true`. The motivating case is letting a named
  /// producer record huddles without granting them the whole admin role.
  static const String extraPermissions = 'xp';
}

/// Field keys for `/orgs/$orgId/channels/$channelId`.
abstract final class ChannelFields {
  /// Channel kind wire value, one of [ChannelKindValues]. String.
  static const String kind = 'k';

  /// Channel name. String.
  static const String name = 'n';

  /// Creation time, milliseconds since epoch. Number.
  static const String createdAt = 'c';

  /// Topic line shown in the channel header. String.
  static const String topic = 't';

  /// Longer description of the channel's purpose. String.
  static const String purpose = 'pu';

  /// User id of the creator. String.
  static const String createdBy = 'cb';

  /// Whether the channel is archived. Boolean.
  ///
  /// Archived channels stay readable and stay listed. Migrated workspaces are
  /// full of them and their history is often the reason somebody migrated.
  static const String archived = 'a';

  /// Explicit member set, for private and direct channels. Object of id to `true`.
  ///
  /// Left empty for public channels, which rely on organization membership. A
  /// member record per person per public channel would be a write per join for no
  /// authorization benefit.
  static const String memberIds = 'm';

  /// The Slack channel id this channel was imported from. String.
  ///
  /// Written only by the importer through the Admin SDK. It is what makes a
  /// second import update the same channel instead of creating a twin beside it.
  static const String slackChannelId = 'sid';
}

/// Field keys for `/orgs/$orgId/messages/$channelId/$messageId`.
abstract final class MessageFields {
  /// Author user id. String.
  ///
  /// Pinned to the caller on create and frozen afterwards by the security rules,
  /// so a message can never be attributed to somebody else.
  static const String authorId = 'a';

  /// Message body in nochat markup. String.
  static const String body = 'b';

  /// Creation time, milliseconds since epoch. Number.
  static const String createdAt = 't';

  /// Id of the message that started the thread. String.
  ///
  /// Absent on a top-level message. Slack's `thread_ts` maps onto this.
  static const String threadRootId = 'tr';

  /// Last edit time, milliseconds since epoch. Number.
  static const String editedAt = 'e';

  /// Deletion time, milliseconds since epoch. Number.
  ///
  /// Deletion writes a tombstone rather than removing the row, so a device that
  /// was offline at the time converges on the deletion instead of finding the
  /// message gone from the server and re-propagating the copy it still holds.
  static const String deletedAt = 'del';

  /// Attachment list. Array of objects keyed by [AttachmentFields].
  static const String attachments = 'at';

  /// Reactions, as emoji name to an object of reactor id to `true`.
  static const String reactions = 'rx';

  /// Number of replies in this message's thread. Number.
  ///
  /// Denormalised so a channel list can show reply counts without reading every
  /// reply, which would be one query per visible message.
  static const String replyCount = 'rc';

  /// Provenance for a migrated message, such as `slack`. String.
  ///
  /// Written only by the importer. A client asserting it could disguise a forged
  /// message as migrated history, which is precisely what a reader would trust.
  static const String importedFrom = 'imp';

  /// Generated-event subtype, such as `channel_join`. String.
  ///
  /// Present on events rather than on messages a person typed. Rendered quietly,
  /// so a migrated channel keeps a complete history without the events competing
  /// with the conversation.
  static const String systemEvent = 'sub';
}

/// Field keys for an entry in [MessageFields.attachments].
abstract final class AttachmentFields {
  /// Stable attachment identifier. String.
  static const String id = 'id';

  /// Original file name. String.
  static const String name = 'n';

  /// Path within our own Cloud Storage bucket. String.
  ///
  /// Never a third-party URL. A Slack export contains links that need Slack
  /// credentials and stop resolving once the source workspace is gone, so an
  /// import copies the bytes across while it still can.
  static const String storagePath = 'p';

  /// MIME type. String.
  static const String mimeType = 'mt';

  /// Size in bytes. Number.
  static const String sizeBytes = 'sz';

  /// Pixel width, for images. Number.
  static const String width = 'w';

  /// Pixel height, for images. Number.
  static const String height = 'h';
}

/// Field keys for `/orgs/$orgId/presence/$userId`.
abstract final class PresenceFields {
  /// Presence state wire value, one of [PresenceStateValues]. String.
  static const String state = 's';

  /// Last heartbeat, milliseconds since epoch. Number.
  ///
  /// Windows has no native Firebase SDK and therefore no `onDisconnect`, so
  /// presence there is a heartbeat that a scheduled sweeper expires. Every
  /// platform writes it, so one sweeper handles all of them.
  static const String heartbeatAt = 'hb';
}

/// Field keys for a consent record under `/orgs/$orgId/recordings/$id/consent`.
abstract final class ConsentFields {
  /// Whether this participant agreed. Boolean.
  static const String granted = 'granted';

  /// When they answered, milliseconds since epoch. Number.
  static const String answeredAt = 'at';
}

/// Field keys for an entry in `/orgs/$orgId/audit`.
abstract final class AuditFields {
  /// Action identifier. String.
  static const String action = 'a';

  /// User id of whoever performed the action. String.
  static const String actorUserId = 'u';

  /// When it happened, milliseconds since epoch. Number.
  static const String occurredAt = 't';

  /// The member, channel or message acted upon. String.
  static const String targetId = 'tg';

  /// Additional non-sensitive context. Object.
  static const String detail = 'd';

  /// Correlation identifier tying the entry to the request that produced it. String.
  static const String correlationId = 'c';
}

/// Field keys for an entry in `/orgs/$orgId/imports`.
abstract final class ImportFields {
  /// Job status wire value, one of [ImportStatusValues]. String.
  static const String status = 'status';

  /// Channels finished so far. Number.
  static const String channelsDone = 'channelsDone';

  /// Channels in the job overall. Number.
  static const String channelsTotal = 'channelsTotal';

  /// Messages written so far. Number.
  static const String messagesImported = 'messagesImported';

  /// Attachments copied into our storage. Number.
  static const String filesCopied = 'filesCopied';

  /// Attachments that could not be copied. Number.
  static const String filesSkipped = 'filesSkipped';

  /// Job start time, milliseconds since epoch. Number.
  static const String startedAt = 'startedAt';

  /// Job finish time, milliseconds since epoch. Number.
  static const String finishedAt = 'finishedAt';

  /// Failure summary, safe to show an admin. String.
  static const String error = 'error';
}

/// Field keys for `/orgs/$orgId/huddles/$channelId`.
abstract final class HuddleFields {
  /// LiveKit room name. String.
  static const String roomName = 'rn';

  /// User id of whoever started the huddle. String.
  static const String startedBy = 'sb';

  /// Start time, milliseconds since epoch. Number.
  static const String startedAt = 'sa';

  /// Optional topic line. String.
  static const String topic = 't';

  /// Participants, as user id to `true`. Object.
  static const String participants = 'p';

  /// Whether a recording is in progress. Boolean.
  static const String recording = 'rec';

  /// Recording session id, when one is running. String.
  static const String recordingId = 'rid';

  /// LiveKit egress id, when egress was started. String.
  static const String egressId = 'eg';
}

/// Field keys for `/users/$userId/fcmTokens/$tokenId`.
abstract final class FcmTokenFields {
  /// Device token. String.
  static const String token = 't';

  /// Last registration time, milliseconds since epoch. Number.
  static const String updatedAt = 'ua';
}
