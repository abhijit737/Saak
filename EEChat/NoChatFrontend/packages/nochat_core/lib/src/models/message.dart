/// Message and attachment models.
library;

import 'package:meta/meta.dart';

import '../constants/field_keys.dart';
import '../constants/wire_values.dart';
import 'json_reader.dart';

/// How far along a message is in getting somewhere.
///
/// Delivery state is a property of the local record rather than something inferred
/// from whether a network call returned, because a message may be composed offline,
/// relayed over a mesh, and only later reconciled with the cloud. The interface
/// renders from this, so it never has to ask a transport anything.
enum DeliveryState {
  /// Written locally and rendered optimistically, not yet handed to a transport.
  pending(DeliveryStateValues.pending),

  /// Accepted by some transport but not yet durable in the cloud.
  ///
  /// A message relayed peer-to-peer sits here, which is why this is distinct from
  /// [sent]: it has been delivered to somebody, but it is not yet safe.
  inFlight(DeliveryStateValues.inFlight),

  /// Durable in the cloud.
  sent(DeliveryStateValues.sent),

  /// Permanently rejected. Retrying will not help, so the interface must say so.
  failed(DeliveryStateValues.failed);

  /// Associates the enum value with its local representation.
  const DeliveryState(this.wireName);

  /// The value used when persisting to the local store.
  final String wireName;

  /// Parses a stored value, defaulting to [sent].
  ///
  /// [sent] is the right default because anything read back from the shared
  /// datastore is by definition already durable.
  static DeliveryState fromWire(String? value) =>
      DeliveryState.values.firstWhere(
        (state) => state.wireName == value,
        orElse: () => DeliveryState.sent,
      );
}

/// A file attached to a message.
@immutable
class Attachment {
  /// Creates an attachment.
  const Attachment({
    required this.id,
    required this.name,
    required this.storagePath,
    this.mimeType,
    this.sizeBytes,
    this.width,
    this.height,
  });

  /// Stable identifier.
  ///
  /// For an imported attachment this is the original Slack file id, which is what
  /// makes a re-run of an import recognise a file it already copied.
  final String id;

  /// Original file name, shown to the reader.
  final String name;

  /// Path within our own Cloud Storage bucket.
  ///
  /// Never a third-party URL. A Slack export contains links that require Slack
  /// credentials to fetch and stop resolving once the source workspace is gone, so
  /// an import copies the bytes across while it still can.
  final String storagePath;

  /// MIME type, where known.
  final String? mimeType;

  /// Size in bytes, where known.
  final int? sizeBytes;

  /// Pixel width, for images.
  final int? width;

  /// Pixel height, for images.
  final int? height;

  /// Whether this attachment can be laid out before it loads.
  ///
  /// Knowing the dimensions in advance avoids the message list jumping as images
  /// arrive, which is especially visible when scrolling back through history.
  bool get hasKnownDimensions => width != null && height != null;

  /// Reads an attachment from its database record.
  factory Attachment.fromJson(Map<String, Object?> json) {
    final reader = JsonReader(json);
    return Attachment(
      id: reader.stringOr(AttachmentFields.id, ''),
      name: reader.stringOr(AttachmentFields.name, ''),
      storagePath: reader.stringOr(AttachmentFields.storagePath, ''),
      mimeType: reader.stringOrNull(AttachmentFields.mimeType),
      sizeBytes: reader.intOrNull(AttachmentFields.sizeBytes),
      width: reader.intOrNull(AttachmentFields.width),
      height: reader.intOrNull(AttachmentFields.height),
    );
  }

  /// Writes this attachment to its database record.
  Map<String, Object?> toJson() => {
    AttachmentFields.id: id,
    AttachmentFields.name: name,
    AttachmentFields.storagePath: storagePath,
    if (mimeType != null) AttachmentFields.mimeType: mimeType,
    if (sizeBytes != null) AttachmentFields.sizeBytes: sizeBytes,
    if (width != null) AttachmentFields.width: width,
    if (height != null) AttachmentFields.height: height,
  };
}

/// A message.
@immutable
class Message {
  /// Creates a message.
  const Message({
    required this.id,
    required this.organizationId,
    required this.channelId,
    required this.authorId,
    required this.body,
    required this.createdAt,
    this.threadRootId,
    this.editedAt,
    this.deletedAt,
    this.attachments = const [],
    this.reactions = const {},
    this.replyCount = 0,
    this.deliveryState = DeliveryState.sent,
    this.importedFrom,
    this.systemEvent,
  });

  /// Stable identifier, in [IdFormat] shape.
  ///
  /// Sorts chronologically, which is what gives ordered history straight from the
  /// database's key ordering with no index and no client-side sort.
  final String id;

  /// The organization this message belongs to.
  final String organizationId;

  /// The channel this message belongs to.
  final String channelId;

  /// User id of the author.
  ///
  /// May be a placeholder id for an imported message whose author has no nochat
  /// account.
  final String authorId;

  /// Message body in nochat markup. See [BodyMarkup].
  final String body;

  /// When the message was created.
  final DateTime createdAt;

  /// Id of the message that started the thread, or null for a top-level message.
  ///
  /// Slack's `thread_ts` maps directly onto this.
  final String? threadRootId;

  /// When the body was last edited, or null if never.
  final DateTime? editedAt;

