/// Same-Wi-Fi transport: UDP broadcast plus an HTTP unicast fallback.
///
/// A phone on the office LAN with no internet is still on that LAN. UDP
/// delivers a short message to every listener without discovering anyone
/// first. HTTP is used when the envelope is larger than one datagram, and
/// when a late joiner publishes a hello so we can offer them our outbox.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nochat_core/nochat_core.dart';

import '../connections/connections.dart';

/// Listens and sends on the local IPv4 network.
class LanMeshTransport {
  HttpServer? _http;
  RawDatagramSocket? _udp;
  Timer? _helloTimer;
  void Function(MeshEnvelope envelope, {String? fromHost})? _onEnvelope;
  void Function(String host)? _onPeer;
  final Map<String, DateTime> _peers = {};
  final Set<String> _localAddresses = {};

  Future<void> start({
    required void Function(MeshEnvelope envelope, {String? fromHost}) onEnvelope,
    required void Function(String host) onPeer,
  }) async {
    await stop();
    _onEnvelope = onEnvelope;
    _onPeer = onPeer;
    await _refreshLocalAddresses();

    try {
      _http = await HttpServer.bind(
        InternetAddress.anyIPv4,
        MeshNetwork.httpPort,
        shared: true,
      );
      _http!.listen(_handleHttp);
    } on SocketException catch (error) {
      debugPrint('LanMeshTransport: HTTP bind failed ($error)');
    }

    try {
      _udp = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        MeshNetwork.udpPort,
      );
      _udp!
        ..broadcastEnabled = true
        ..listen(_handleUdp);
    } on SocketException catch (error) {
      debugPrint('LanMeshTransport: UDP bind failed ($error)');
    }

    await _sendHello();
    _helloTimer = Timer.periodic(MeshLimits.announceInterval, (_) {
      unawaited(_sendHello());
    });
  }

  Future<void> send(MeshEnvelope envelope) async {
    _prunePeers();
    final bytes = _encode(envelope.toJson());
    if (bytes == null) return;

    if (bytes.length <= MeshLimits.maxUdpPayloadBytes) {
      _broadcastUdp(bytes);
    }

    final hosts = _peers.keys.toList(growable: false);
    for (final host in hosts) {
      await sendTo(host, envelope);
    }
  }

  Future<void> sendTo(String host, MeshEnvelope envelope) async {
    final bytes = _encode(envelope.toJson());
    if (bytes == null) return;
    final client = HttpClient()
      ..connectionTimeout = NetworkPolicy.requestTimeout;
    try {
      final uri = Uri(
        scheme: 'http',
        host: host,
        port: MeshNetwork.httpPort,
        path: MeshNetwork.httpPath,
      );
      final request = await client
          .postUrl(uri)
          .timeout(NetworkPolicy.requestTimeout);
      request.headers.contentType = ContentType.json;
      request.add(bytes);
      final response = await request.close().timeout(NetworkPolicy.requestTimeout);
      await response.drain<void>();
    } catch (error) {
      debugPrint('LanMeshTransport: POST $host failed ($error)');
    } finally {
      client.close(force: true);
    }
  }

  Future<void> stop() async {
    _helloTimer?.cancel();
    _helloTimer = null;
    _udp?.close();
    _udp = null;
    await _http?.close(force: true);
    _http = null;
    _peers.clear();
    _localAddresses.clear();
    _onEnvelope = null;
    _onPeer = null;
  }

  Future<void> _refreshLocalAddresses() async {
    _localAddresses
      ..clear()
      ..add(InternetAddress.loopbackIPv4.address);
    try {
      for (final interface in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      )) {
        for (final address in interface.addresses) {
          _localAddresses.add(address.address);
        }
      }
    } catch (error) {
      debugPrint('LanMeshTransport: listing interfaces failed ($error)');
    }
  }

  Future<void> _handleHttp(HttpRequest request) async {
    try {
      if (request.method != 'POST' || request.uri.path != MeshNetwork.httpPath) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }

      final length = request.contentLength;
      if (length > MeshLimits.maxEnvelopeBytes) {
        request.response.statusCode = HttpStatus.requestEntityTooLarge;
        await request.response.close();
        return;
      }

      final raw = await utf8.decoder.bind(request).join();
      if (raw.length > MeshLimits.maxEnvelopeBytes) {
        request.response.statusCode = HttpStatus.requestEntityTooLarge;
        await request.response.close();
        return;
      }

      _acceptJson(raw, fromHost: request.connectionInfo?.remoteAddress.address);
      request.response.statusCode = HttpStatus.noContent;
      await request.response.close();
    } catch (error) {
      debugPrint('LanMeshTransport: HTTP request failed ($error)');
      try {
        request.response.statusCode = HttpStatus.badRequest;
        await request.response.close();
      } catch (_) {}
    }
  }

  void _handleUdp(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final datagram = _udp?.receive();
    if (datagram == null) return;
    if (datagram.data.length > MeshLimits.maxEnvelopeBytes) return;
    try {
      final raw = utf8.decode(datagram.data);
      _acceptJson(raw, fromHost: datagram.address.address);
    } catch (_) {}
  }

  void _acceptJson(String raw, {String? fromHost}) {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    final map = decoded.map((key, value) => MapEntry(key.toString(), value));

    if (map[MeshHelloFields.kind] == MeshHelloFields.helloKind) {
      if (fromHost == null ||
          fromHost.isEmpty ||
          _localAddresses.contains(fromHost)) {
        return;
      }
      _rememberPeer(fromHost);
      return;
    }

    final envelope = MeshEnvelope.tryParse(map);
    if (envelope == null) return;
    _onEnvelope?.call(envelope, fromHost: fromHost);
  }

  void _rememberPeer(String host) {
    final isNew = !_peers.containsKey(host);
    _peers[host] = DateTime.now();
    if (isNew) {
      _onPeer?.call(host);
    }
  }

  void _prunePeers() {
    final cutoff = DateTime.now().subtract(MeshNetwork.peerTtl);
    _peers.removeWhere((_, seenAt) => seenAt.isBefore(cutoff));
  }

  Future<void> _sendHello() async {
    final payload = _encode({
      MeshHelloFields.version: meshEnvelopeVersion,
      MeshHelloFields.kind: MeshHelloFields.helloKind,
      MeshHelloFields.httpPort: MeshNetwork.httpPort,
    });
    if (payload != null) {
      _broadcastUdp(payload);
    }
  }

  void _broadcastUdp(Uint8List bytes) {
    final socket = _udp;
    if (socket == null) return;
    try {
      socket.send(
        bytes,
        InternetAddress('255.255.255.255'),
        MeshNetwork.udpPort,
      );
    } catch (error) {
      debugPrint('LanMeshTransport: UDP send failed ($error)');
    }
  }

  Uint8List? _encode(Map<String, Object?> json) {
    final bytes = utf8.encode(jsonEncode(json));
    if (bytes.length > MeshLimits.maxEnvelopeBytes) return null;
    return Uint8List.fromList(bytes);
  }
}
