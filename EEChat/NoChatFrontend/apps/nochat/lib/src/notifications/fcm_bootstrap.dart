/// Registers an FCM token when the platform can receive pushes.
///
/// Windows has no usable FCM client in this stack, so this widget is a no-op
/// there rather than throwing at plugin registration time.
library;

import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:nochat_data/nochat_data.dart';

bool get _fcmSupported =>
    kIsWeb ||
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

class FcmBootstrap extends StatefulWidget {
  const FcmBootstrap({
    required this.chat,
    required this.userId,
    required this.child,
    super.key,
  });

  final ChatRepository chat;
  final String userId;
  final Widget child;

  @override
  State<FcmBootstrap> createState() => _FcmBootstrapState();
}

class _FcmBootstrapState extends State<FcmBootstrap> {
  StreamSubscription<String>? _tokenRefresh;

  @override
  void initState() {
    super.initState();
    if (_fcmSupported) {
      unawaited(_register());
    }
  }

  @override
  void dispose() {
    unawaited(_tokenRefresh?.cancel());
    super.dispose();
  }

  Future<void> _register() async {
    try {
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission();
      final token = await messaging.getToken();
      if (token != null) {
        await widget.chat.registerFcmToken(userId: widget.userId, token: token);
      }
      _tokenRefresh = messaging.onTokenRefresh.listen((next) {
        unawaited(
          widget.chat.registerFcmToken(userId: widget.userId, token: next),
        );
      });
    } catch (_) {
      // Permission denied or Play services missing. Chat still works.
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
