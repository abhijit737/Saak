/// Application shell: theme, Firebase wiring and the auth gate.
///
/// Repositories are constructed once here and passed down. Constructing them
/// inside a screen would create a new Firebase listener every rebuild.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nochat_data/nochat_data.dart';

import 'constants/constants.dart';
import 'mesh/mesh_bootstrap.dart';
import 'notifications/fcm_bootstrap.dart';
import 'presence/presence_bootstrap.dart';
import 'screens/sign_in_screen.dart';
import 'screens/workspace_screen.dart';

/// Root widget after Firebase has been initialised.
class NoChatApp extends StatefulWidget {
  const NoChatApp({super.key});

  @override
  State<NoChatApp> createState() => _NoChatAppState();
}

class _NoChatAppState extends State<NoChatApp> {
  /// Shared Firebase handles. Built once so Auth, RTDB, Firestore and Functions
  /// all talk to the same app instance (and the same emulators, when attached).
  late final AppConnections _connections = AppConnections.production();

  /// Authentication. Long-lived so the Google Sign-In client is reused.
  late final AuthRepository _auth = AuthRepository(connections: _connections);

  /// Organization membership. Long-lived so the index subscription is not reset.
  late final SessionRepository _session = SessionRepository(
    connections: _connections,
  );

  /// Channels and messages. Long-lived for the same reason.
  late final ChatRepository _chat = ChatRepository(connections: _connections);

  /// Organization, invitation and Slack-import callables.
  late final FunctionsRepository _functions = FunctionsRepository(
    connections: _connections,
  );

  /// Live huddle presence for each channel.
  late final HuddleRepository _huddles = HuddleRepository(
    connections: _connections,
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.productName,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: AppConfig.seedColor),
        useMaterial3: AppConfig.useMaterial3,
      ),
      home: StreamBuilder<NoChatUser?>(
        stream: _auth.userChanges,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }

          final user = snapshot.data;
          if (user == null) {
            unawaited(_chat.stopMesh());
            return SignInScreen(auth: _auth);
          }

          return MeshBootstrap(
            chat: _chat,
            session: _session,
            user: user,
            child: PresenceBootstrap(
              chat: _chat,
              session: _session,
              user: user,
              child: FcmBootstrap(
                chat: _chat,
                userId: user.uid,
                child: WorkspaceScreen(
                  auth: _auth,
                  session: _session,
                  chat: _chat,
                  functions: _functions,
                  huddles: _huddles,
                  user: user,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
