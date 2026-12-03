/// Firebase options for the current platform.
///
/// Connection hostnames, credential key names and third-party endpoints live in
/// `package:nochat_data` → `src/connections/connections.dart`. This file only
/// exposes them to `main.dart`, so a new environment is configured in one place.
library;

import 'package:firebase_core/firebase_core.dart';
import 'package:nochat_data/nochat_data.dart';

/// Reads [DatabaseConnections] / [CredentialKeys] into [FirebaseOptions].
abstract final class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform => firebaseOptionsForCurrentPlatform();
}
