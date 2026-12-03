/// Reading and writing channels and messages.
///
/// Messages are written straight to the Realtime Database rather than through a
/// Cloud Function. That is the central cost decision in the product: a Function
/// per message would add an invocation and a possible cold start to the hottest
/// path in a chat app. It is safe because the security rules validate every field,
/// pin authorship to the caller and refuse writes to archived channels.
library;

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:nochat_core/nochat_core.dart';

import '../connections/connections.dart';
import '../mesh/mesh_coordinator.dart';
import '../outbox/outbox_store.dart';
import '../paths.dart';

/// How many messages to load in one page.
///
/// Alias of [PagingLimits.messagePageSize] so existing call sites keep a short
/// name while the number itself lives with the other limits.
const int kMessagePageSize = PagingLimits.messagePageSize;

@immutable
class MessagePage {
  const MessagePage({required this.messages, required this.hasMore});

  /// Oldest first, which is the order the list renders in.
  final List<Message> messages;

  /// False once the beginning of the channel has been reached, so the UI can stop
  /// asking and show the start of history rather than a permanent spinner.
  final bool hasMore;
}

class ChatRepository {
  ChatRepository({
    AppConnections? connections,
    FirebaseDatabase? database,
    IdGenerator? idGenerator,
    OutboxStore? outbox,
    Connectivity? connectivity,
    OutboxStore? inbox,
    MeshCoordinator? mesh,
    FirebaseStorage? storage,
  }) : _database = database ?? connections?.database ?? FirebaseDatabase.instance,
       _ids = idGenerator ?? IdGenerator(),
       _outbox = outbox ?? OutboxStore(),
       _connectivity = connectivity ?? Connectivity(),
       _inbox =
           inbox ?? OutboxStore(preferenceKey: OutboxStoreKeys.meshInbox),
       _injectedMesh = mesh,
       _storage = storage ?? connections?.storage ?? FirebaseStorage.instance {
    _startFlushing();
  }

  final FirebaseDatabase _database;
  final IdGenerator _ids;
  final OutboxStore _outbox;
  final Connectivity _connectivity;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  Timer? _retryTimer;
  bool _flushing = false;
  final OutboxStore _inbox;
  final MeshCoordinator? _injectedMesh;
  MeshCoordinator? _mesh;
  final FirebaseStorage _storage;

