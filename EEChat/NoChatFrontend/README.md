# nochat frontend

Flutter workspace for nochat: sign-in, organizations, channels, invitations,
Slack import, a local outbox that sends when the network returns, LiveKit
huddles, and a message list that pages backwards through native and imported
Slack history.

## Layout

```
apps/nochat/                 Flutter shell
packages/nochat_core/        Domain model, authorization, Slack markup
packages/nochat_data/        Firebase repositories
```

Constants live in three places, each with a documented reason:

| Location | Holds |
| --- | --- |
| `nochat_core/lib/src/constants/` | Wire field keys, stored values, limits, id patterns |
| `nochat_data/lib/src/connections/connections.dart` | Database URLs, credential *key names*, third-party hosts, timeouts |
| `nochat_data/lib/src/constants/` | Auth provider ids, Firebase error codes, failure copy |
| `apps/nochat/lib/src/constants/` | Product name, layout numbers, UI copy |

Database connections, credentials and third-party network hosts are **only**
in `packages/nochat_data/lib/src/connections/connections.dart`. Do not add a
URL, timeout or environment-variable name anywhere else. Secret *values* are
never committed; that file holds the key names.

## Run

Firebase values are supplied at build time. They are not secrets; they identify
the project. Security is the rules and App Check.

```
flutter run -d windows --dart-define=NOCHAT_FIREBASE_API_KEY=... --dart-define=NOCHAT_FIREBASE_PROJECT_ID=... --dart-define=NOCHAT_FIREBASE_SENDER_ID=... --dart-define=NOCHAT_FIREBASE_DATABASE_URL=...
```

See `CredentialKeys` in `packages/nochat_data/lib/src/connections/connections.dart`.

## Tests

```
dart test packages/nochat_core
flutter test apps/nochat
```
"# EnterPrise_Chatting_APP_FRONTEND" 
"# EnterPrise_Chatting_APP_FRONTEND" 
