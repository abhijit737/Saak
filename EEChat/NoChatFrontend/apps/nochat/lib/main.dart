/// Entry point.
///
/// Firebase is initialised before [runApp] because every repository assumes it
/// already exists. Initialising inside a widget would race the first listen.
library;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:nochat_data/nochat_data.dart';

import 'firebase_options.dart';
import 'src/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // Emulator hosts are read from CredentialKeys in connections.dart. Empty
  // values mean production; non-empty values point every Firebase service at
  // loopback so local development cannot accidentally write to a live project.
  AppConnections.attachEmulatorsIfConfigured();
  runApp(const NoChatApp());
}
