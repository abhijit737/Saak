/// Identifier formats and the patterns that validate them.
///
/// The identifier format is a contract between four places: this package, the
/// security rules, the Cloud Functions and the importer. The rules validate ids
/// with a literal regular expression, so if any generator here produces something
/// outside that pattern the Admin SDK will write it happily (it bypasses rules)
/// and a client will then be unable to reply to it. That failure is silent and
/// awkward to trace, which is why the shape is pinned down here and covered by
/// tests on both sides.
library;

/// The alphabet and layout of nochat identifiers.
///
/// Identifiers are ULID-shaped: a 48-bit millisecond timestamp followed by 80
/// bits of randomness, encoded as 26 characters of Crockford base32. Chosen over
/// a random UUID because lexicographic order matches creation order, and
/// Realtime Database orders children by key. That single property gives correctly
/// ordered message history with no secondary index and no sort on the client, and
/// it is what lets imported Slack history interleave with messages written since.
abstract final class IdFormat {
  /// Crockford base32. No padding, case-insensitive, and it omits I, L, O and U so
  /// an identifier cannot be misread or accidentally spell a word.
  static const String alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  /// Number of leading characters encoding the timestamp.
  static const int timestampChars = 10;

  /// Number of trailing characters carrying randomness, or in an imported id, the
  /// encoded Slack timestamp.
  static const int randomChars = 16;

  /// Total identifier length.
  static const int totalChars = timestampChars + randomChars;

  /// Radix of the encoding, being the length of [alphabet].
  static const int radix = 32;

  /// The character an importer places at [timestampChars] to mark provenance.
  ///
  /// Lets a client distinguish migrated history from a message composed here
  /// without reading the record body. `S` is a member of [alphabet], so a marked
  /// id still satisfies [id].
  static const String importedMarker = 'S';
}

/// Regular expressions used for validation.
///
/// Declared as `final` rather than built at each call site. A [RegExp] compiles
/// its pattern on construction, so creating one inside a loop over a hundred
/// thousand imported messages recompiles it a hundred thousand times.
abstract final class Patterns {
  /// A valid nochat identifier.
  ///
  /// Must stay identical to the pattern in `rules/database.rules.json`. The
  /// character class is Crockford base32: digits, then A to Z with I, L, O and U
  /// removed.
  static final RegExp id = RegExp(r'^[0-9A-HJKMNP-TV-Z]{26}$');

  /// A valid emoji shortname for a reaction, as in `thumbsup`.
  ///
  /// Matches the rules check on the reaction key. Bounded so a reaction key
  /// cannot be used to store arbitrary data.
  static final RegExp emojiShortname = RegExp(r'^[a-z0-9_+-]{1,64}$');

  /// A plausible email address.
  ///
  /// Deliberately permissive. Fully validating an address by pattern is not
  /// possible, and the only real proof is a delivered verification email, so this
  /// exists to catch a typo rather than to be a gate.
  static final RegExp email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  /// A Firebase user id.
  ///
  /// User ids are concatenated into database paths, so an unvalidated one
  /// containing a slash or `..` would let a caller point a read at a node of their
  /// choosing.
  static final RegExp userId = RegExp(r'^[A-Za-z0-9_-]+$');

  /// A markdown link, as produced when importing a labelled Slack link.
  static final RegExp markdownLink = RegExp(r'\[([^\]]+)\]\((https?://[^\s)]+)\)');

  /// A bare URL in body text.
  static final RegExp bareUrl = RegExp(r'https?://[^\s<>]+');

  /// Slack's angle-bracket control sequences.
  ///
  /// Slack escapes every literal `<`, `>` and `&` a user typed, so any remaining
  /// unescaped `<...>` is a control sequence and can be matched unambiguously.
  static final RegExp slackEntity = RegExp(r'<([^<>]*)>');

  /// nochat's own mention syntax, when parsing a stored body for display.
  static final RegExp nochatEntity = RegExp(r'<([@#!])([^<>|]+)(?:\|([^<>]*))?>');

  /// Runs of whitespace, for splitting a name into initials.
  static final RegExp whitespaceRun = RegExp(r'\s+');
}

/// The prefix given to a member created to stand in for a Slack account.
///
/// A placeholder keeps authorship intact for somebody with no nochat account: a
/// departed colleague, or a bot. The id is derived from the Slack id rather than
/// generated, so re-running an import reuses the same placeholder instead of
/// creating a second one beside it.
abstract final class PlaceholderIds {
  /// Prefix marking a member imported from Slack without a matching account.
  static const String slackPrefix = 'slack_';

  /// Builds the placeholder member id for a Slack user id.
  static String forSlackUser(String slackUserId) => '$slackPrefix$slackUserId';

  /// Whether [userId] is a placeholder rather than a real account.
  ///
  /// Used to exclude placeholders from anything that assumes a real account
  /// exists, such as looking up a verified email address.
  static bool isPlaceholder(String userId) => userId.startsWith(slackPrefix);
}

/// Sigils used in nochat's message body markup.
///
/// The body is stored as text with these tokens rather than as a structured
/// document, so that a message is one string in one field. Storing a span tree
/// would multiply the per-message byte count on a datastore billed by bytes.
abstract final class BodyMarkup {
  /// Introduces a user mention: `<@userId>`.
  static const String userSigil = '@';

  /// Introduces a channel mention: `<#channelId|name>`.
  static const String channelSigil = '#';

  /// Introduces a broadcast mention: `<!channel>`.
  static const String broadcastSigil = '!';

  /// Formats a user mention for storage.
  static String userMention(String userId) => '<$userSigil$userId>';

  /// Formats a channel mention for storage, carrying a name for display.
  static String channelMention(String channelId, String name) =>
      '<$channelSigil$channelId|$name>';

  /// Formats a broadcast mention for storage.
  static String broadcastMention(String keyword) =>
      '<$broadcastSigil$keyword>';
}
