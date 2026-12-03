/**
 * The string values that travel over the wire and sit in the database.
 *
 * Mirrors `nochat_core/lib/src/constants/wire_values.dart`. Declaring the stored
 * values separately from the names used in code means a refactoring can rename a
 * symbol freely, while the stored value cannot change by accident.
 *
 * The security rules compare against several of these literals directly, so all
 * three places are one contract.
 */

/** Role wire values. */
export const ROLE_VALUES = {
  /** nochat's own staff. Cross-tenant, limited to platform metadata. */
  superadmin: 'superadmin',
  /** Organization administrator. */
  admin: 'admin',
  /** Ordinary organization member. */
  member: 'member',
} as const;

/** Channel kind wire values. */
export const CHANNEL_KIND_VALUES = {
  /** Readable by every member of the organization. */
  public: 'public',
  /** Readable only by an explicit member list. */
  private: 'private',
  /** One-to-one conversation. */
  direct: 'dm',
  /** Group conversation between named people, with no channel name. */
  groupDirect: 'mpdm',
} as const;

/** Consent mode wire values. */
export const CONSENT_MODE_VALUES = {
  /**
   * Recording cannot start until every participant agrees.
   *
   * Required across the EU, Canada, Australia and several US states. It is the
   * default because the wrong default here is a legal problem, not an inconvenience.
   */
  allParty: 'all_party',
  /** Participants are clearly told what is being recorded and may leave. */
  disclose: 'disclose',
} as const;

/** Import job status wire values. */
export const IMPORT_STATUS_VALUES = {
  /** Reference files read and a plan produced; nothing written yet. */
  preflight: 'preflight',
  /** Messages are being written. */
  running: 'running',
  /** Finished successfully. */
  completed: 'completed',
  /**
   * Stopped on an error.
   *
   * Safe to re-run: message ids are derived from Slack timestamps, so a second
   * attempt overwrites the same rows rather than duplicating history.
   */
  failed: 'failed',
} as const;

/** Provenance values for a migrated message. */
export const IMPORT_SOURCE_VALUES = {
  /** Migrated from a Slack workspace export. */
  slack: 'slack',
} as const;

/** Custom claim names on a Firebase ID token. */
export const CLAIM_KEYS = {
  /**
   * Marks a caller as nochat platform staff.
   *
   * A claim rather than a database record because it is checked by the Cloud
   * Storage and Firestore rules, which cannot read the Realtime Database. It is
   * also the one role that must not be forgeable by writing to a tenant's data.
   */
  superadmin: 'superadmin',
} as const;

/**
 * Keys read from the `firebase` object inside an ID token.
 *
 * Not our own claims: these are set by Firebase Authentication itself.
 */
export const TOKEN_KEYS = {
  /** Container for Firebase's own sign-in metadata. */
  firebase: 'firebase',
  /**
   * Present when the caller completed a second factor during this sign-in.
   *
   * Distinct from having a factor enrolled. The destructive administrative actions
   * require that a second factor was actually used, not merely registered.
   */
  signInSecondFactor: 'sign_in_second_factor',
  /** The caller's email address. */
  email: 'email',
  /** Whether that address has been verified. */
  emailVerified: 'email_verified',
} as const;

/** The multi-factor identifier for authenticator-app codes. */
export const TOTP_FACTOR_ID = 'totp';

/**
 * Prefix given to a member created to stand in for a Slack account.
 *
 * The id is derived from the Slack id rather than generated, so re-running an
 * import reuses the same placeholder instead of creating a second one beside it.
 */
export const SLACK_PLACEHOLDER_PREFIX = 'slack_';

/** Builds the placeholder member id for a Slack user id. */
export function slackPlaceholderId(slackUserId: string): string {
  return `${SLACK_PLACEHOLDER_PREFIX}${slackUserId}`;
}

/** Whether a user id refers to a placeholder rather than a real account. */
export function isSlackPlaceholder(userId: string): boolean {
  return userId.startsWith(SLACK_PLACEHOLDER_PREFIX);
}
