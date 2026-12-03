/// Wire format for a message relayed over LAN or Bluetooth.
///
/// The cloud never sees this envelope. Peers exchange it directly. Message ids
/// are the same ids the Realtime Database uses, so when the author later
/// uploads, everybody already holding the local copy dedupes instead of seeing
/// the text twice.
library;

import '../constants/limits.dart';
import '../constants/patterns.dart';
import '../models/message.dart';

/// Envelope field names. Kept here so LAN, BLE and tests agree.
abstract final class MeshEnvelopeFields {
  static const String version = 'v';
  static const String hops = 'h';
  static const String message = 'm';
  static const String id = 'id';
  static const String organizationId = 'o';
  static const String channelId = 'c';
  static const String authorId = 'a';
  static const String body = 'b';
  static const String createdAt = 't';
  static const String threadRootId = 'tr';
}

/// Fields on a LAN hello, which is not a message — it only publishes an HTTP port.
abstract final class MeshHelloFields {
  static const String version = MeshEnvelopeFields.version;
  static const String kind = 'k';
  static const String httpPort = 'p';
  static const String helloKind = 'hello';
}

/// Current envelope version. Older versions are refused rather than guessed.
const int meshEnvelopeVersion = 1;

/// A message plus the hop count that carried it here.
class MeshEnvelope {
  const MeshEnvelope({required this.message, required this.hops});

  final Message message;
  final int hops;

  bool get canForward => hops < MeshLimits.maxHops;

  MeshEnvelope forwarded() => MeshEnvelope(message: message, hops: hops + 1);

  Map<String, Object?> toJson() => {
    MeshEnvelopeFields.version: meshEnvelopeVersion,
    MeshEnvelopeFields.hops: hops,
    MeshEnvelopeFields.message: {
      MeshEnvelopeFields.id: message.id,
      MeshEnvelopeFields.organizationId: message.organizationId,
      MeshEnvelopeFields.channelId: message.channelId,
      MeshEnvelopeFields.authorId: message.authorId,
      MeshEnvelopeFields.body: message.body,
      MeshEnvelopeFields.createdAt: message.createdAt.millisecondsSinceEpoch,
      if (message.threadRootId != null)
        MeshEnvelopeFields.threadRootId: message.threadRootId,
    },
  };

  /// Parses a peer payload, or null if it is not a usable nochat message.
  ///
  /// Null rather than throw: a corrupt UDP datagram must not take down the
  /// listener, and a crafted packet must not become a channel message.
  static MeshEnvelope? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final map = raw.map((key, value) => MapEntry(key.toString(), value));
    if (map[MeshEnvelopeFields.version] != meshEnvelopeVersion) return null;

    final hopsRaw = map[MeshEnvelopeFields.hops];
    final hops = hopsRaw is num ? hopsRaw.toInt() : -1;
    if (hops < 0 || hops > MeshLimits.maxHops) return null;

    final inner = map[MeshEnvelopeFields.message];
    if (inner is! Map) return null;
    final record = inner.map((key, value) => MapEntry(key.toString(), value));

    final id = record[MeshEnvelopeFields.id];
    final organizationId = record[MeshEnvelopeFields.organizationId];
    final channelId = record[MeshEnvelopeFields.channelId];
    final authorId = record[MeshEnvelopeFields.authorId];
    final body = record[MeshEnvelopeFields.body];
    final createdAt = record[MeshEnvelopeFields.createdAt];

    if (id is! String || !Patterns.id.hasMatch(id)) return null;
    if (organizationId is! String || !Patterns.id.hasMatch(organizationId)) {
      return null;
    }
    if (channelId is! String || !Patterns.id.hasMatch(channelId)) return null;
    if (authorId is! String || !Patterns.userId.hasMatch(authorId)) return null;
    if (body is! String || body.isEmpty) return null;
    if (body.length > MessageLimits.maxBodyLength) return null;
    if (createdAt is! num) return null;

    final threadRootId = record[MeshEnvelopeFields.threadRootId];

    return MeshEnvelope(
      hops: hops,
      message: Message(
        id: id,
        organizationId: organizationId,
        channelId: channelId,
        authorId: authorId,
        body: body,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          createdAt.toInt(),
          isUtc: true,
        ),
        threadRootId: threadRootId is String ? threadRootId : null,
        deliveryState: DeliveryState.inFlight,
      ),
    );
  }
}
