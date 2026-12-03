/// Database connections, credential key names, and third-party network hosts.
///
/// This is the only file a developer should open when asking "where do we
/// connect, and what secret name do we look up?". Widgets, repositories and
/// screens do not invent a URL, a timeout or an environment-variable name.
///
/// Secrets themselves are never stored here. A committed token is a leaked
/// token. This file holds:
///
///  - public hostnames and path prefixes
///  - the *names* of environment / `--dart-define` keys
///  - HTTP timeouts and retry policy
///  - a single [AppConnections] handle that repositories share
///
/// Values arrive at runtime from `--dart-define` (client) or process env /
/// Secret Manager (server). See [CredentialKeys].
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

// ---------------------------------------------------------------------------
// Credential key *names*
// ---------------------------------------------------------------------------

/// Names of environment / `--dart-define` keys.
///
/// These are identifiers, not secrets. The values are supplied at build or
/// deploy time so one checkout can target development, staging or production
/// without editing code.
///
/// Keep the names identical to `functions/src/connections/connections.ts`
/// [CREDENTIAL_KEYS]. A mismatch means the client looks up a key the server
/// never wrote, and the failure looks like a missing project rather than a typo.
abstract final class CredentialKeys {
  /// Firebase Web / client API key. Identifies the project; not a secret.
  static const String firebaseApiKey = 'NOCHAT_FIREBASE_API_KEY';

  static const String firebaseAppIdAndroid = 'NOCHAT_FIREBASE_APP_ID_ANDROID';
  static const String firebaseAppIdIos = 'NOCHAT_FIREBASE_APP_ID_IOS';
  static const String firebaseAppIdWeb = 'NOCHAT_FIREBASE_APP_ID_WEB';
  static const String firebaseAppIdWindows = 'NOCHAT_FIREBASE_APP_ID_WINDOWS';
  static const String firebaseMessagingSenderId = 'NOCHAT_FIREBASE_SENDER_ID';
  static const String firebaseProjectId = 'NOCHAT_FIREBASE_PROJECT_ID';

  /// Realtime Database URL, including region, e.g. `https://….firebaseio.com`.
  static const String firebaseDatabaseUrl = 'NOCHAT_FIREBASE_DATABASE_URL';

  static const String firebaseStorageBucket = 'NOCHAT_FIREBASE_STORAGE_BUCKET';
  static const String firebaseAuthDomain = 'NOCHAT_FIREBASE_AUTH_DOMAIN';
  static const String iosBundleId = 'NOCHAT_IOS_BUNDLE_ID';

  /// Cloud Functions region the client must call. Must match the server [RUNTIME.region].
  static const String functionsRegion = 'NOCHAT_FUNCTIONS_REGION';

  /// Optional emulator hosts. Empty means "talk to production".
  static const String authEmulatorHost = 'NOCHAT_AUTH_EMULATOR_HOST';
  static const String databaseEmulatorHost = 'NOCHAT_DATABASE_EMULATOR_HOST';
  static const String firestoreEmulatorHost = 'NOCHAT_FIRESTORE_EMULATOR_HOST';
  static const String functionsEmulatorHost = 'NOCHAT_FUNCTIONS_EMULATOR_HOST';

  /// Google Sign-In OAuth client id, used on web and desktop.
  static const String googleClientId = 'NOCHAT_GOOGLE_CLIENT_ID';

  /// Microsoft / Entra tenant. Empty means the common endpoint (any tenant).
  static const String microsoftTenantId = 'NOCHAT_MICROSOFT_TENANT_ID';

  /// Slack user/bot token used only when fetching export attachments.
  /// Server-side. The client never holds this.
  static const String slackBotToken = 'NOCHAT_SLACK_BOT_TOKEN';

  /// Atlassian OAuth app credentials for the Jira connector. Server-side.
  static const String jiraClientId = 'NOCHAT_JIRA_CLIENT_ID';
  static const String jiraClientSecret = 'NOCHAT_JIRA_CLIENT_SECRET';

  /// LiveKit Cloud API credentials for huddle token minting. Server-side.
  static const String livekitUrl = 'NOCHAT_LIVEKIT_URL';
  static const String livekitApiKey = 'NOCHAT_LIVEKIT_API_KEY';
  static const String livekitApiSecret = 'NOCHAT_LIVEKIT_API_SECRET';

  /// Resend API key. Server-side only.
  static const String resendApiKey = 'NOCHAT_RESEND_API_KEY';

  static const String inviteFromEmail = 'NOCHAT_INVITE_FROM_EMAIL';

