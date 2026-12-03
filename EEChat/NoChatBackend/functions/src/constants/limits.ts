/**
 * Limits, timings and runtime configuration.
 *
 * Mirrors `nochat_core/lib/src/constants/limits.dart` where a limit is shared with
 * the client, and adds the ones that only exist server-side. Where a number also
 * appears in `rules/database.rules.json` it is written there as a literal, because
 * the rules language cannot import a constant; the comment beside each value is
 * what ties them together.
 */

/** Limits on message content. */
export const MESSAGE_LIMITS = {
  /**
   * Longest message body, in UTF-16 code units.
   *
   * Matches the `length <= 16384` check on the `b` field in the rules. An unbounded
   * body is a cheap way for one member to run up an organization's bandwidth bill,
   * because everybody watching the channel downloads it.
   */
  maxBodyLength: 16384,

  /**
   * How far into the future a client-supplied timestamp may be, in milliseconds.
   *
   * Matches `now + 60000` in the rules. A far-future timestamp would pin a message
   * to the top of a channel permanently. The past is left unbounded because a
   * message composed offline is legitimately older than the moment it is written.
   */
  maxClockSkewMillis: 60_000,
} as const;

/** Limits on channels. */
export const CHANNEL_LIMITS = {
  /** Longest channel name, matching the rules check on `n`. */
  maxNameLength: 80,
  /** Longest topic, matching the rules check on `t`. */
  maxTopicLength: 250,
  /** Longest purpose, matching the rules check on `pu`. */
  maxPurposeLength: 250,
} as const;

/** Limits on organizations and membership. */
export const ORGANIZATION_LIMITS = {
  /** Longest organization name. */
  maxNameLength: 80,
  /** Shortest organization name, so a stray character cannot become a name. */
  minNameLength: 2,
  /**
   * How many organizations one account may belong to.
   *
   * Creating an organization is open to any signed-up user, so without a ceiling it
   * is a free way to consume our storage and quota.
   */
  maxOrganizationsPerUser: 10,
  /**
   * The smallest number of admins an organization may have.
   *
   * Enforced inside a transaction, because checking beforehand and acting afterwards
   * is a race: two concurrent demotions would each see two admins and both proceed.
   */
  minimumAdmins: 1,
} as const;

/** Limits on request payloads. */
export const REQUEST_LIMITS = {
  /** Longest identifier accepted in a callable payload. */
  maxIdLength: 26,
  /** Longest Firebase user id. */
  maxUserIdLength: 128,
  /** Longest email address, per the SMTP maximum. */
  maxEmailLength: 254,
  /** Longest free-text reason recorded against an administrative action. */
  maxReasonLength: 500,
  /** Longest storage path prefix accepted for an import. */
  maxStoragePrefixLength: 200,
  /** Default ceiling for any other string field. */
  maxGenericStringLength: 512,
} as const;

/** Invitation policy. */
export const INVITE_POLICY = {
  /**
   * How long an invitation stays valid, in milliseconds.
   *
   * A week is long enough to survive a holiday and short enough that a link found
   * in an old mailbox is useless. Bound to the invited address as well, so an
   * intercepted link cannot be redeemed by whoever finds it.
   */
  ttlMillis: 7 * 24 * 60 * 60 * 1000,

  /** Bytes of entropy in an invitation token, before base64url encoding. */
  tokenBytes: 32,
} as const;

/** Recording policy bounds. */
export const RECORDING_LIMITS = {
  /** Retention applied unless an admin chooses otherwise, in days. */
  defaultRetentionDays: 90,
  /** Shortest retention an admin may set, in days. */
  minRetentionDays: 1,
  /**
   * Longest retention an admin may set, in days.
   *
   * An upper bound as well as a lower one: indefinite retention of recorded
   * conversations is a liability, and the storage-minimisation obligations under
   * GDPR and India's DPDP Act both point the same way.
   */
  maxRetentionDays: 730,
} as const;

