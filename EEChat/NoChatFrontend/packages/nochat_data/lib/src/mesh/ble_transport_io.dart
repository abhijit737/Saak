/// Bluetooth Low Energy mesh: this device is both a GATT server and a scanner.
///
/// A neighbour writes chunks to our characteristic, or we write chunks to
/// theirs. Either path reassembles the same JSON envelope the LAN uses. The
/// plugin is optional at runtime: a machine without a radio, or a user who
/// refused the permission, must still be able to send on Wi-Fi.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bluetooth_low_energy/bluetooth_low_energy.dart';
import 'package:flutter/foundation.dart';
import 'package:nochat_core/nochat_core.dart';

import '../connections/connections.dart';

/// Advertises, scans, writes and notifies mesh envelopes over BLE.
class BleMeshTransport {
  final PeripheralManager _peripheral = PeripheralManager();
  final CentralManager _central = CentralManager();

  final Map<String, MeshChunkAssembler> _assemblers = {};
  final Map<String, Peripheral> _known = {};
  final Map<String, GATTCharacteristic> _remoteCharacteristics = {};
  final Set<Central> _subscribers = {};

  final List<StreamSubscription<Object?>> _subscriptions = [];

  GATTCharacteristic? _localCharacteristic;
  void Function(MeshEnvelope envelope)? _onEnvelope;
  void Function()? _onPeer;
  bool _started = false;
  Future<void> _sendQueue = Future<void>.value();

  Future<void> start({
    required void Function(MeshEnvelope envelope) onEnvelope,
    required void Function() onPeer,
  }) async {
    await stop();
    _onEnvelope = onEnvelope;
    _onPeer = onPeer;
    _started = true;

    try {
      await _authorizeIfNeeded();
      await _startPeripheral();
      await _startCentral();
    } catch (error) {
      debugPrint('BleMeshTransport: start failed ($error)');
    }
  }

  Future<void> send(MeshEnvelope envelope) {
    if (!_started) return Future<void>.value();
    final done = Completer<void>();
    _sendQueue = _sendQueue
        .then((_) => _sendNow(envelope))
        .catchError((Object error) {
          debugPrint('BleMeshTransport: send failed ($error)');
        })
        .whenComplete(done.complete);
    return done.future;
  }

  Future<void> _sendNow(MeshEnvelope envelope) async {
    if (!_started) return;
    final bytes = _encode(envelope);
    if (bytes == null) return;
    final frames = splitMeshPayload(bytes);
    await _notifySubscribers(frames);
    await _writeKnownPeripherals(frames);
  }

  Future<void> stop() async {
    _started = false;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    try {
      await _peripheral.stopAdvertising();
    } catch (_) {}
    try {
      await _peripheral.removeAllServices();
    } catch (_) {}
    try {
      await _central.stopDiscovery();
    } catch (_) {}
    for (final peripheral in _known.values) {
      try {
        await _central.disconnect(peripheral);
      } catch (_) {}
    }
    _known.clear();
    _remoteCharacteristics.clear();
    _subscribers.clear();
    _assemblers.clear();
    _localCharacteristic = null;
    _onEnvelope = null;
    _onPeer = null;
  }

  Future<void> _authorizeIfNeeded() async {
    try {
      if (_peripheral.state == BluetoothLowEnergyState.unauthorized) {
        await _peripheral.authorize();
      }
    } catch (error) {
      debugPrint('BleMeshTransport: authorize failed ($error)');
    }
  }

  Future<void> _startPeripheral() async {
    final serviceUuid = UUID.fromString(MeshNetwork.bleServiceUuid);
    final characteristicUuid = UUID.fromString(
      MeshNetwork.bleCharacteristicUuid,
    );

    final characteristic = GATTCharacteristic.mutable(
      uuid: characteristicUuid,
      properties: [
        GATTCharacteristicProperty.read,
        GATTCharacteristicProperty.write,
        GATTCharacteristicProperty.writeWithoutResponse,
        GATTCharacteristicProperty.notify,
      ],
      permissions: [
        GATTCharacteristicPermission.read,
        GATTCharacteristicPermission.write,
      ],
      descriptors: const [],
    );
    _localCharacteristic = characteristic;

    final service = GATTService(
      uuid: serviceUuid,
      isPrimary: true,
      includedServices: const [],
      characteristics: [characteristic],
    );

    await _peripheral.removeAllServices();
    await _peripheral.addService(service);
    await _peripheral.startAdvertising(
      Advertisement(
        name: Platform.isWindows ? null : MeshNetwork.bleAdvertisementName,
        serviceUUIDs: [serviceUuid],
      ),
    );

    _subscriptions.add(
      _peripheral.characteristicWriteRequested.listen((event) async {
        try {
          await _peripheral.respondWriteRequest(event.request);
        } catch (_) {}
        _acceptFrame(
          event.central.uuid.toString(),
          event.request.value,
        );
      }),
    );

    _subscriptions.add(
      _peripheral.characteristicReadRequested.listen((event) async {
        try {
          await _peripheral.respondReadRequestWithValue(
            event.request,
            value: Uint8List(0),
          );
        } catch (_) {}
      }),
    );

    _subscriptions.add(
      _peripheral.characteristicNotifyStateChanged.listen((event) {
        if (event.state) {
          _subscribers.add(event.central);
        } else {
          _subscribers.removeWhere(
            (central) => central.uuid == event.central.uuid,
          );
        }
      }),
    );
  }

