/// Starts LAN and Bluetooth transports and applies [MeshPolicy] to every packet.
///
/// A message composed on this device is broadcast on both transports. A
/// packet that arrives from a neighbour is stored locally when the signed-in
/// user belongs to that organization, and is forwarded while hops remain.
/// The cloud is never written from here: authorship stays with the original
/// device, which uploads when it next has internet.
library;

import 'dart:async';
import 'dart:collection';

import 'package:nochat_core/nochat_core.dart';

import '../outbox/outbox_store.dart';
import 'ble_transport.dart';
import 'lan_transport.dart';

/// Owns the two local transports and the seen-id window.
class MeshCoordinator {
  MeshCoordinator({
    required OutboxStore inbox,
    required Future<List<Message>> Function() messagesToReplay,
    LanMeshTransport? lan,
    BleMeshTransport? ble,
  }) : _inbox = inbox,
       _messagesToReplay = messagesToReplay,
       _lan = lan ?? LanMeshTransport(),
       _ble = ble ?? BleMeshTransport();

  final OutboxStore _inbox;
  final Future<List<Message>> Function() _messagesToReplay;
  final LanMeshTransport _lan;
  final BleMeshTransport _ble;

  final LinkedHashSet<String> _seen = LinkedHashSet<String>();

  String _userId = '';
  Set<String> _organizationIds = {};
  bool _running = false;

  /// Opens sockets and the BLE radio for [userId].
  ///
  /// Safe to call again when the set of organizations changes. Transports are
  /// restarted only on the first call; later calls just refresh membership.
  Future<void> start({
    required String userId,
    required Set<String> organizationIds,
  }) async {
    _userId = userId;
    _organizationIds = Set<String>.from(organizationIds);
    if (_running) return;
    _running = true;

    await _lan.start(
      onEnvelope: (envelope, {fromHost}) {
        unawaited(_handle(envelope));
      },
      onPeer: (host) {
        unawaited(_replayToLan(host));
      },
    );
    await _ble.start(
      onEnvelope: (envelope) {
        unawaited(_handle(envelope));
      },
      onPeer: () {
        unawaited(_replayToAll());
      },
    );
  }

  /// Updates the organizations this device will accept from neighbours.
  void updateOrganizations(Set<String> organizationIds) {
    _organizationIds = Set<String>.from(organizationIds);
  }

  /// Sends [message] to every neighbour that is listening.
  Future<void> broadcast(Message message) async {
    if (!_running) return;
    _remember(message.id);
    final envelope = MeshEnvelope(message: message, hops: 0);
    await Future.wait([
      _lan.send(envelope),
      _ble.send(envelope),
    ]);
  }

  Future<void> stop() async {
    _running = false;
    await _lan.stop();
    await _ble.stop();
    _seen.clear();
  }

  Future<void> _handle(MeshEnvelope envelope) async {
    final intake = MeshPolicy.decide(
      envelope: envelope,
      localUserId: _userId,
      organizationIds: _organizationIds,
      seenIds: _seen,
    );

    if (intake == MeshIntake.drop) return;
    _remember(envelope.message.id);
    if (intake == MeshIntake.remember) return;

    await _inbox.enqueue(
      envelope.message.copyWith(deliveryState: DeliveryState.inFlight),
    );

    if (intake != MeshIntake.keepAndForward) return;
    final next = envelope.forwarded();
    await Future.wait([
      _lan.send(next),
      _ble.send(next),
    ]);
  }

  Future<void> _replayToLan(String host) async {
    for (final envelope in await _envelopesToRelay()) {
      await _lan.sendTo(host, envelope);
    }
  }

  Future<void> _replayToAll() async {
    for (final envelope in await _envelopesToRelay()) {
      await _ble.send(envelope);
    }
  }

  /// Messages this device is carrying, including ones it only received.
  ///
  /// That is what makes B, C, D and E useful in A → B → C → D → E → F.
  /// If replay only offered this device's own outbox, E would never hand F
  /// a message that originated on A. Hop is reset to 0 so a late meeting
  /// still has a full budget to walk the rest of the chain.
  Future<List<MeshEnvelope>> _envelopesToRelay() async {
    final pending = await _messagesToReplay();
    final envelopes = <MeshEnvelope>[];
    for (final message in pending) {
      if (message.deliveryState == DeliveryState.failed) continue;
      if (!_organizationIds.contains(message.organizationId)) continue;
      envelopes.add(MeshEnvelope(message: message, hops: 0));
    }
    return envelopes;
  }

  void _remember(String messageId) {
    _seen.add(messageId);
    while (_seen.length > MeshLimits.maxSeenIds) {
      _seen.remove(_seen.first);
    }
  }
}
