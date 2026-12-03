/// No-op Bluetooth mesh. Used on web.
library;

import 'package:nochat_core/nochat_core.dart';

/// Accepts the same calls as the IO transport and does nothing.
class BleMeshTransport {
  Future<void> start({
    required void Function(MeshEnvelope envelope) onEnvelope,
    required void Function() onPeer,
  }) async {}

  Future<void> send(MeshEnvelope envelope) async {}

  Future<void> stop() async {}
}
