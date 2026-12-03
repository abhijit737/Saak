/**
 * Every database path and Firestore collection name the backend touches.
 *
 * Paths are built by string concatenation, so an unvalidated segment is a path
 * traversal waiting to happen: an organization id containing `/` or `..` would let
 * a caller point a read at a node of their choosing. Every builder here therefore
 * takes already-validated identifiers, and the validators live beside them in
 * `authz/authority.ts`.
 *
 * The security rules are written against these exact paths. A typo in a path does
 * not fail loudly; it reads an empty node, which looks like absent data rather than
 * a bug. Centralising them keeps the rules and the code from drifting apart.
 */

/** Realtime Database path builders. */
export const DbPaths = {
  /**
   * Index of the organizations a user belongs to.
   *
   * Exists so a client never scans `/orgs`, which it has no permission to do.
   * Maintained by Functions on join and removal, so it cannot be used to fabricate
   * a membership.
   */
  userOrgs: (userId: string): string => `userOrgs/${userId}`,

  /** One entry in a user's organization index. */
  userOrgEntry: (userId: string, organizationId: string): string =>
    `userOrgs/${userId}/${organizationId}`,

  /** Organization metadata. */
  orgMeta: (organizationId: string): string => `orgs/${organizationId}/meta`,

  /** The suspension flag, read by the rules on every write. */
  orgSuspended: (organizationId: string): string =>
    `orgs/${organizationId}/meta/s`,

  /** Recording policy. */
  orgRecordingPolicy: (organizationId: string): string =>
    `orgs/${organizationId}/meta/rec`,

  /** All member records for an organization. */
  members: (organizationId: string): string => `orgs/${organizationId}/members`,

  /** One member record. */
  member: (organizationId: string, userId: string): string =>
    `orgs/${organizationId}/members/${userId}`,

  /** A single individually granted permission on a member record. */
  memberPermission: (
    organizationId: string,
    userId: string,
    permission: string,
  ): string => `orgs/${organizationId}/members/${userId}/xp/${permission}`,

  /** All channels in an organization. */
  channels: (organizationId: string): string =>
    `orgs/${organizationId}/channels`,

  /** One channel record. */
  channel: (organizationId: string, channelId: string): string =>
    `orgs/${organizationId}/channels/${channelId}`,

  /** All messages in a channel. */
  messages: (organizationId: string, channelId: string): string =>
    `orgs/${organizationId}/messages/${channelId}`,

  /** One message record. */
  message: (
    organizationId: string,
    channelId: string,
    messageId: string,
  ): string => `orgs/${organizationId}/messages/${channelId}/${messageId}`,

  /** The audit log for an organization. */
  audit: (organizationId: string): string => `orgs/${organizationId}/audit`,

  /** All import job records for an organization. */
  imports: (organizationId: string): string => `orgs/${organizationId}/imports`,

  /** One import job record. */
  importJob: (organizationId: string, importId: string): string =>
    `orgs/${organizationId}/imports/${importId}`,

  /** Presence entries, swept for staleness by a scheduled job. */
  presence: (organizationId: string): string =>
    `orgs/${organizationId}/presence`,

  /** Live huddle records, one per channel. */
  huddles: (organizationId: string): string =>
    `orgs/${organizationId}/huddles`,

  /** The huddle attached to one channel. */
  huddle: (organizationId: string, channelId: string): string =>
    `orgs/${organizationId}/huddles/${channelId}`,

  /** One participant in a huddle. */
  huddleParticipant: (
    organizationId: string,
    channelId: string,
    userId: string,
  ): string =>
    `orgs/${organizationId}/huddles/${channelId}/p/${userId}`,

  /** One recording session. */
  recording: (organizationId: string, recordingId: string): string =>
    `orgs/${organizationId}/recordings/${recordingId}`,

  /** The platform staff view of one organization. Metadata only, never content. */
  platformOrg: (organizationId: string): string =>
    `platform/orgs/${organizationId}`,

  /** Tenant root. The sweeper walks this to find organizations. */
  organizations: 'orgs',

  /** Device push tokens for one account. */
  fcmTokens: (userId: string): string => `users/${userId}/fcmTokens`,

  /** One registered device token. */
  fcmToken: (userId: string, tokenId: string): string =>
    `users/${userId}/fcmTokens/${tokenId}`,
} as const;