  /// When the message was deleted, or null if it has not been.
  ///
  /// Deletion is a tombstone rather than a row removal, so that a peer which was
  /// offline when the deletion happened converges on the deletion instead of
  /// finding the message gone from the server and re-propagating the copy it holds.
  final DateTime? deletedAt;

  /// Files attached to this message.
  final List<Attachment> attachments;

  /// Emoji shortname to the set of user ids who reacted with it.
  final Map<String, Set<String>> reactions;

  /// Number of replies in this message's thread.
  ///
  /// Denormalised so a channel can show reply counts without querying for the
  /// replies of every visible message.
  final int replyCount;

  /// Local delivery state.
  ///
  /// Never persisted to the shared datastore, where one device's notion of "sent"
  /// would be meaningless to another.
  final DeliveryState deliveryState;

  /// Provenance for a migrated message, such as [ImportSourceValues.slack].
  ///
  /// Lets the interface mark imported history, which is what a person who has just
  /// migrated wants to be able to see at a glance.
  final String? importedFrom;

  /// Generated-event subtype, such as `channel_join`.
  ///
  /// Slack exports are full of these. They are kept rather than discarded so a
  /// migrated channel's history is complete, and rendered quietly so they do not
  /// compete with the conversation.
  final String? systemEvent;

  /// Whether this message has been deleted.
  bool get isDeleted => deletedAt != null;

  /// Whether this message is a reply within a thread.
  bool get isThreadReply => threadRootId != null;

  /// Whether this is a generated event rather than something a person typed.
  bool get isSystem => systemEvent != null;

  /// Whether this message was edited after it was sent.
  bool get isEdited => editedAt != null;

  /// Whether this message came from a migration.
  bool get isImported => importedFrom != null;

  /// Whether this message is safe to render as ordinary conversation.
  bool get isVisibleConversation => !isDeleted && !isSystem;

  /// Reads a message from its database record.
  factory Message.fromJson(
    String organizationId,
    String channelId,
    String id,
    Map<String, Object?> json,
  ) {
    final reader = JsonReader(json);
    return Message(
      id: id,
      organizationId: organizationId,
      channelId: channelId,
      authorId: reader.stringOr(MessageFields.authorId, ''),
      body: reader.stringOr(MessageFields.body, ''),
      createdAt: reader.timestampOrEpoch(MessageFields.createdAt),
      threadRootId: reader.stringOrNull(MessageFields.threadRootId),
      editedAt: reader.timestampOrNull(MessageFields.editedAt),
      deletedAt: reader.timestampOrNull(MessageFields.deletedAt),
      attachments: reader
          .objectList(MessageFields.attachments)
          .map(Attachment.fromJson)
          .toList(growable: false),
      reactions: reader.keySetMap(MessageFields.reactions),
      replyCount: reader.intOr(MessageFields.replyCount, 0),
      importedFrom: reader.stringOrNull(MessageFields.importedFrom),
      systemEvent: reader.stringOrNull(MessageFields.systemEvent),
    );
  }

  /// Writes this message to its database record.
  ///
  /// [deliveryState] is absent because it is local bookkeeping, and
  /// [MessageFields.importedFrom] is absent because the security rules reject it
  /// from a client: a forged provenance marker could disguise a fabricated message
  /// as migrated history, which is exactly what a reader would trust.
  Map<String, Object?> toJson() => {
    MessageFields.authorId: authorId,
    MessageFields.body: body,
    MessageFields.createdAt: createdAt.millisecondsSinceEpoch,
    if (threadRootId != null) MessageFields.threadRootId: threadRootId,
    if (editedAt != null)
      MessageFields.editedAt: editedAt!.millisecondsSinceEpoch,
    if (deletedAt != null)
      MessageFields.deletedAt: deletedAt!.millisecondsSinceEpoch,
    if (attachments.isNotEmpty)
      MessageFields.attachments: [
        for (final attachment in attachments) attachment.toJson(),
      ],
    if (reactions.isNotEmpty)
      MessageFields.reactions: {
        for (final entry in reactions.entries)
          entry.key: {for (final userId in entry.value) userId: true},
      },
    if (replyCount > 0) MessageFields.replyCount: replyCount,
    if (systemEvent != null) MessageFields.systemEvent: systemEvent,
  };

  /// Returns a copy with the given fields replaced.
  ///
  /// Identity, authorship, channel and creation time are not replaceable. The
  /// security rules freeze all four after creation, so allowing a copy to change
  /// them would let local state diverge from what the server will accept.
  Message copyWith({
    String? body,
    DateTime? editedAt,
    DateTime? deletedAt,
    Map<String, Set<String>>? reactions,
    int? replyCount,
    DeliveryState? deliveryState,
  }) {
    return Message(
      id: id,
      organizationId: organizationId,
      channelId: channelId,
      authorId: authorId,
      body: body ?? this.body,
      createdAt: createdAt,
      threadRootId: threadRootId,
      editedAt: editedAt ?? this.editedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      attachments: attachments,
      reactions: reactions ?? this.reactions,
      replyCount: replyCount ?? this.replyCount,
      deliveryState: deliveryState ?? this.deliveryState,
      importedFrom: importedFrom,
      systemEvent: systemEvent,
    );
  }
}