  Future<void> _startCentral() async {
    final serviceUuid = UUID.fromString(MeshNetwork.bleServiceUuid);

    _subscriptions.add(
      _central.discovered.listen((event) {
        unawaited(_onDiscovered(event.peripheral));
      }),
    );

    _subscriptions.add(
      _central.connectionStateChanged.listen((event) {
        if (event.state != ConnectionState.connected) {
          _remoteCharacteristics.remove(event.peripheral.uuid.toString());
        }
      }),
    );

    _subscriptions.add(
      _central.characteristicNotified.listen((event) {
        _acceptFrame(event.peripheral.uuid.toString(), event.value);
      }),
    );

    await _central.startDiscovery(serviceUUIDs: [serviceUuid]);
  }

  Future<void> _onDiscovered(Peripheral peripheral) async {
    final id = peripheral.uuid.toString();
    final isNew = !_known.containsKey(id);
    _known[id] = peripheral;
    if (isNew) {
      _onPeer?.call();
    }
    if (_remoteCharacteristics.containsKey(id)) return;
    if (_remoteCharacteristics.length >= MeshLimits.maxBleConnections) return;

    try {
      await _central.connect(peripheral);
      final services = await _central.discoverGATT(peripheral);
      final characteristicUuid = UUID.fromString(
        MeshNetwork.bleCharacteristicUuid,
      );
      for (final service in services) {
        for (final characteristic in service.characteristics) {
          if (characteristic.uuid != characteristicUuid) continue;
          _remoteCharacteristics[id] = characteristic;
          try {
            await _central.setCharacteristicNotifyState(
              peripheral,
              characteristic,
              state: true,
            );
          } catch (_) {}
          return;
        }
      }
    } catch (error) {
      debugPrint('BleMeshTransport: connect $id failed ($error)');
    }
  }

  Future<void> _notifySubscribers(List<Uint8List> frames) async {
    final characteristic = _localCharacteristic;
    if (characteristic == null) return;
    for (final central in _subscribers.toList(growable: false)) {
      for (final frame in frames) {
        try {
          await _peripheral.notifyCharacteristic(
            central,
            characteristic,
            value: frame,
          );
        } catch (error) {
          debugPrint('BleMeshTransport: notify failed ($error)');
        }
      }
    }
  }

  Future<void> _writeKnownPeripherals(List<Uint8List> frames) async {
    for (final entry in _known.entries) {
      final characteristic = _remoteCharacteristics[entry.key];
      if (characteristic == null) {
        unawaited(_onDiscovered(entry.value));
        continue;
      }
      for (final frame in frames) {
        try {
          await _central.writeCharacteristic(
            entry.value,
            characteristic,
            value: frame,
            type: GATTCharacteristicWriteType.withResponse,
          );
        } catch (error) {
          debugPrint('BleMeshTransport: write ${entry.key} failed ($error)');
          break;
        }
      }
    }
  }

  void _acceptFrame(String peerId, Uint8List frame) {
    final assembler = _assemblers.putIfAbsent(peerId, MeshChunkAssembler.new);
    final payload = assembler.add(frame);
    if (payload == null) return;
    if (payload.length > MeshLimits.maxEnvelopeBytes) return;
    try {
      final decoded = jsonDecode(utf8.decode(payload));
      final envelope = MeshEnvelope.tryParse(decoded);
      if (envelope != null) {
        _onEnvelope?.call(envelope);
      }
    } catch (_) {}
  }

  Uint8List? _encode(MeshEnvelope envelope) {
    final bytes = utf8.encode(jsonEncode(envelope.toJson()));
    if (bytes.length > MeshLimits.maxEnvelopeBytes) return null;
    return Uint8List.fromList(bytes);
  }
}