/**
 * Firestore collection and document names.
 *
 * Firestore holds only cold, query-shaped data. Chat lives in the Realtime
 * Database, whose billing model and persistent connections suit high-frequency
 * fan-out far better.
 */
export const FirestorePaths = {
  /** Top-level organizations collection. */
  organizations: 'orgs',

  /**
   * Membership mirror.
   *
   * Exists because Cloud Storage rules can read Firestore but not the Realtime
   * Database, and attachment access has to be gated on membership. The RTDB copy
   * stays authoritative; this one is read only by rules.
   */
  members: 'members',

  /** Pending invitations. Only a hash of each token is stored. */
  invites: 'invites',

  /** Import job records, kept for the audit trail after RTDB progress is cleaned. */
  imports: 'imports',

  /**
   * Installed third-party integrations.
   *
   * Tokens are never stored here: they live in Secret Manager, referenced by name,
   * so a rules mistake leaks a label rather than the ability to act on a
   * customer's Jira instance.
   */
  integrations: 'integrations',

  /** Platform billing and usage metadata, readable by nochat staff only. */
  platform: 'platform',

  /** Indexed message bodies for workspace search. Functions only. */
  searchMessages: 'searchMessages',

  /** OAuth refresh tokens. Functions only; never client-readable. */
  integrationSecrets: 'integrationSecrets',

  /** Short-lived OAuth `state` values. Functions only. */
  oauthStates: 'oauthStates',
} as const;

/**
 * Cloud Storage object path builders.
 *
 * Every object is namespaced by organization, so tenant isolation is a property of
 * the path rather than of a filter somebody has to remember to apply.
 */
export const StoragePaths = {
  /** Prefix for everything belonging to one organization. */
  orgRoot: (organizationId: string): string => `orgs/${organizationId}/`,

  /** Attachments uploaded from the app. */
  upload: (organizationId: string, channelId: string, fileName: string): string =>
    `orgs/${organizationId}/uploads/${channelId}/${fileName}`,

  /**
   * Default folder name under {@link StoragePaths.slackImportRoot} for an
   * unpacked export. The UI pre-fills this so an admin does not have to invent
   * a path that then fails the prefix check.
   */
  defaultSlackExportFolder: 'export',

  /** Root of an unpacked Slack export awaiting import. */
  slackImportRoot: (organizationId: string): string =>
    `orgs/${organizationId}/slack-import/`,

  /** Default archive prefix the importer and the UI agree on. */
  slackImportArchive: (organizationId: string): string =>
    `orgs/${organizationId}/slack-import/export`,

  /** A file copied out of Slack during a migration. */
  slackImportFile: (
    organizationId: string,
    importId: string,
    fileId: string,
    fileName: string,
  ): string =>
    `orgs/${organizationId}/slack-import/${importId}/files/${fileId}/${fileName}`,

  /**
   * Huddle recordings.
   *
   * No client may read these directly. Playback goes through a Function that
   * verifies participation and consent, then returns a short-lived signed URL, so
   * that access to the most sensitive object we hold leaves an audit trail.
   */
  recording: (organizationId: string, recordingId: string): string =>
    `orgs/${organizationId}/recordings/${recordingId}`,
} as const;

/** File names found at the root of a Slack workspace export. */
export const SlackExportFiles = {
  /** Workspace roster. Always present. */
  users: 'users.json',
  /** Public channels. Always present. */
  channels: 'channels.json',
  /** Private channels. Requires Business+ with an approved application. */
  privateChannels: 'groups.json',
  /** One-to-one conversations. Effectively requires Enterprise Grid. */
  directMessages: 'dms.json',
  /** Group conversations. Effectively requires Enterprise Grid. */
  groupDirectMessages: 'mpims.json',
} as const;
