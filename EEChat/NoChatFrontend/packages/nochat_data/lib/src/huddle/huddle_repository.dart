/// Live huddle presence for a channel.
///
/// Media is LiveKit. This repository only watches the Realtime Database record
/// so the channel header can show "N in huddle" and Join.
library;

import 'package:firebase_database/firebase_database.dart';
import 'package:nochat_core/nochat_core.dart';

import '../connections/connections.dart';
import '../paths.dart';

class HuddleRepository {
  HuddleRepository({
    AppConnections? connections,
    FirebaseDatabase? database,
  }) : _database = database ?? connections?.database ?? FirebaseDatabase.instance;

  final FirebaseDatabase _database;

  /// The huddle on [channelId], or null when nobody is in one.
  Stream<Huddle?> watchHuddle(String organizationId, String channelId) {
    return _database.ref(DbPaths.huddle(organizationId, channelId)).onValue.map((
      event,
    ) {
      final value = event.snapshot.value;
      if (value is! Map) return null;
      final huddle = Huddle.fromJson(
        organizationId,
        channelId,
        value.cast<String, Object?>(),
      );
      if (huddle.participantIds.isEmpty) return null;
      return huddle;
    });
  }
}