/** Limits and batch sizes for migration. */
export const MIGRATION_LIMITS = {
  /**
   * Messages per multi-location database update.
   *
   * Realtime Database accepts large updates, but an oversized one risks a timeout
   * that costs the whole batch, and a failed batch has to be retried in full. Five
   * hundred stays well inside limits while amortising the round trip across a
   * useful number of messages.
   */
  messageBatchSize: 500,

  /**
   * Largest reference file read inside a Function, in bytes.
   *
   * `users.json` for a large workspace is a few megabytes. Far beyond that suggests
   * either an unusual archive or an attempt to exhaust the instance's memory, and
   * both are better refused than discovered by an out-of-memory kill.
   */
  maxReferenceFileBytes: 32 * 1024 * 1024,

  /**
   * Identifiers per Firebase Auth batch lookup.
   *
   * `getUsers` accepts a hundred at a time. Batching matters because the
   * alternative is one lookup per member of the organization.
   */
  authLookupBatchSize: 100,

  /**
   * Largest daily channel file read inside a Function, in bytes.
   *
   * A busy channel's `YYYY-MM-DD.json` is usually small. Far beyond this
   * suggests a malformed archive, and reading it would risk the same
   * out-of-memory kill the reference-file ceiling exists to prevent.
   */
  maxDailyFileBytes: 16 * 1024 * 1024,

  /**
   * Seconds reserved at the end of a migration invocation so progress can
   * be persisted before the platform kills the instance.
   *
   * Without a reserve, a timeout mid-write leaves the job marked running
   * with no record of how far it got, and the next attempt restarts from
   * zero. Message writes are idempotent, so restarting is safe, but it is
   * also wasted work the admin is waiting on.
   */
  executionSafetySeconds: 60,
} as const;

/**
 * Cloud Functions runtime configuration.
 *
 * Declared here so that changing a region or a memory ceiling is one edit rather
 * than a search across every handler.
 */
export const RUNTIME = {
  /**
   * Deployment region.
   *
   * Must match the region the client is configured to call. A mismatch presents as
   * a CORS or not-found error rather than as anything that mentions regions.
   */
  region: 'us-central1',

  /**
   * Ceiling on concurrent instances.
   *
   * Without one, a runaway loop or an abusive client scales out until it exhausts
   * the budget, and the first signal is the bill. This is the cheapest guard
   * against that failure mode.
   */
  maxInstances: 20,

  /** Timeout for an ordinary callable, in seconds. */
  defaultTimeoutSeconds: 60,

  /**
   * Timeout for reading and planning an import, in seconds.
   *
   * The Cloud Functions maximum. Writing the messages themselves happens in a Cloud
   * Run job, because a large workspace export exceeds any Functions timeout.
   */
  migrationTimeoutSeconds: 540,

  /** Memory for the migration planner, which parses multi-megabyte JSON. */
  migrationMemory: '1GiB',
} as const;

/** Limits for a LiveKit huddle. */
export const HUDDLE_LIMITS = {
  /** Longest topic an admin or participant may set. */
  maxTopicLength: 80,
  /**
   * How long a join token stays valid, in seconds.
   *
   * LiveKit refreshes connected clients. This only gates the first connect.
   */
  tokenTtlSeconds: 7200,
  /** Ceiling on people in one huddle. */
  maxParticipants: 50,
} as const;

/** Presence heartbeat and sweeper timings. Mirrors Dart `PresenceTimings`. */
export const PRESENCE_TIMINGS = {
  /** Client heartbeat interval, milliseconds. */
  heartbeatIntervalMillis: 45_000,
  /** A heartbeat older than this is treated as gone. */
  expiryMillis: 2 * 60 * 1000,
  /** How often the sweeper runs. */
  sweepSchedule: 'every 5 minutes',
} as const;

/** Bounds for workspace search. */
export const SEARCH_LIMITS = {
  /** Longest query accepted by the callable. */
  maxQueryLength: 200,
  /** Hits returned in one call. */
  maxResults: 50,
  /** Distinct tokens stored per indexed message. */
  maxTokens: 40,
} as const;

/** FCM fan-out bounds. */
export const FCM_LIMITS = {
  /** Tokens sent in one `sendEachForMulticast` call. */
  multicastBatchSize: 500,
  /** Push body preview, in characters. */
  previewLength: 120,
} as const;
