/// The string values that travel over the wire and sit in the database.
///
/// Enums in this codebase carry a `wireName` rather than relying on [Enum.name]
/// or [Enum.index]. Persisting either would mean that renaming a Dart constant,
/// or reordering an enum, silently repointed every stored value: a `Role.admin`
/// written today would read back as something else after an innocuous
/// refactoring. Declaring the wire values here separates "what we call it in code"
/// from "what is stored", so the first can change freely and the second cannot
/// change by accident.
///
/// The security rules compare against these literals directly, and so does
/// `functions/src/constants/wire-values.ts`. All three are the same contract.
library;

/// Wire values for [Role].
abstract final class RoleValues {
  /// nochat's own staff. Cross-tenant, and limited to platform metadata.
  static const String superadmin = 'superadmin';

  /// Organization administrator.
  static const String admin = 'admin';

  /// Ordinary organization member.
  static const String member = 'member';
}

/// Wire values for [ChannelKind].
abstract final class ChannelKindValues {
  /// Readable by every member of the organization.
  static const String public = 'public';

  /// Readable only by an explicit member list.
  static const String private = 'private';

  /// One-to-one conversation.
  static const String direct = 'dm';

  /// Group conversation between named people, with no channel name.
  static const String groupDirect = 'mpdm';
}

/// Wire values for [ConsentMode].
abstract final class ConsentModeValues {
  /// Recording cannot start until every participant agrees.
  ///
  /// Required across the EU, Canada, Australia and several US states. It is the
  /// default because the wrong default here is a legal problem rather than an
  /// inconvenience.
  static const String allParty = 'all_party';

  /// Participants are clearly told what is being recorded and may leave.
  static const String disclose = 'disclose';
}

/// Wire values for [DeliveryState].
///
/// Local bookkeeping only. Delivery state is never written to the shared
/// datastore, where one device's view of "sent" would be meaningless to another.
abstract final class DeliveryStateValues {
  /// Written locally and rendered optimistically, not yet handed to a transport.
  static const String pending = 'pending';

  /// Accepted by some transport but not yet durable in the cloud.
  static const String inFlight = 'in_flight';

  /// Durable in the cloud.
  static const String sent = 'sent';

  /// Permanently rejected, so the interface must surface it.
  static const String failed = 'failed';
}

/// Wire values for [PresenceFields.state].
abstract final class PresenceStateValues {
  /// Connected and interacting.
  static const String active = 'active';

  /// Connected but idle.
  static const String away = 'away';

  /// Deliberately suppressing notifications.
  static const String doNotDisturb = 'dnd';
}

/// Wire values for [ImportFields.status].
abstract final class ImportStatusValues {
  /// Reference files have been read and a plan produced; nothing written yet.
  static const String preflight = 'preflight';

  /// Messages are being written.
  static const String running = 'running';

  /// Finished successfully.
  static const String completed = 'completed';

  /// Stopped on an error. The job is safe to re-run, because message ids are
  /// derived from Slack timestamps and a re-run overwrites rather than duplicates.
  static const String failed = 'failed';
}

/// Provenance values for [MessageFields.importedFrom].
abstract final class ImportSourceValues {
  /// Migrated from a Slack workspace export.
  static const String slack = 'slack';
}

/// Slack `subtype` values that are generated events rather than typed messages.
///
/// Importing them verbatim as ordinary messages fills a migrated channel with
/// join noise. They are stored with [MessageFields.systemEvent] so the client
/// can render them quietly.
abstract final class SlackSystemSubtypes {
  static const String channelJoin = 'channel_join';
  static const String channelLeave = 'channel_leave';
  static const String channelTopic = 'channel_topic';
  static const String channelPurpose = 'channel_purpose';
  static const String channelName = 'channel_name';
  static const String channelArchive = 'channel_archive';
  static const String channelUnarchive = 'channel_unarchive';
  static const String groupJoin = 'group_join';
  static const String groupLeave = 'group_leave';
  static const String groupTopic = 'group_topic';
  static const String groupPurpose = 'group_purpose';
  static const String groupName = 'group_name';
  static const String groupArchive = 'group_archive';
  static const String groupUnarchive = 'group_unarchive';
  static const String pinnedItem = 'pinned_item';
  static const String unpinnedItem = 'unpinned_item';
}

/// Broadcast keywords recognised in a message body, as in `<!channel>`.
abstract final class BroadcastKeywords {
  /// Everybody currently active in the channel.
  static const String here = 'here';

  /// Every member of the channel.
  static const String channel = 'channel';

  /// Every member of the organization.
  static const String everyone = 'everyone';

  /// The complete set, for validating a parsed keyword.
  static const Set<String> all = {here, channel, everyone};
}
