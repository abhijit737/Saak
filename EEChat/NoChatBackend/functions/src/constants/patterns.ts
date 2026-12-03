/**
 * Identifier formats, validation patterns and user-facing messages.
 *
 * The identifier format is a contract between this file, the security rules, the
 * importer and the Dart client. The rules validate ids with a literal regular
 * expression, so an id generated outside that pattern will be written happily by
 * the Admin SDK (which bypasses rules) and then be impossible for a client to reply
 * to. That failure is silent, so the shape is pinned here and covered by tests.
 */

/** Identifier layout. See `nochat_core/lib/src/constants/patterns.dart`. */
export const ID_FORMAT = {
  /**
   * Crockford base32. No padding, case-insensitive, and it omits I, L, O and U so an
   * identifier cannot be misread or accidentally spell a word.
   */
  alphabet: '0123456789ABCDEFGHJKMNPQRSTVWXYZ',
  /** Leading characters encoding the timestamp. */
  timestampChars: 10,
  /** Trailing characters carrying randomness, or an encoded Slack timestamp. */
  randomChars: 16,
  /** Total identifier length. */
  totalChars: 26,
  /** Radix of the encoding, being the alphabet length. */
  radix: 32,
  /**
   * Character placed after the timestamp to mark migrated provenance.
   *
   * Lets a client distinguish imported history from a message composed here without
   * reading the record body. A member of the alphabet, so a marked id still
   * validates.
   */
  importedMarker: 'S',
} as const;

/**
 * Validation patterns.
 *
 * Declared once at module scope. A regular expression compiles on construction, so
 * building one inside a loop over a hundred thousand imported messages recompiles it
 * a hundred thousand times.
 *
 * None of these carry the global flag. A global regex keeps `lastIndex` between
 * calls, which would make `test` alternate between true and false on identical
 * input, and that bug is invisible in a unit test that checks a single value.
 */
export const PATTERNS = {
  /**
   * A valid nochat identifier.
   *
   * Must stay identical to the pattern in `rules/database.rules.json`.
   */
  id: /^[0-9A-HJKMNP-TV-Z]{26}$/,

  /** A valid emoji shortname for a reaction. */
  emojiShortname: /^[a-z0-9_+-]{1,64}$/,

  /**
   * A plausible email address.
   *
   * Deliberately permissive. Fully validating an address by pattern is not possible,
   * and the only real proof is a delivered verification email.
   */
  email: /^[^\s@]+@[^\s@]+\.[^\s@]+$/,

  /**
   * A Firebase user id.
   *
   * User ids are concatenated into database paths, so an unvalidated one containing
   * a slash or `..` would let a caller point a read at a node of their choosing.
   */
  userId: /^[A-Za-z0-9_-]+$/,

  /** A path segment attempting to escape its prefix. */
  pathTraversal: /\.\./,

  /**
   * A Slack export daily message file.
   *
   * Slack writes one JSON array per calendar day, named `YYYY-MM-DD.json`.
   * Channel folders also contain other files (`canvas_in_the_conversation.json`,
   * canvases) that must not be treated as message history.
   */
  slackDailyFile: /^\d{4}-\d{2}-\d{2}\.json$/,
} as const;

/**
 * Messages returned to callers.
 *
 * Collected here for two reasons. Several are deliberately identical for different
 * causes, and that only stays true if they are written once: distinguishing "no such
 * member" from "deactivated member", or "wrong password" from "no such account",
 * lets an outsider enumerate accounts and memberships. And none of them may leak an
 * internal detail, which is easier to review as a list than scattered across
 * handlers.
 */
export const ERROR_MESSAGES = {
  /** Used for both a missing and a deactivated membership. */
  notAMember: 'Not a member of this organization.',

  /** Platform staff attempting a tenant-scoped action. */
  platformStaffNoTenantAccess:
    'Platform staff hold no organization-scoped access.',

  /** A member record holding a role no tenant should be able to contain. */
  invalidMembershipRecord: 'Invalid membership record for this organization.',

  /** Missing or malformed organization id. */
  organizationIdRequired: 'A valid organizationId is required.',

  /** Missing or malformed user id. */
  userIdRequired: 'A valid userId is required.',

  /** Callable invoked without a signed-in caller. */
  signInRequired: 'Sign-in is required.',

  /** Callable invoked without a valid App Check token. */
  unverifiedApp: 'This request did not come from a verified app instance.',

  /** A privileged action attempted without a second factor. */
  secondFactorRequired:
    'This action requires multi-factor authentication to be enrolled and used.',

  /** Writes attempted against a suspended organization. */
  organizationSuspended:
    'This organization is suspended. Reading is still available; changes are paused.',

  /** A role change that would leave nobody able to administer the organization. */
  lastAdmin:
    'An organization must keep at least one admin. Promote somebody else first.',

  /** An admin trying to remove their own last privilege. */
  cannotDemoteSelf:
    'You cannot remove your own admin role. Ask another admin to do it.',

  /** A request body that was not an object. */
  bodyRequired: 'A request body object is required.',

  /** Used for every invalid, expired, mismatched or already-used invitation. */
  invitationInvalid: 'That invitation is no longer valid.',

  /** An invitation redeemed before the address was verified. */
  verifyEmailFirst: 'Verify your email address before joining an organization.',

  /** A channel, member or job record that is not there. */
  notFound: 'That record could not be found.',
} as const;