  /// Channels visible to the current user, kept live.
  ///
  /// The rules make a private channel unreadable to a non-member, so this returns
  /// only what the caller is allowed to see without any client-side filtering
  /// that could be bypassed.
  Stream<List<Channel>> watchChannels(String organizationId) {
    return _database.ref(DbPaths.channels(organizationId)).onValue.map((event) {
      final value = event.snapshot.value;
      if (value is! Map) return const <Channel>[];

      final channels = <Channel>[];
      for (final entry in value.entries) {
        final record = entry.value;
        if (record is! Map) continue;
        channels.add(
          Channel.fromJson(
            organizationId,
            entry.key.toString(),
            record.cast<String, Object?>(),
          ),
        );
      }

      // Archived channels sort last rather than being hidden. Migrated Slack
      // workspaces usually contain many archived channels, and the history in them
      // is exactly what somebody migrating wants to be able to find.
      channels.sort((a, b) {
        if (a.archived != b.archived) return a.archived ? 1 : -1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      return channels;
    });
  }

  /// The most recent page of a channel, kept live.
  ///
  /// `limitToLast` is what keeps this affordable. Because message ids sort
  /// chronologically, the database's own key ordering gives the newest messages
  /// with no index and no client-side sort, and imported history interleaves
  /// correctly with messages written since.
  Stream<List<Message>> watchRecentMessages(
    String organizationId,
    String channelId, {
    int limit = kMessagePageSize,
  }) {
    return _database
        .ref(DbPaths.messages(organizationId, channelId))
        .orderByKey()
        .limitToLast(limit)
        .onValue
        .map((event) => _decodeMessages(organizationId, channelId, event.snapshot.value));
  }

  /// Loads the page of history immediately before [beforeMessageId].
  ///
  /// This is how a migrated channel is read backwards without downloading all of
  /// it. `endBefore` is exclusive, so the anchor message is not returned twice.
  Future<MessagePage> loadOlderMessages(
    String organizationId,
    String channelId, {
    required String beforeMessageId,
    int limit = kMessagePageSize,
  }) async {
    final snapshot = await _database
        .ref(DbPaths.messages(organizationId, channelId))
        .orderByKey()
        .endBefore(beforeMessageId)
        // One extra, purely to answer "is there more" without a second query.
        .limitToLast(limit + 1)
        .get();

    final messages = _decodeMessages(organizationId, channelId, snapshot.value);
    final hasMore = messages.length > limit;
    return MessagePage(
      messages: hasMore ? messages.sublist(messages.length - limit) : messages,
      hasMore: hasMore,
    );
  }

  /// Replies in a thread, oldest first.
  ///
  /// Filtered on the client rather than by query. Ordering by the `tr` child would
  /// need a `.indexOn` and would still return one flat list per channel; threads
  /// are small and the enclosing page is already loaded, so this avoids the index
  /// and its write-time cost.
  List<Message> repliesFor(List<Message> messages, String rootId) {
    final replies = messages
        .where((message) => message.threadRootId == rootId)
        .toList(growable: false);
    return replies;
  }

  List<Message> _decodeMessages(
    String organizationId,
    String channelId,
    Object? raw,
  ) {
    if (raw is! Map) return const <Message>[];

    final messages = <Message>[];
    for (final entry in raw.entries) {
      final record = entry.value;
      if (record is! Map) continue;
      messages.add(
        Message.fromJson(
          organizationId,
          channelId,
          entry.key.toString(),
          record.cast<String, Object?>(),
        ),
      );
    }
    // Sorted by id rather than by timestamp. The id is what the database orders
    // by, so sorting the same way keeps pagination boundaries consistent; sorting
    // by `t` could disagree for messages composed offline.
    messages.sort((a, b) => a.id.compareTo(b.id));
    return messages;
  }

  /// Posts a message.
  ///
  /// Returns the id immediately so the caller can render optimistically. The id is
  /// generated on the client, not by `push()`, because the same id has to survive
  /// being relayed over a mesh and later reconciled with the cloud without turning
  /// into two messages.
  Future<String> sendMessage({
    required String organizationId,
    required String channelId,
    required String authorId,
    required String body,
    String? threadRootId,
    List<Attachment> attachments = const [],
  }) async {
    final trimmed = body.trim();
    if (trimmed.isEmpty && attachments.isEmpty) {
      throw ArgumentError.value(body, 'body', 'A message cannot be empty');
    }
    // Matches the ceiling in the security rules, so an over-long message fails
    // here with a clear reason instead of being rejected by the server.
    if (trimmed.length > MessageLimits.maxBodyLength) {
      throw ArgumentError.value(
        body,
        'body',
        'A message can be at most ${MessageLimits.maxBodyLength} characters',
      );
    }

    final messageId = _ids.next();
    final pending = Message(
      id: messageId,
      organizationId: organizationId,
      channelId: channelId,
      authorId: authorId,
      body: trimmed,
      createdAt: DateTime.now().toUtc(),
      threadRootId: threadRootId,
      attachments: attachments,
      deliveryState: DeliveryState.pending,
    );

    // Written locally first so a dropped connection never loses the text. The
    // composer can return immediately; the flush loop delivers when it can.
    // Nearby devices get a copy over LAN / Bluetooth in the same turn, so a
    // room without internet still sees the message.
    await _outbox.enqueue(pending);
    unawaited(_broadcastNearby(pending));
    unawaited(flushOutbox());
    return messageId;
  }

  /// Pending local sends plus messages that arrived over the mesh.
  Stream<List<Message>> watchPendingMessages(
    String organizationId,
    String channelId,
  ) {
    return _mergeMessageLists(
      _outbox.watchChannel(organizationId, channelId),
      _inbox.watchChannel(organizationId, channelId),
    );
  }

  Future<void> editMessage({
    required String organizationId,
    required String channelId,
    required String messageId,
    required String body,
  }) async {
    final trimmed = body.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(body, 'body', 'A message cannot be empty');
    }
    await _database.ref(DbPaths.message(organizationId, channelId, messageId)).update({
      MessageFields.body: trimmed,
      MessageFields.editedAt: ServerValue.timestamp,
    });
  }

  /// Deletes a message by writing a tombstone.
  ///
  /// The row is kept rather than removed so that a device which was offline at the
  /// time converges on the deletion, instead of finding a message it still holds
  /// missing from the server and re-propagating it.
  Future<void> deleteMessage({
    required String organizationId,
    required String channelId,
    required String messageId,
  }) async {
    await _database.ref(DbPaths.message(organizationId, channelId, messageId)).update({
      MessageFields.deletedAt: ServerValue.timestamp,
      // Cleared at the same moment as the tombstone is set. Leaving the body in
      // place would mean a "deleted" message was still readable by anybody
      // watching the raw node.
      MessageFields.body: '',
    });
  }

  Future<void> toggleReaction({
    required String organizationId,
    required String channelId,
    required String messageId,
    required String emoji,
    required String userId,
    required bool add,
  }) async {
    final reference = _database.ref(
      DbPaths.reaction(organizationId, channelId, messageId, emoji, userId),
    );
    // A null write removes the key. Setting false would leave a record behind that
    // still counts as a child and would have to be filtered everywhere.
    await reference.set(add ? true : null);
  }

  Future<String> createChannel({
    required String organizationId,
    required String creatorId,
    required String name,
    required ChannelKind kind,
    Set<String> memberIds = const {},
    String? topic,
  }) async {
    final channelId = _ids.next();
    final members = kind == ChannelKind.public
        ? memberIds
        // The rules require a private channel to include its creator, so it
        // cannot be created already orphaned.
        : {...memberIds, creatorId};

    await _database.ref(DbPaths.channel(organizationId, channelId)).set({
      ChannelFields.kind: kind.wireName,
      ChannelFields.name: name.trim(),
      ChannelFields.createdAt: ServerValue.timestamp,
      ChannelFields.createdBy: creatorId,
      ChannelFields.archived: false,
      if (topic != null && topic.trim().isNotEmpty)
        ChannelFields.topic: topic.trim(),
      if (members.isNotEmpty)
        ChannelFields.memberIds: {for (final id in members) id: true},
    });
    return channelId;
  }

  Future<void> markChannelRead({
    required String organizationId,
    required String userId,
    required String channelId,
  }) async {
    await _database
        .ref(DbPaths.readCursor(organizationId, userId, channelId))
        .set(ServerValue.timestamp);
  }

  /// The read cursor per channel, for unread badges.
  Stream<Map<String, int>> watchReadCursors(String organizationId, String userId) {
    return _database
        .ref(DbPaths.readCursors(organizationId, userId))
        .onValue
        .map((event) {
          final value = event.snapshot.value;
          if (value is! Map) return const <String, int>{};
          final cursors = <String, int>{};
          for (final entry in value.entries) {
            final at = entry.value;
            if (at is num) cursors[entry.key.toString()] = at.toInt();
          }
          return cursors;
        });
  }

  /// Tries to deliver every queued message to the Realtime Database.
  ///
  /// Safe to call often. A permission failure is marked failed and not retried;
  /// a network failure is left queued for the next pass.
  Future<void> flushOutbox() async {
    if (_flushing) return;
    _flushing = true;
    try {
      final pending = await _outbox.pending();
      for (final message in pending) {
        if (message.deliveryState == DeliveryState.failed) continue;
        try {
          await _database
              .ref(
                DbPaths.message(
                  message.organizationId,
                  message.channelId,
                  message.id,
                ),
              )
              .set({
                MessageFields.authorId: message.authorId,
                MessageFields.body: message.body,
                MessageFields.createdAt: message.createdAt.millisecondsSinceEpoch,
                if (message.threadRootId != null)
                  MessageFields.threadRootId: message.threadRootId,
                if (message.attachments.isNotEmpty)
                  MessageFields.attachments: [
                    for (final attachment in message.attachments)
                      attachment.toJson(),
                  ],
              });
          if (message.threadRootId != null) {
            await _database
                .ref(
                  DbPaths.message(
                    message.organizationId,
                    message.channelId,
                    message.threadRootId!,
                  ),
                )
                .update({
                  MessageFields.replyCount: ServerValue.increment(1),
                });
          }
          await _outbox.remove(message.id);
        } catch (error) {
          if (_isPermanentWriteFailure(error)) {
            await _outbox.markFailed(message.id);
          } else {
            break;
          }
        }
      }
    } finally {
      _flushing = false;
    }
  }

  void _startFlushing() {
    unawaited(flushOutbox());
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen((
      _,
    ) {
      unawaited(flushOutbox());
    });
    _retryTimer = Timer.periodic(OutboxLimits.retryInterval, (_) {
      unawaited(flushOutbox());
    });
  }

  /// Permission and validation errors will fail the same way again.
  bool _isPermanentWriteFailure(Object error) {
    final text = error.toString().toLowerCase();
    return text.contains('permission') ||
        text.contains('denied') ||
        text.contains('invalid') ||
        text.contains('validation');
  }

  Future<void> dispose() async {
    await _connectivitySubscription?.cancel();
    _retryTimer?.cancel();
    await stopMesh();
    await _outbox.dispose();
    await _inbox.dispose();
  }

  /// Opens LAN and Bluetooth so this device can send and receive nearby.
  ///
  /// [organizationIds] is the membership gate: a packet for any other
  /// organization is dropped, even if it is well formed.
  Future<void> startMesh({
    required String userId,
    required Set<String> organizationIds,
  }) async {
    _mesh ??=
        _injectedMesh ??
        MeshCoordinator(
          inbox: _inbox,
          messagesToReplay: _messagesForMeshReplay,
        );
    _mesh!.updateOrganizations(organizationIds);
    await _mesh!.start(userId: userId, organizationIds: organizationIds);
  }

  Future<void> stopMesh() async {
    await _mesh?.stop();
  }

  Future<void> _broadcastNearby(Message message) async {
    final mesh = _mesh;
    if (mesh == null) return;
    try {
      await mesh.broadcast(message);
      await _outbox.markInFlight(message.id);
    } catch (error) {
      debugPrint('ChatRepository: nearby broadcast failed ($error)');
    }
  }

  /// Combines two live lists, emitting whenever either side changes.
  Stream<List<Message>> _mergeMessageLists(
    Stream<List<Message>> first,
    Stream<List<Message>> second,
  ) {
    late StreamController<List<Message>> controller;
    List<Message> latestFirst = const [];
    List<Message> latestSecond = const [];
    StreamSubscription<List<Message>>? firstSubscription;
    StreamSubscription<List<Message>>? secondSubscription;

    void emit() {
      if (!controller.isClosed) {
        controller.add([...latestFirst, ...latestSecond]);
      }
    }

    controller = StreamController<List<Message>>(
      onListen: () {
        firstSubscription = first.listen((value) {
          latestFirst = value;
          emit();
        });
        secondSubscription = second.listen((value) {
          latestSecond = value;
          emit();
        });
      },
      onCancel: () async {
        await firstSubscription?.cancel();
        await secondSubscription?.cancel();
      },
    );
    return controller.stream;
  }

  /// Outbox plus mesh inbox, so a relay can offer A’s message to E.
  Future<List<Message>> _messagesForMeshReplay() async {
    final authored = await _outbox.pending();
    final carried = await _inbox.pending();
    final seen = <String>{};
    final merged = <Message>[];
    for (final message in [...authored, ...carried]) {
      if (seen.add(message.id)) {
        merged.add(message);
      }
    }
    return merged;
  }

  /// Uploads bytes to this organization's channel folder.
  Future<Attachment> uploadAttachment({
    required String organizationId,
    required String channelId,
    required String fileName,
    required List<int> bytes,
    String? mimeType,
  }) async {
    final attachmentId = _ids.next();
    final safeName = fileName.replaceAll(RegExp(r'[/\\]'), '_');
    final path = StoragePaths.upload(
      organizationId,
      channelId,
      '${attachmentId}_$safeName',
    );
    await _storage
        .ref(path)
        .putData(
          Uint8List.fromList(bytes),
          SettableMetadata(contentType: mimeType),
        );
    return Attachment(
      id: attachmentId,
      name: fileName,
      storagePath: path,
      mimeType: mimeType,
      sizeBytes: bytes.length,
    );
  }

  Future<Uri> attachmentDownloadUri(String storagePath) async {
    final url = await _storage.ref(storagePath).getDownloadURL();
    return Uri.parse(url);
  }

  /// Recent messages whose body contains [query], newest last.
  Future<List<Message>> searchMessages({
    required String organizationId,
    required List<String> channelIds,
    required String query,
    int perChannel = 100,
  }) async {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty || channelIds.isEmpty) return const [];

    final pages = await Future.wait(
      channelIds.map((channelId) async {
        final snapshot = await _database
            .ref(DbPaths.messages(organizationId, channelId))
            .orderByKey()
            .limitToLast(perChannel)
            .get();
        return _decodeMessages(organizationId, channelId, snapshot.value);
      }),
    );

    final hits = <Message>[];
    for (final messages in pages) {
      for (final message in messages) {
        if (message.isDeleted) continue;
        if (message.body.toLowerCase().contains(needle)) {
          hits.add(message);
        }
      }
    }
    hits.sort((a, b) => a.id.compareTo(b.id));
    return hits;
  }

