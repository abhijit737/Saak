/// Size, length and time limits.
///
/// Every one of these is also enforced by the security rules or by a Cloud
/// Function, because a limit checked only on a device the user controls is not a
/// limit. They are declared here so the client can fail fast with a message that
/// names the actual rule, instead of letting the server reject the write and
/// leaving the interface to report a generic permission error.
///
/// Kept in step with `functions/src/constants/limits.ts` and with
/// `rules/database.rules.json`. Where a number appears in the rules it is written
/// as a literal, because the rules language has no way to import a constant; the
/// comment beside each value below is what ties them together.
library;

/// Limits on message content.
abstract final class MessageLimits {
  /// Longest message body, in UTF-16 code units.
  ///
  /// Matches the `newData.val().length <= 16384` check on the `b` field in the
  /// rules. Longer content belongs in an attachment, and an unbounded body is a
  /// cheap way for one member to run up an organization's bandwidth bill, since
  /// everybody watching the channel downloads it.
  static const int maxBodyLength = 16384;

  /// How far into the future a client-supplied timestamp may be, in milliseconds.
  ///
  /// Matches `newData.val() <= now + 60000` in the rules. A far-future timestamp
  /// would pin a message to the top of the channel permanently. The past is left
  /// unbounded because a message composed offline is legitimately older than the
  /// moment it is finally written.
  static const int maxClockSkewMillis = 60 * 1000;

  /// How long to keep grouping consecutive messages under one author header.
  ///
  /// Presentation only. Without grouping, a rapid back-and-forth reads as a wall
  /// of repeated names.
  static const Duration authorGroupingWindow = Duration(minutes: 5);
}

/// Limits on channels.
abstract final class ChannelLimits {
  /// Longest channel name, matching the rules check on the `n` field.
  static const int maxNameLength = 80;

  /// Shortest channel name that is meaningful.
  static const int minNameLength = 1;

  /// Longest topic line, matching the rules check on the `t` field.
  static const int maxTopicLength = 250;

  /// Longest purpose description, matching the rules check on the `pu` field.
  static const int maxPurposeLength = 250;
}

/// Limits on organizations and membership.
abstract final class OrganizationLimits {
  /// Longest organization name.
  static const int maxNameLength = 80;

  /// Shortest organization name, so a single stray character cannot become a name.
  static const int minNameLength = 2;

  /// How many organizations one account may belong to.
  ///
  /// Creating an organization is available to any signed-up user, so without a
  /// ceiling it is a free way to consume our storage and quota.
  static const int maxOrganizationsPerUser = 10;

  /// The smallest number of admins an organization may have.
  ///
  /// Enforced inside a transaction on the server. Dropping to zero would lock the
  /// customer out of their own organization and leave only us able to repair it.
  static const int minimumAdmins = 1;
}

/// Limits on attachments.
abstract final class AttachmentLimits {
  /// Largest single upload, matching the Cloud Storage rules.
  static const int maxUploadBytes = 100 * 1024 * 1024;

  /// Largest avatar image, matching the Cloud Storage rules.
  static const int maxAvatarBytes = 5 * 1024 * 1024;

  /// Longest file name, bounded by what common filesystems accept.
  static const int maxFileNameLength = 260;

  /// Longest MIME type string.
  static const int maxMimeTypeLength = 120;
}

/// Limits on authentication.
abstract final class AuthLimits {
  /// Shortest password accepted when creating an account.
  ///
  /// Firebase's own minimum is six characters, which is too short to be worth
  /// having as a policy. Length beats composition rules: a passphrase of a few
  /// ordinary words is both stronger and easier to remember than a short password
  /// with a symbol wedged into it.
  ///
  /// Enforced only at registration. Applying it at sign-in would lock out anybody
  /// whose existing password predates the rule.
  static const int minPasswordLength = 12;

  /// Number of digits in a time-based one-time code.
  static const int totpCodeLength = 6;
}

/// Limits on paging and query size.
abstract final class PagingLimits {
  /// Messages fetched per page.
  ///
  /// A migrated Slack channel routinely holds tens of thousands of messages.
  /// Subscribing to the whole node would download all of them before rendering
  /// anything, on every open, and pay for the bandwidth each time.
  static const int messagePageSize = 50;

  /// How close to the far end of the list to get before fetching the next page,
  /// in logical pixels.
  ///
  /// Loading early enough that history is usually already present by the time the
  /// viewport reaches it, rather than showing a spinner at the boundary.
  static const double loadMoreThresholdPixels = 400;
}

/// Timings for ephemeral state.
abstract final class PresenceTimings {
  /// How often a client refreshes its presence heartbeat.
  static const Duration heartbeatInterval = Duration(seconds: 45);

  /// How long a heartbeat is trusted before a sweeper treats the client as gone.
  ///
  /// Comfortably more than two intervals, so a single missed heartbeat on a poor
  /// connection does not make somebody flicker offline.
  static const Duration presenceExpiry = Duration(minutes: 2);

  /// How long a typing indicator survives without being refreshed.
  static const Duration typingExpiry = Duration(seconds: 6);
}

/// Limits for the local outbox that holds messages written while offline.
abstract final class OutboxLimits {
  /// Most pending messages kept on one device.
  ///
  /// Bounded so a device that is offline for days cannot grow an unbounded
  /// local file. Older entries stay until they send or the user deletes them.
  static const int maxPendingMessages = 500;

  /// How often to retry a flush while the device reports it is online.
  static const Duration retryInterval = Duration(seconds: 8);
}

/// Limits for a LiveKit huddle.
abstract final class HuddleLimits {
  /// Longest huddle topic, matching the server check.
  static const int maxTopicLength = 80;

  /// How long a join token stays valid, in seconds.
  ///
  /// LiveKit refreshes connected clients. This only gates the first connect.
  static const int tokenTtlSeconds = 7200;

  /// Ceiling on people in one huddle.
  static const int maxParticipants = 50;
}

/// Limits for LAN and Bluetooth mesh relay.
abstract final class MeshLimits {
  /// How many times a device may rebroadcast a message it did not author.
  ///
  /// A → B → C → D → E → F is five radio hops. A sends at hop 0; B, C, D
  /// and E each increment once; F receives hop 4 and keeps it without
  /// forwarding. Without a ceiling, one loop of devices floods the radio.
  static const int maxHops = 4;

  /// Message ids remembered so a rebroadcast is not sent twice.
  static const int maxSeenIds = 2000;

  /// UDP payload budget, leaving room for Wi-Fi headers.
  static const int maxUdpPayloadBytes = 1100;

  /// Largest envelope accepted from a peer, in bytes.
  ///
  /// Must clear [MessageLimits.maxBodyLength] plus JSON field names. A ceiling
  /// smaller than the body limit would accept a message in the composer and then
  /// silently drop it on the LAN hop.
  static const int maxEnvelopeBytes = 20000;

  /// BLE ATT write size used when the peer has not told us a larger MTU.
  static const int bleDefaultFrameBytes = 180;

  /// How many BLE peers this device will hold open at once.
  static const int maxBleConnections = 6;

  /// How often late joiners are offered the recent outbox.
  static const Duration announceInterval = Duration(seconds: 10);
}
