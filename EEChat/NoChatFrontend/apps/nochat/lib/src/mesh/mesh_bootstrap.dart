/// Starts LAN and Bluetooth mesh once a signed-in user has organizations.
///
/// Permissions are asked here rather than inside the data layer so a refused
/// radio still leaves Wi-Fi working, and so the system dialog is tied to a
/// visible screen rather than a repository constructor.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:nochat_data/nochat_data.dart';
import 'package:permission_handler/permission_handler.dart';

/// Watches membership and keeps [ChatRepository.startMesh] in step.
class MeshBootstrap extends StatefulWidget {
  const MeshBootstrap({
    required this.chat,
    required this.session,
    required this.user,
    required this.child,
    super.key,
  });

  final ChatRepository chat;
  final SessionRepository session;
  final NoChatUser user;
  final Widget child;

  @override
  State<MeshBootstrap> createState() => _MeshBootstrapState();
}

class _MeshBootstrapState extends State<MeshBootstrap> {
  StreamSubscription<List<OrganizationSession>>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = widget.session.watchOrganizations(widget.user.uid).listen((
      sessions,
    ) {
      unawaited(_start(sessions));
    });
  }

  @override
  void didUpdateWidget(MeshBootstrap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.uid != widget.user.uid) {
      unawaited(oldWidget.chat.stopMesh());
      _subscription?.cancel();
      _subscription = widget.session.watchOrganizations(widget.user.uid).listen((
        sessions,
      ) {
        unawaited(_start(sessions));
      });
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    unawaited(widget.chat.stopMesh());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;

  Future<void> _start(List<OrganizationSession> sessions) async {
    await _requestRadioPermissions();
    await widget.chat.startMesh(
      userId: widget.user.uid,
      organizationIds: {for (final session in sessions) session.id},
    );
  }

  Future<void> _requestRadioPermissions() async {
    if (kIsWeb) return;
    try {
      await [
        Permission.bluetooth,
        Permission.bluetoothScan,
        Permission.bluetoothAdvertise,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
        Permission.nearbyWifiDevices,
      ].request();
    } catch (error) {
      debugPrint('MeshBootstrap: permission request failed ($error)');
    }
  }
}