  Future<void> setPresence({
    required String organizationId,
    required String userId,
    String state = PresenceStateValues.active,
  }) async {
    await _database.ref(DbPaths.presence(organizationId, userId)).set({
      PresenceFields.state: state,
      PresenceFields.heartbeatAt: ServerValue.timestamp,
    });
  }

  Stream<Map<String, String>> watchPresence(String organizationId) {
    return _database.ref('${DbSegments.organizations}/$organizationId/${DbSegments.presence}').onValue.map((
      event,
    ) {
      final value = event.snapshot.value;
      if (value is! Map) return const <String, String>{};
      final now = DateTime.now().toUtc();
      final states = <String, String>{};
      for (final entry in value.entries) {
        final record = entry.value;
        if (record is! Map) continue;
        final heartbeat = record[PresenceFields.heartbeatAt];
        if (heartbeat is! num) continue;
        final at = DateTime.fromMillisecondsSinceEpoch(
          heartbeat.toInt(),
          isUtc: true,
        );
        if (now.difference(at) > PresenceTimings.presenceExpiry) continue;
        final state = record[PresenceFields.state];
        if (state is String && state.isNotEmpty) {
          states[entry.key.toString()] = state;
        }
      }
      return states;
    });
  }

  Future<void> setTyping({
    required String organizationId,
    required String channelId,
    required String userId,
  }) async {
    await _database
        .ref(DbPaths.typing(organizationId, channelId, userId))
        .set(ServerValue.timestamp);
  }

