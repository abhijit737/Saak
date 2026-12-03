/// Keeps this device's presence heartbeat alive while signed in.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nochat_core/nochat_core.dart';
import 'package:nochat_data/nochat_data.dart';

class PresenceBootstrap extends StatefulWidget {
  const PresenceBootstrap({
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
  State<PresenceBootstrap> createState() => _PresenceBootstrapState();
}

class _PresenceBootstrapState extends State<PresenceBootstrap> {
  StreamSubscription<List<OrganizationSession>>? _subscription;
  Timer? _heartbeat;
  List<String> _organizationIds = const [];

  @override
  void initState() {
    super.initState();
    _subscription = widget.session.watchOrganizations(widget.user.uid).listen((
      sessions,
    ) {
      _organizationIds = [for (final session in sessions) session.id];
      unawaited(_beat());
    });
    _heartbeat = Timer.periodic(PresenceTimings.heartbeatInterval, (_) {
      unawaited(_beat());
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _heartbeat?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;

  Future<void> _beat() async {
    for (final organizationId in _organizationIds) {
      try {
        await widget.chat.setPresence(
          organizationId: organizationId,
          userId: widget.user.uid,
        );
      } catch (_) {}
    }
  }
}
