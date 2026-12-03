/**
 * Every Realtime Database field key used by the backend.
 *
 * The keys are one or two characters because Realtime Database bills bytes
 * transferred and a field name is re-sent with every copy of every record. A
 * channel with a hundred thousand messages would pay for `authorId` a hundred
 * thousand times; it pays for `a` once per message instead.
 *
 * The cost of that choice is that the keys are meaningless on sight, which is
 * exactly why they are declared here rather than written inline. A literal `'tr'`
 * in a handler is unreviewable, and a typo in one does not throw: it writes or
 * reads a field nobody looks at, which presents as missing data.
 *
 * This mirrors `nochat_core/lib/src/constants/field_keys.dart`. Both files are the
 * wire format, so changing one without the other is data corruption rather than a
 * compile error. `as const` keeps the values literal types, so a typo in a caller
 * is caught at build time.
 */

/** Field keys for `/orgs/{orgId}/meta`. */
export const ORG_FIELDS = {
  /** Organization display name. String. */
  name: 'n',
  /** Creation time, milliseconds since epoch. Number. */
  createdAt: 'c',
  /** Billing plan identifier. String. */
  plan: 'p',
  /**
   * Whether writes are frozen. Boolean.
   *
   * Read by the security rules on every write, which is why it sits directly under
   * `meta`: rules pay for the depth of every path they traverse.
   */
  suspended: 's',
  /** Nested recording policy. Object keyed by {@link RECORDING_FIELDS}. */
  recording: 'rec',
} as const;

/** Field keys for the recording policy under `/orgs/{orgId}/meta/rec`. */
export const RECORDING_FIELDS = {
  /** Whether recording is available in this organization. Boolean. */
  enabled: 'e',
  /** Consent mode wire value. String. */
  consentMode: 'cm',
  /** Days a recording is retained before deletion. Number. */
  retentionDays: 'rd',
  /** User ids individually permitted to record. Object of id to `true`. */
  allowedRecorders: 'ar',
  /** Whether direct-message huddles may be recorded. Boolean. */
  allowDirectMessageHuddles: 'dm',
} as const;

/** Field keys for `/orgs/{orgId}/members/{userId}`. */
export const MEMBER_FIELDS = {
  /**
   * Role wire value. String.
   *
   * Never writable by a client. The rules refuse writes to this key at every
   * level, so privilege escalation is impossible from a device regardless of
   * application bugs.
   */
  role: 'r',
  /** Join time, milliseconds since epoch. Number. */
  joinedAt: 'j',
  /**
   * Display name. String.
   *
   * Populated only for the placeholder members a migration creates, which is what
   * keeps imported history from a departed colleague readable.
   */
  displayName: 'dn',
  /**
   * Whether the membership is revoked. Boolean.
   *
   * Departure is a deactivation rather than a deletion, so that every message the
   * person wrote keeps a name against it.
   */
  deactivated: 'd',
  /** Permissions granted individually. Object of permission name to `true`. */
  extraPermissions: 'xp',
} as const;

/** Field keys for `/orgs/{orgId}/channels/{channelId}`. */
export const CHANNEL_FIELDS = {
  /** Channel kind wire value. String. */
  kind: 'k',
  /** Channel name. String. */
  name: 'n',
  /** Creation time, milliseconds since epoch. Number. */
  createdAt: 'c',
  /** Topic line. String. */
  topic: 't',
  /** Longer purpose description. String. */
  purpose: 'pu',
  /** Creator's user id. String. */
  createdBy: 'cb',
  /** Whether archived. Boolean. */
  archived: 'a',
  /** Explicit member set. Object of user id to `true`. */
  memberIds: 'm',
  /**
   * Source Slack channel id. String.
   *
   * Written only through the Admin SDK. It is what makes a second import update
   * the same channel rather than create a twin beside it.
   */
  slackChannelId: 'sid',
} as const;

/** Field keys for `/orgs/{orgId}/messages/{channelId}/{messageId}`. */
export const MESSAGE_FIELDS = {
  /** Author user id. String, frozen after creation by the rules. */
  authorId: 'a',
  /** Body in nochat markup. String. */
  body: 'b',
  /** Creation time, milliseconds since epoch. Number. */
  createdAt: 't',
  /** Thread root message id. String, absent on a top-level message. */
  threadRootId: 'tr',
  /** Last edit time, milliseconds since epoch. Number. */
  editedAt: 'e',
  /**
   * Deletion time, milliseconds since epoch. Number.
   *
   * Deletion writes a tombstone rather than removing the row, so a device that was
   * offline converges on the deletion instead of re-propagating the copy it holds.
   */
  deletedAt: 'del',
  /** Attachment list. Array of objects. */
  attachments: 'at',
  /** Reactions, as emoji name to an object of reactor id to `true`. */
  reactions: 'rx',
  /** Denormalised reply count. Number. */
  replyCount: 'rc',
  /**
   * Provenance for a migrated message. String.
   *
   * Rejected from clients by the rules: a forged provenance marker could disguise
   * a fabricated message as migrated history, which is what a reader would trust.
   */
  importedFrom: 'imp',
  /** Generated-event subtype such as `channel_join`. String. */
  systemEvent: 'sub',
} as const;