  static const String inviteBaseUrl = 'NOCHAT_INVITE_BASE_URL';
}

// ---------------------------------------------------------------------------
// Database and Firebase connection settings
// ---------------------------------------------------------------------------

/// How the client reaches Firebase.
///
/// Hosts that vary per environment are read from [CredentialKeys]. Hosts that
/// are the same for every project (emulator loopback, Auth provider ids) are
/// literals here so they are not rediscovered in a repository.
abstract final class DatabaseConnections {
  /// Default Cloud Functions region when [CredentialKeys.functionsRegion] is unset.
  static const String defaultFunctionsRegion = 'us-central1';

  /// Loopback used by the Firebase emulators.
  static const String emulatorLoopback = '127.0.0.1';

  /// Emulator ports. Must match `NoChatBackend/firebase.json`.
  static const int authEmulatorPort = 9099;
  static const int databaseEmulatorPort = 9000;
  static const int firestoreEmulatorPort = 8080;
  static const int functionsEmulatorPort = 5001;
  static const int storageEmulatorPort = 9199;

  /// Reads a dart-define value. Empty string means "not supplied".
  static String define(String key) => String.fromEnvironment(key);

  static String get apiKey => define(CredentialKeys.firebaseApiKey);
  static String get appIdAndroid => define(CredentialKeys.firebaseAppIdAndroid);
  static String get appIdIos => define(CredentialKeys.firebaseAppIdIos);
  static String get appIdWeb => define(CredentialKeys.firebaseAppIdWeb);
  static String get appIdWindows => define(CredentialKeys.firebaseAppIdWindows);
  static String get messagingSenderId =>
      define(CredentialKeys.firebaseMessagingSenderId);
  static String get projectId => define(CredentialKeys.firebaseProjectId);
  static String get databaseUrl => define(CredentialKeys.firebaseDatabaseUrl);
  static String get storageBucket => define(CredentialKeys.firebaseStorageBucket);
  static String get authDomain => define(CredentialKeys.firebaseAuthDomain);
  static String get iosBundleId => define(CredentialKeys.iosBundleId);

  static String get functionsRegion {
    final supplied = define(CredentialKeys.functionsRegion);
    return supplied.isEmpty ? defaultFunctionsRegion : supplied;
  }

  /// Keys that must be present before Firebase.initializeApp is called.
  static const List<String> requiredClientKeys = [
    CredentialKeys.firebaseApiKey,
    CredentialKeys.firebaseMessagingSenderId,
    CredentialKeys.firebaseProjectId,
    CredentialKeys.firebaseDatabaseUrl,
  ];
}

// ---------------------------------------------------------------------------
// Third-party network hosts
// ---------------------------------------------------------------------------

/// Public hostnames of every third-party service nochat talks to.
///
/// Kept as HTTPS origins, never as a path with a token in it. A token in a URL
/// ends up in logs and crash reports.
abstract final class ThirdPartyEndpoints {
  /// Slack Web API. Used by the importer when copying files that the export
  /// only referenced.
  static const String slackApi = 'https://slack.com/api';

  /// Slack file download host. Requests need `Authorization: Bearer`.
  static const String slackFiles = 'https://files.slack.com';

  /// Slack OAuth authorize page, if a workspace is connected live rather than
  /// via an export zip.
  static const String slackAuthorize = 'https://slack.com/oauth/v2/authorize';

  /// Atlassian account OAuth (Jira Cloud 3LO).
  static const String atlassianAuthorize = 'https://auth.atlassian.com/authorize';

  /// Atlassian token exchange.
  static const String atlassianToken = 'https://auth.atlassian.com/oauth/token';

  /// Jira Cloud REST API v3 path, appended to the customer's site URL.
  static const String jiraRestApiPath = '/rest/api/3';

  /// Jira webhook registration path.
  static const String jiraWebhookPath = '/rest/api/3/webhook';

  static const String atlassianAudience = 'api.atlassian.com';

  static const String atlassianAccessibleResources =
      'https://api.atlassian.com/oauth/token/accessible-resources';

  /// Google OpenID / Sign-In. The SDK uses this; listed so a proxy or allow-list
  /// can be reviewed in one place.
  static const String googleAccounts = 'https://accounts.google.com';

  /// Microsoft identity platform (Entra ID).
  static const String microsoftLogin = 'https://login.microsoftonline.com';

  /// Microsoft common tenant, used when [CredentialKeys.microsoftTenantId] is empty.
  static const String microsoftCommonTenant = 'common';

