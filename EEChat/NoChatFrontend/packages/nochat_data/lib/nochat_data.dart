/// Firebase-backed repositories for nochat.
///
/// The UI depends on this package and never on `firebase_*` directly, so the
/// backend can be swapped or supplemented (a LAN transport, a mesh transport)
/// without touching a widget.
library;

export 'src/auth/auth_repository.dart';
export 'src/auth/session_repository.dart';
export 'src/chat/chat_repository.dart';
export 'src/connections/connections.dart';
export 'src/constants/auth_values.dart';
export 'src/constants/callable_names.dart';
export 'src/functions/functions_repository.dart';
export 'src/huddle/huddle_repository.dart';
export 'src/mesh/mesh_coordinator.dart';
export 'src/outbox/outbox_store.dart';
export 'src/paths.dart';
