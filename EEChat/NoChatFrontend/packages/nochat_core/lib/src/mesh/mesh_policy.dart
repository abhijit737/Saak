/// Who may keep or forward a mesh envelope on this device.
///
/// The radio will deliver packets that are not ours. A device must not show a
/// message from an organization it does not belong to, and it must not
/// rebroadcast forever. Those two decisions live here so LAN and BLE cannot
/// drift apart, and so they can be tested without a radio.
library;

import '../constants/limits.dart';
import 'mesh_envelope.dart';

/// What to do with a parsed envelope.
enum MeshIntake {
  /// Ignore it. Do not store and do not remember the id.
  drop,

  /// Remember the id so an echo is not processed again, but do not store.
  ///
  /// Used for a packet we authored. It is already in the local outbox.
  remember,

  /// Show it locally. Do not send it on; the hop budget is spent.
  keep,

  /// Show it locally and send it to neighbours that have not seen it.
  keepAndForward,
}

/// Decides [MeshIntake] for one envelope on one device.
abstract final class MeshPolicy {
  /// Applies membership, authorship and hop rules.
  ///
  /// [seenIds] is the set of message ids this device has already handled.
  /// [organizationIds] is the set of organizations the signed-in user belongs
  /// to. An id that is not in that set is refused even if it is well formed:
  /// a stranger on the same Wi-Fi must not be able to inject a channel the
  /// user cannot already read.
  static MeshIntake decide({
    required MeshEnvelope envelope,
    required String localUserId,
    required Set<String> organizationIds,
    required Set<String> seenIds,
  }) {
    if (envelope.hops < 0 || envelope.hops > MeshLimits.maxHops) {
      return MeshIntake.drop;
    }
    if (!organizationIds.contains(envelope.message.organizationId)) {
      return MeshIntake.drop;
    }
    if (seenIds.contains(envelope.message.id)) {
      return MeshIntake.drop;
    }
    if (envelope.message.authorId == localUserId) {
      return MeshIntake.remember;
    }
    return envelope.canForward ? MeshIntake.keepAndForward : MeshIntake.keep;
  }
}