  Stream<List<String>> watchTyping({
    required String organizationId,
    required String channelId,
    required String localUserId,
  }) {
    return _database
        .ref(
          '${DbSegments.organizations}/$organizationId/${DbSegments.typing}/$channelId',
        )
        .onValue
        .map((event) {
          final value = event.snapshot.value;
          if (value is! Map) return const <String>[];
          final now = DateTime.now().toUtc();
          final typers = <String>[];
          for (final entry in value.entries) {
            final userId = entry.key.toString();
            if (userId == localUserId) continue;
            final at = entry.value;
            if (at is! num) continue;
            final stamped = DateTime.fromMillisecondsSinceEpoch(
              at.toInt(),
              isUtc: true,
            );
            if (now.difference(stamped) > PresenceTimings.typingExpiry) {
              continue;
            }
            typers.add(userId);
          }
          return typers;
        });
  }

  Future<void> registerFcmToken({
    required String userId,
    required String token,
  }) async {
    final tokenId = token
        .replaceAll('.', '_')
        .replaceAll('#', '_')
        .replaceAll('[', '_')
        .replaceAll(']', '_')
        .replaceAll('/', '_');
    await _database.ref(DbPaths.fcmToken(userId, tokenId)).set({
      FcmTokenFields.token: token,
      FcmTokenFields.updatedAt: ServerValue.timestamp,
    });
  }
}
