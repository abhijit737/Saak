/// Domain model, authorization and message-format rules for nochat.
///
/// Deliberately free of Flutter and of any I/O, so every rule in here is testable
/// on a build machine with no device, emulator or network. The layering is:
///
///  - `constants` — the wire format: field keys, stored values, limits, patterns.
///    Nothing here depends on anything else.
///  - `models` — plain data with serialisation, depending only on constants.
///  - `auth` — roles, permissions and the authorization decisions over models.
///  - `slack` — translation of a foreign format into ours.
///
/// Dependencies run one way down that list. A model never asks about permissions
/// and a constant never knows what reads it.
library;

export 'src/auth/authorization.dart';
export 'src/auth/role.dart';
export 'src/constants/field_keys.dart';
export 'src/constants/limits.dart';
export 'src/constants/patterns.dart';
export 'src/constants/wire_values.dart';
export 'src/mesh/mesh_chunk.dart';
export 'src/mesh/mesh_envelope.dart';
export 'src/mesh/mesh_policy.dart';
export 'src/models/channel.dart';
export 'src/models/huddle.dart';
export 'src/models/ids.dart';
export 'src/models/json_reader.dart';
export 'src/models/message.dart';
export 'src/models/organization.dart';
export 'src/slack/slack_export.dart';
export 'src/slack/slack_mrkdwn.dart';
