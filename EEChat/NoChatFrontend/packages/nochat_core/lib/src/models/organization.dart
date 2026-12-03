/// Tenant and membership models.
library;

import 'package:meta/meta.dart';

import '../auth/role.dart';
import '../constants/field_keys.dart';
import '../constants/wire_values.dart';
import 'json_reader.dart';

/// A tenant.
///
/// Organizations own members, channels and messages, and no path in the datastore
/// is reachable without one, which makes tenant isolation structural rather than a
/// filter somebody has to remember to apply.
@immutable
class Organization {
  /// Creates an organization.
  const Organization({
    required this.id,
    required this.name,
    required this.createdAt,
    this.plan = defaultPlan,
    this.suspended = false,
    this.recording = const RecordingSettings(),
  });

  /// The plan a newly created organization starts on.
  static const String defaultPlan = 'free';

  /// Stable identifier, in [IdFormat] shape.
  final String id;

  /// Display name shown in the organization switcher.
  final String name;

  /// When the organization was created.
  final DateTime createdAt;

  /// Billing plan identifier.
  final String plan;

  /// Whether writes are frozen.
  ///
  /// A suspended organization stays readable. A billing lapse presenting to the
  /// customer as data loss would be far worse than one that pauses sending.
  final bool suspended;

  /// Recording policy for huddles in this organization.
  final RecordingSettings recording;

  /// Reads an organization from its database record.
  factory Organization.fromJson(String id, Map<String, Object?> json) {
    final reader = JsonReader(json);
    return Organization(
      id: id,
      name: reader.stringOr(OrgFields.name, 'Untitled'),
      createdAt: reader.timestampOrEpoch(OrgFields.createdAt),
      plan: reader.stringOr(OrgFields.plan, defaultPlan),
      suspended: reader.boolOr(OrgFields.suspended, false),
      recording: RecordingSettings.fromJson(
        reader.objectOrEmpty(OrgFields.recording),
      ),
    );
  }

  /// Writes this organization to its database record.
  Map<String, Object?> toJson() => {
    OrgFields.name: name,
    OrgFields.createdAt: createdAt.millisecondsSinceEpoch,
    OrgFields.plan: plan,
    OrgFields.suspended: suspended,
    OrgFields.recording: recording.toJson(),
  };
}

/// How consent for a recording must be obtained.
///
/// A setting rather than a constant because the lawful behaviour is
/// jurisdictional: all-party consent is required across the EU, Canada, Australia
/// and several US states, while notice and disclosure is sufficient elsewhere.
enum ConsentMode {
  /// Recording cannot start until every participant affirmatively agrees, and a
  /// late joiner must agree before their audio is captured.
  allParty(ConsentModeValues.allParty),

  /// Participants are told clearly what is being recorded and why, and may leave.
  disclose(ConsentModeValues.disclose);

  /// Associates the enum value with its stored representation.
  const ConsentMode(this.wireName);

  /// The value stored in the database and compared by the security rules.
  final String wireName;

  /// Parses a stored value, defaulting to [allParty].
  ///
  /// Defaults to the strictest option so that an unrecognised or missing value
  /// fails safe. Getting this backwards would be a legal problem, not a bug.
  static ConsentMode fromWire(String? value) => ConsentMode.values.firstWhere(
    (mode) => mode.wireName == value,
    orElse: () => ConsentMode.allParty,
  );
}

/// Recording policy for one organization.
@immutable
class RecordingSettings {
  /// Creates a recording policy. The defaults are the safe ones: recording off,
  /// all-party consent, and direct messages excluded.
  const RecordingSettings({
    this.enabled = false,
    this.consentMode = ConsentMode.allParty,
    this.retentionDays = defaultRetentionDays,
    this.allowedRecorders = const {},
    this.allowDirectMessageHuddles = false,
  });

  /// Retention applied unless an admin chooses otherwise.
  static const int defaultRetentionDays = 90;

  /// Whether recording is available at all in this organization.
  final bool enabled;

  /// How consent must be obtained before a recording may start.
  final ConsentMode consentMode;

  /// How many days a recording is kept before it is deleted.
  final int retentionDays;

  /// User ids granted recording individually.
  ///
  /// Admins hold the permission by role and are not listed here. This set exists
  /// so a named producer or team lead can record without being promoted to admin,
  /// which would also hand them member removal and audit access.
  final Set<String> allowedRecorders;

  /// Whether direct-message huddles may be recorded.
  ///
  /// Off by default, keeping recording a visibly work-context feature rather than
  /// something that could capture a private one-to-one conversation.
  final bool allowDirectMessageHuddles;