  /// LiveKit Cloud signalling host pattern. The concrete URL is per-project and
  /// comes from [CredentialKeys.livekitUrl].
  static const String livekitDocs = 'https://cloud.livekit.io';

  static const String resendEmails = 'https://api.resend.com/emails';
}

/// LAN and Bluetooth mesh endpoints.
///
/// These are not third-party hosts. They are the ports, paths and BLE UUIDs
/// this app uses to talk to another copy of itself on the same network or
/// radio. Changing a value here without changing every running client splits
/// the mesh in two.
abstract final class MeshNetwork {
  /// HTTP port that accepts a JSON envelope from a peer on the same LAN.
  static const int httpPort = 47821;

  /// UDP port used for broadcast hello and small envelopes.
  static const int udpPort = 47822;

  /// Path the LAN HTTP server listens on.
  static const String httpPath = '/v1/mesh';

  /// Local-network usage prompt on iOS. Shown by the system, not by us.
  static const String localNetworkUsage =
      'nochat sends messages to other nochat people on this Wi-Fi when the '
      'internet is not available.';

  /// BLE device name advertised to scanners. Short because the advertisement
  /// budget on some radios is a handful of bytes.
  static const String bleAdvertisementName = 'nochat';

  /// GATT service that carries mesh envelopes.
  static const String bleServiceUuid = '8f1a0001-4c6d-4e2a-9b3f-0a1c2d3e4f50';

  /// Writable / notifiable characteristic inside [bleServiceUuid].
  static const String bleCharacteristicUuid =
      '8f1a0002-4c6d-4e2a-9b3f-0a1c2d3e4f50';

  /// How long a discovered LAN peer is trusted without a fresh hello.
  static const Duration peerTtl = Duration(seconds: 45);
}

/// Timeouts and retry policy for outbound HTTP.
///
/// A missing timeout is an unbounded wait, and an unbounded wait on a huddle
/// token or a Slack file download holds a Function instance until the platform
/// kills it. Every client constructed for a third party must use these.
abstract final class NetworkPolicy {
  /// Default HTTP timeout for a third-party call.
  static const Duration requestTimeout = Duration(seconds: 15);

  /// Slack private-file download. Files can be large; 15s is too short.
  static const Duration slackFileTimeout = Duration(seconds: 60);

  /// Jira REST calls. Jira Cloud is usually fast; this is a ceiling, not a goal.
  static const Duration jiraTimeout = Duration(seconds: 20);

  /// LiveKit token / room API.
  static const Duration livekitTimeout = Duration(seconds: 10);

  /// How many times to retry a transient (5xx / timeout) failure.
  ///
  /// 4xx is never retried: it will fail the same way again and the customer pays
  /// for each attempt.
  static const int maxRetries = 3;

  /// Initial backoff before the first retry.
  static const Duration retryBackoff = Duration(milliseconds: 400);
}

// ---------------------------------------------------------------------------
// Shared connection handle
// ---------------------------------------------------------------------------

/// One handle to every Firebase service the client uses.
///
/// Repositories take this rather than calling `FirebaseX.instance` themselves.
/// That is what makes a test able to inject fakes, and what makes pointing the
/// app at the emulators a change in one place rather than four.
class AppConnections {
  AppConnections({
    FirebaseAuth? auth,
    FirebaseDatabase? database,
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
    FirebaseStorage? storage,
  }) : auth = auth ?? FirebaseAuth.instance,
       database = database ?? FirebaseDatabase.instance,
       firestore = firestore ?? FirebaseFirestore.instance,
       functions =
           functions ??
           FirebaseFunctions.instanceFor(region: DatabaseConnections.functionsRegion),
       storage = storage ?? FirebaseStorage.instance;

  /// Authentication.
  final FirebaseAuth auth;

  /// Realtime Database. Chat lives here.
  final FirebaseDatabase database;

  /// Firestore. Cold metadata and the membership mirror live here.
  final FirebaseFirestore firestore;

  /// Callable Cloud Functions.
  final FirebaseFunctions functions;

  /// Cloud Storage. Attachments live here.
  final FirebaseStorage storage;

  /// Production connections, using the default Firebase app.
  factory AppConnections.production() => AppConnections();

