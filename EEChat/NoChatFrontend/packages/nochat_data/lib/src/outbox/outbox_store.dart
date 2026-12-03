/// Device-local queue of messages that have not yet reached the cloud.
///
/// A message composed while offline is written here first. When the network
/// returns, [ChatRepository] reads this store and writes each row to the
/// Realtime Database. The shared datastore never sees [DeliveryState]; that
/// is local bookkeeping only.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nochat_core/nochat_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preference key for the serialised outbox.
abstract final class OutboxStoreKeys {
  static const String pendingMessages = 'nochat.outbox.pending.v1';

  /// Messages received from a nearby device and not yet seen in the cloud.
  static const String meshInbox = 'nochat.mesh.inbox.v1';
}

/// Persists pending messages on this device.
class OutboxStore {
  OutboxStore({
    SharedPreferences? preferences,
    this.preferenceKey = OutboxStoreKeys.pendingMessages,
  }) : _injected = preferences;

  final SharedPreferences? _injected;
  SharedPreferences? _preferences;
  final StreamController<List<Message>> _changes =
      StreamController<List<Message>>.broadcast();

  List<Message> _cache = const [];
  bool _loaded = false;

  /// SharedPreferences key this instance reads and writes.
  final String preferenceKey;

  /// Live view of every pending message on this device.
  Stream<List<Message>> watch() async* {
    await _ensureLoaded();
    yield List<Message>.unmodifiable(_cache);
    yield* _changes.stream;
  }

  /// Pending messages for one channel, oldest first.
  Stream<List<Message>> watchChannel(
    String organizationId,
    String channelId,
  ) {
    return watch().map(
      (all) => all
          .where(
            (message) =>
                message.organizationId == organizationId &&
                message.channelId == channelId,
          )
          .toList(growable: false),
    );
  }

  Future<List<Message>> pending() async {
    await _ensureLoaded();
    return List<Message>.unmodifiable(_cache);
  }

  /// Adds [message] to the local queue.
  ///
  /// Drops the oldest row if the queue is at [OutboxLimits.maxPendingMessages]
  /// so a device left offline for weeks cannot grow without bound.
  Future<void> enqueue(Message message) async {
    await _ensureLoaded();
    final next = [..._cache.where((row) => row.id != message.id), message];
    if (next.length > OutboxLimits.maxPendingMessages) {
      next.removeRange(0, next.length - OutboxLimits.maxPendingMessages);
    }
    await _write(next);
  }

  Future<void> remove(String messageId) async {
    await _ensureLoaded();
    await _write(_cache.where((row) => row.id != messageId).toList());
  }

  Future<void> markInFlight(String messageId) async {
    await _ensureLoaded();
    await _write([
      for (final row in _cache)
        if (row.id == messageId)
          row.copyWith(deliveryState: DeliveryState.inFlight)
        else
          row,
    ]);
  }

  Future<void> markFailed(String messageId) async {
    await _ensureLoaded();
    await _write([
      for (final row in _cache)
        if (row.id == messageId)
          row.copyWith(deliveryState: DeliveryState.failed)
        else
          row,
    ]);
  }

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    final preferences =
        _injected ?? (_preferences ??= await SharedPreferences.getInstance());
    final raw = preferences.getString(preferenceKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _cache = [
            for (final entry in decoded.whereType<Map>())
              _fromRecord(entry.cast<String, Object?>()),
          ];
        }
      } catch (error) {
        debugPrint('OutboxStore: ignoring unreadable queue ($error)');
        _cache = const [];
      }
    }
    _loaded = true;
  }

  Future<void> _write(List<Message> next) async {
    _cache = next;
    final preferences =
        _injected ?? (_preferences ??= await SharedPreferences.getInstance());
    await preferences.setString(
      preferenceKey,
      jsonEncode([for (final message in next) _toRecord(message)]),
    );
    if (!_changes.isClosed) {
      _changes.add(List<Message>.unmodifiable(_cache));
    }
  }

  Map<String, Object?> _toRecord(Message message) => {
    'id': message.id,
    'organizationId': message.organizationId,
    'channelId': message.channelId,
    'authorId': message.authorId,
    'body': message.body,
    'createdAt': message.createdAt.millisecondsSinceEpoch,
    if (message.threadRootId != null) 'threadRootId': message.threadRootId,
    'deliveryState': message.deliveryState.wireName,
    if (message.attachments.isNotEmpty)
      'attachments': [
        for (final attachment in message.attachments) attachment.toJson(),
      ],
  };

  Message _fromRecord(Map<String, Object?> json) {
    final createdAt = json['createdAt'];
    return Message(
      id: json['id'] as String? ?? '',
      organizationId: json['organizationId'] as String? ?? '',
      channelId: json['channelId'] as String? ?? '',
      authorId: json['authorId'] as String? ?? '',
      body: json['body'] as String? ?? '',
      createdAt: createdAt is num
          ? DateTime.fromMillisecondsSinceEpoch(createdAt.toInt(), isUtc: true)
          : DateTime.now().toUtc(),
      threadRootId: json['threadRootId'] as String?,
      deliveryState: DeliveryState.fromWire(json['deliveryState'] as String?),
      attachments: [
        for (final entry in (json['attachments'] as List? ?? const [])
            .whereType<Map>())
          Attachment.fromJson(entry.cast<String, Object?>()),
      ],
    );
  }

  Future<void> dispose() async {
    await _changes.close();
  }
}
