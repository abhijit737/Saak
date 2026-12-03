/// Every Realtime Database path the client touches, in one place.
///
/// The security rules are written against these exact paths, and a typo in a
/// path does not fail loudly: it reads an empty node, which looks like "no data"
/// rather than like a bug. Centralising them means the rules and the client
/// cannot drift apart silently.
library;

import 'package:nochat_core/nochat_core.dart';

/// Path segments that appear in more than one builder.
///
/// Declared separately from the builders so a rename of `orgs` is one edit, not
/// twelve string literals that have to stay in step with the rules.
abstract final class DbSegments {
  /// Tenant root. Every conversation path starts here.
  static const String organizations = 'orgs';

  /// Index of organizations a user belongs to.
  static const String userOrgs = 'userOrgs';

  static const String meta = 'meta';
  static const String members = 'members';
  static const String channels = 'channels';
  static const String messages = 'messages';
  static const String reads = 'reads';
  static const String presence = 'presence';
  static const String typing = 'typing';
  static const String imports = 'imports';
  static const String huddles = 'huddles';
  static const String users = 'users';
  static const String fcmTokens = 'fcmTokens';
}

/// Builders for the nodes the client reads and writes.
abstract final class DbPaths {
  /// Index of the organizations a user belongs to. The client reads this first,
  /// rather than scanning /orgs, which it has no permission to do.
  static String userOrgs(String userId) => '${DbSegments.userOrgs}/$userId';

  static String orgMeta(String organizationId) =>
      '${DbSegments.organizations}/$organizationId/${DbSegments.meta}';

  static String members(String organizationId) =>
      '${DbSegments.organizations}/$organizationId/${DbSegments.members}';

  static String member(String organizationId, String userId) =>
      '${members(organizationId)}/$userId';

  static String channels(String organizationId) =>
      '${DbSegments.organizations}/$organizationId/${DbSegments.channels}';

  static String channel(String organizationId, String channelId) =>
      '${channels(organizationId)}/$channelId';

  static String messages(String organizationId, String channelId) =>
      '${DbSegments.organizations}/$organizationId/${DbSegments.messages}/$channelId';

  static String message(
    String organizationId,
    String channelId,
    String messageId,
  ) => '${messages(organizationId, channelId)}/$messageId';

  static String reaction(
    String organizationId,
    String channelId,
    String messageId,
    String emoji,
    String userId,
  ) =>
      '${message(organizationId, channelId, messageId)}/${MessageFields.reactions}/$emoji/$userId';

  static String readCursors(String organizationId, String userId) =>
      '${DbSegments.organizations}/$organizationId/${DbSegments.reads}/$userId';

  static String readCursor(
    String organizationId,
    String userId,
    String channelId,
  ) => '${readCursors(organizationId, userId)}/$channelId';

  static String presence(String organizationId, String userId) =>
      '${DbSegments.organizations}/$organizationId/${DbSegments.presence}/$userId';

  static String typing(
    String organizationId,
    String channelId,
    String userId,
  ) =>
      '${DbSegments.organizations}/$organizationId/${DbSegments.typing}/$channelId/$userId';

  static String imports(String organizationId) =>
      '${DbSegments.organizations}/$organizationId/${DbSegments.imports}';

  static String huddles(String organizationId) =>
      '${DbSegments.organizations}/$organizationId/${DbSegments.huddles}';

  static String huddle(String organizationId, String channelId) =>
      '${huddles(organizationId)}/$channelId';

  static String fcmTokens(String userId) =>
      '${DbSegments.users}/$userId/${DbSegments.fcmTokens}';

  static String fcmToken(String userId, String tokenId) =>
      '${fcmTokens(userId)}/$tokenId';
}

/// Cloud Storage object path builders the client uses when naming an upload.
///
/// Must stay identical to `functions/src/constants/paths.ts` `StoragePaths`.
/// The importer refuses a prefix outside the organization's own area, so a
/// typo here is a failed import rather than a compile error.
abstract final class StoragePaths {
  /// Tenant root. Every object path starts here.
  static const String organizations = 'orgs';

  /// Folder under the tenant root that holds unpacked Slack exports.
  static const String slackImport = 'slack-import';

  /// Default folder name for one unpacked export.
  static const String defaultSlackExportFolder = 'export';

  /// Root of an unpacked Slack export awaiting import, with trailing slash.
  static String slackImportRoot(String organizationId) =>
      '$organizations/$organizationId/$slackImport/';

  /// Default archive prefix the importer and the UI agree on. No trailing slash.
  static String slackImportArchive(String organizationId) =>
      '$organizations/$organizationId/$slackImport/$defaultSlackExportFolder';

  /// Channel uploads folder, matching the Storage rules path.
  static const String uploads = 'uploads';

  /// Object path for one uploaded file.
  static String upload(
    String organizationId,
    String channelId,
    String fileName,
  ) => '$organizations/$organizationId/$uploads/$channelId/$fileName';
}