/** Field keys for an entry in {@link MESSAGE_FIELDS.attachments}. */
export const ATTACHMENT_FIELDS = {
  /** Stable identifier; the original Slack file id for imports. String. */
  id: 'id',
  /** Original file name. String. */
  name: 'n',
  /** Path within our own storage bucket, never a third-party URL. String. */
  storagePath: 'p',
  /** MIME type. String. */
  mimeType: 'mt',
  /** Size in bytes. Number. */
  sizeBytes: 'sz',
  /** Pixel width. Number. */
  width: 'w',
  /** Pixel height. Number. */
  height: 'h',
} as const;

/** Field keys for an entry in `/orgs/{orgId}/audit`. */
export const AUDIT_FIELDS = {
  /** Action identifier. String. */
  action: 'a',
  /** User id of whoever acted. String. */
  actorUserId: 'u',
  /** When it happened, milliseconds since epoch. Number. */
  occurredAt: 't',
  /** The member, channel or message acted upon. String. */
  targetId: 'tg',
  /** Additional non-sensitive context. Object. */
  detail: 'd',
  /** Correlation identifier for the originating request. String. */
  correlationId: 'c',
} as const;

/**
 * Field keys for an entry in `/orgs/{orgId}/imports`.
 *
 * Readable words rather than abbreviations, unlike the keys above. There is one
 * import record per migration rather than one per message, so the byte cost is
 * irrelevant and legibility while watching a long job is worth more.
 */
export const IMPORT_FIELDS = {
  /** Job status wire value. String. */
  status: 'status',
  /** Channels finished. Number. */
  channelsDone: 'channelsDone',
  /** Channels in the job. Number. */
  channelsTotal: 'channelsTotal',
  /** Messages written. Number. */
  messagesImported: 'messagesImported',
  /** Attachments copied into our storage. Number. */
  filesCopied: 'filesCopied',
  /** Attachments that could not be copied. Number. */
  filesSkipped: 'filesSkipped',
  /** Start time, milliseconds since epoch. Number. */
  startedAt: 'startedAt',
  /** Finish time, milliseconds since epoch. Number. */
  finishedAt: 'finishedAt',
  /** Failure summary safe to show an admin. String. */
  error: 'error',

  /**
   * Index of the next channel still to import. Number.
   *
   * Lets a timed-out invocation resume without re-walking channels it has
   * already finished. Re-importing a finished channel is safe (ids are
   * derived from Slack `ts`) but it is wasted work.
   */
  nextChannelIndex: 'nextChannelIndex',
} as const;

/** Field keys for `/platform/orgs/{orgId}`, the platform staff surface. */
export const PLATFORM_ORG_FIELDS = {
  /** Organization name. String. */
  name: 'n',
  /** Creation time, milliseconds since epoch. Number. */
  createdAt: 'c',
  /** Billing plan. String. */
  plan: 'p',
  /** Whether suspended. Boolean. */
  suspended: 's',
  /** User id of whoever created the organization. String. */
  ownerUserId: 'owner',
} as const;

/** Field keys for `/orgs/{orgId}/huddles/{channelId}`. */
export const HUDDLE_FIELDS = {
  /** LiveKit room name. String. */
  roomName: 'rn',
  /** User id of whoever started the huddle. String. */
  startedBy: 'sb',
  /** Start time, milliseconds since epoch. Number. */
  startedAt: 'sa',
  /** Optional topic. String. */
  topic: 't',
  /** Participants, user id to `true`. Object. */
  participants: 'p',
  /** Whether a recording is in progress. Boolean. */
  recording: 'rec',
  /** Recording session id. String. */
  recordingId: 'rid',
  /** LiveKit egress id. String. */
  egressId: 'eg',
} as const;

/** Field keys for `/orgs/{orgId}/presence/{userId}`. */
export const PRESENCE_FIELDS = {
  /** Presence state wire value. String. */
  state: 's',
  /** Last heartbeat, milliseconds since epoch. Number. */
  heartbeatAt: 'hb',
} as const;

/** Field keys for `/users/{userId}/fcmTokens/{tokenId}`. */
export const FCM_TOKEN_FIELDS = {
  /** Device token. String. */
  token: 't',
  /** Last registration time, milliseconds since epoch. Number. */
  updatedAt: 'ua',
} as const;

/** Firestore search-index document fields. Readable names: this is not a hot RTDB path. */
export const SEARCH_MESSAGE_FIELDS = {
  channelId: 'channelId',
  authorId: 'authorId',
  body: 'body',
  createdAt: 'createdAt',
  tokens: 'tokens',
} as const;
