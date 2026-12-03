/// No-op LAN mesh. Used on web, where a browser cannot bind a UDP socket.
library;

import 'package:nochat_core/nochat_core.dart';

/// Accepts the same calls as the IO transport and does nothing.
class LanMeshTransport {
  Future<void> start({
    required void Function(MeshEnvelope envelope, {String? fromHost}) onEnvelope,
    required void Function(String host) onPeer,
  }) async {}

  Future<void> send(MeshEnvelope envelope) async {}

  Future<void> sendTo(String host, MeshEnvelope envelope) async {}

  Future<void> stop() async {}
}
