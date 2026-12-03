/// Live huddle state stored in the Realtime Database.
///
/// Media itself lives on LiveKit. This record is only who is in the huddle,
/// whether it is being recorded, and the room name a client needs before it
/// asks the server for a token.
library;

import 'package:meta/meta.dart';

import '../constants/field_keys.dart';
import 'json_reader.dart';

/// A huddle attached to one channel.
@immutable
class Huddle {
  const Huddle({
    required this.organizationId,
    required this.channelId,
    required this.roomName,
    required this.startedBy,
    required this.startedAt,
    required this.participantIds,
    this.topic,
    this.recording = false,
    this.recordingId,
    this.egressId,
  });

  final String organizationId;
  final String channelId;
  final String roomName;
  final String startedBy;
  final DateTime startedAt;
  final Set<String> participantIds;
  final String? topic;
  final bool recording;
  final String? recordingId;
  final String? egressId;

  int get participantCount => participantIds.length;

  bool contains(String userId) => participantIds.contains(userId);

  factory Huddle.fromJson(
    String organizationId,
    String channelId,
    Map<String, Object?> json,
  ) {
    final reader = JsonReader(json);
    return Huddle(
      organizationId: organizationId,
      channelId: channelId,
      roomName: reader.stringOr(HuddleFields.roomName, ''),
      startedBy: reader.stringOr(HuddleFields.startedBy, ''),
      startedAt: reader.timestampOrEpoch(HuddleFields.startedAt),
      participantIds: reader.keySet(HuddleFields.participants),
      topic: reader.stringOrNull(HuddleFields.topic),
      recording: reader.boolOr(HuddleFields.recording, false),
      recordingId: reader.stringOrNull(HuddleFields.recordingId),
      egressId: reader.stringOrNull(HuddleFields.egressId),
    );
  }
}