  /// Points Auth, RTDB, Firestore and Functions at the local emulators.
  ///
  /// Called once at startup when emulator host dart-defines are present.
  /// Calling it against a production app would send real credentials to
  /// loopback, so it is gated on those defines being non-empty.
  static void attachEmulatorsIfConfigured({
    FirebaseAuth? auth,
    FirebaseDatabase? database,
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  }) {
    final authHost = DatabaseConnections.define(CredentialKeys.authEmulatorHost);
    if (authHost.isNotEmpty) {
      final parsed = _parseHostPort(authHost, DatabaseConnections.authEmulatorPort);
      (auth ?? FirebaseAuth.instance).useAuthEmulator(parsed.host, parsed.port);
    }

    final databaseHost = DatabaseConnections.define(
      CredentialKeys.databaseEmulatorHost,
    );
    if (databaseHost.isNotEmpty) {
      final parsed = _parseHostPort(
        databaseHost,
        DatabaseConnections.databaseEmulatorPort,
      );
      (database ?? FirebaseDatabase.instance).useDatabaseEmulator(
        parsed.host,
        parsed.port,
      );
    }

    final firestoreHost = DatabaseConnections.define(
      CredentialKeys.firestoreEmulatorHost,
    );
    if (firestoreHost.isNotEmpty) {
      final parsed = _parseHostPort(
        firestoreHost,
        DatabaseConnections.firestoreEmulatorPort,
      );
      (firestore ?? FirebaseFirestore.instance).useFirestoreEmulator(
        parsed.host,
        parsed.port,
      );
    }

    final functionsHost = DatabaseConnections.define(
      CredentialKeys.functionsEmulatorHost,
    );
    if (functionsHost.isNotEmpty) {
      final parsed = _parseHostPort(
        functionsHost,
        DatabaseConnections.functionsEmulatorPort,
      );
      (functions ??
              FirebaseFunctions.instanceFor(
                region: DatabaseConnections.functionsRegion,
              ))
          .useFunctionsEmulator(parsed.host, parsed.port);
    }
  }

  static ({String host, int port}) _parseHostPort(String value, int fallbackPort) {
    final parts = value.split(':');
    if (parts.length == 2) {
      final port = int.tryParse(parts[1]);
      if (port != null) return (host: parts[0], port: port);
    }
    return (host: value, port: fallbackPort);
  }
}

/// Builds [FirebaseOptions] from [DatabaseConnections].
///
/// Lives next to the key names so `firebase_options.dart` does not re-list them.
FirebaseOptions firebaseOptionsForCurrentPlatform() {
  final missing = DatabaseConnections.requiredClientKeys
      .where((key) => DatabaseConnections.define(key).isEmpty)
      .toList();
  if (missing.isNotEmpty) {
    throw StateError(
      'Firebase is not configured. Pass these with --dart-define: '
      '${missing.join(', ')}. See NoChatFrontend/README.md.',
    );
  }

  if (kIsWeb) {
    return FirebaseOptions(
      apiKey: DatabaseConnections.apiKey,
      appId: DatabaseConnections.appIdWeb,
      messagingSenderId: DatabaseConnections.messagingSenderId,
      projectId: DatabaseConnections.projectId,
      databaseURL: DatabaseConnections.databaseUrl,
      storageBucket: DatabaseConnections.storageBucket,
      authDomain: DatabaseConnections.authDomain,
    );
  }

  return switch (defaultTargetPlatform) {
    TargetPlatform.android => FirebaseOptions(
      apiKey: DatabaseConnections.apiKey,
      appId: DatabaseConnections.appIdAndroid,
      messagingSenderId: DatabaseConnections.messagingSenderId,
      projectId: DatabaseConnections.projectId,
      databaseURL: DatabaseConnections.databaseUrl,
      storageBucket: DatabaseConnections.storageBucket,
    ),
    TargetPlatform.iOS => FirebaseOptions(
      apiKey: DatabaseConnections.apiKey,
      appId: DatabaseConnections.appIdIos,
      messagingSenderId: DatabaseConnections.messagingSenderId,
      projectId: DatabaseConnections.projectId,
      databaseURL: DatabaseConnections.databaseUrl,
      storageBucket: DatabaseConnections.storageBucket,
      iosBundleId: DatabaseConnections.iosBundleId,
    ),
    TargetPlatform.windows => FirebaseOptions(
      apiKey: DatabaseConnections.apiKey,
      appId: DatabaseConnections.appIdWindows,
      messagingSenderId: DatabaseConnections.messagingSenderId,
      projectId: DatabaseConnections.projectId,
      databaseURL: DatabaseConnections.databaseUrl,
      storageBucket: DatabaseConnections.storageBucket,
      authDomain: DatabaseConnections.authDomain,
    ),
    _ => throw UnsupportedError(
      'nochat has no Firebase configuration for $defaultTargetPlatform.',
    ),
  };
}