  /// Reads a policy from its database record.
  factory RecordingSettings.fromJson(Map<String, Object?> json) {
    final reader = JsonReader(json);
    return RecordingSettings(
      enabled: reader.boolOr(RecordingFields.enabled, false),
      consentMode: ConsentMode.fromWire(
        reader.stringOrNull(RecordingFields.consentMode),
      ),
      retentionDays: reader.intOr(
        RecordingFields.retentionDays,
        defaultRetentionDays,
      ),
      allowedRecorders: reader.keySet(RecordingFields.allowedRecorders),
      allowDirectMessageHuddles: reader.boolOr(
        RecordingFields.allowDirectMessageHuddles,
        false,
      ),
    );
  }

  /// Writes this policy to its database record.
  Map<String, Object?> toJson() => {
    RecordingFields.enabled: enabled,
    RecordingFields.consentMode: consentMode.wireName,
    RecordingFields.retentionDays: retentionDays,
    RecordingFields.allowedRecorders: {
      for (final userId in allowedRecorders) userId: true,
    },
    RecordingFields.allowDirectMessageHuddles: allowDirectMessageHuddles,
  };
}

/// One person's membership of one organization.
///
/// Roles live in the database rather than in a Firebase custom claim, for two
/// reasons that both bite in production. Claims are capped at 1000 bytes, so a
/// user in many organizations would eventually fail to have claims set at all; and
/// claims refresh only with the ID token, so a demotion could take an hour to take
/// effect. Reading the role from the database means a demotion applies on the very
/// next request.
@immutable
class Membership {
  /// Creates a membership.
  const Membership({
    required this.userId,
    required this.organizationId,
    required this.role,
    required this.joinedAt,
    this.displayName,
    this.deactivated = false,
    this.extraPermissions = const {},
  });

  /// The member's user id.
  final String userId;

  /// The organization this membership is in.
  final String organizationId;

  /// The member's role.
  final Role role;

  /// When they joined.
  final DateTime joinedAt;

  /// Display name carried on the record.
  ///
  /// Normally null, because a real member's name comes from their account. It is
  /// populated for the placeholder members a migration creates, which is what keeps
  /// imported history from a departed colleague readable rather than showing an id.
  final String? displayName;

  /// Whether the membership has been revoked.
  ///
  /// Departure is a deactivation, not a deletion, so historical authorship
  /// survives. This is what stops a departure turning old messages into
  /// "unknown user".
  final bool deactivated;

  /// Permissions granted to this individual on top of their role.
  final Set<Permission> extraPermissions;

  /// Resolves this membership into an [Authority] for permission checks.
  ///
  /// [organizationSuspended] is passed in rather than read from here, because
  /// suspension is a property of the organization and duplicating it onto every
  /// member record would be one more thing that could fall out of step.
  Authority toAuthority({bool organizationSuspended = false}) => Authority(
    userId: userId,
    organizationId: organizationId,
    role: role,
    extraPermissions: extraPermissions,
    organizationSuspended: organizationSuspended,
  );

  /// Reads a membership from its database record.
  factory Membership.fromJson(
    String organizationId,
    String userId,
    Map<String, Object?> json,
  ) {
    final reader = JsonReader(json);
    return Membership(
      userId: userId,
      organizationId: organizationId,
      // An unrecognised stored role degrades to the least privileged one. It must
      // never degrade upward, which is why this is not a plain lookup with an
      // arbitrary fallback.
      role: Role.tryParse(reader.stringOrNull(MemberFields.role)) ?? Role.member,
      joinedAt: reader.timestampOrEpoch(MemberFields.joinedAt),
      displayName: reader.stringOrNull(MemberFields.displayName),
      deactivated: reader.boolOr(MemberFields.deactivated, false),
      extraPermissions: _readPermissions(reader),
    );
  }

  /// Writes this membership to its database record.
  ///
  /// Used by tests and by server-side code. Clients never write member records:
  /// the security rules refuse them, so role assignment cannot be forged from a
  /// device.
  Map<String, Object?> toJson() => {
    MemberFields.role: role.wireName,
    MemberFields.joinedAt: joinedAt.millisecondsSinceEpoch,
    if (displayName != null) MemberFields.displayName: displayName,
    MemberFields.deactivated: deactivated,
    if (extraPermissions.isNotEmpty)
      MemberFields.extraPermissions: {
        for (final permission in extraPermissions) permission.name: true,
      },
  };

  /// Decodes the individually granted permission set.
  ///
  /// Unknown names are dropped rather than causing a failure, so a permission
  /// removed in a later release does not make existing records unreadable.
  static Set<Permission> _readPermissions(JsonReader reader) {
    final granted = reader.keySet(MemberFields.extraPermissions);
    if (granted.isEmpty) return const {};

    final byName = {
      for (final permission in Permission.values) permission.name: permission,
    };
    return granted
        .map((name) => byName[name])
        .whereType<Permission>()
        .toSet();
  }
}
