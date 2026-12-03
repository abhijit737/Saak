/**
 * Text shown to an admin during a migration.
 *
 * Collected here rather than built at the point it is raised, because these strings are
 * the entire explanation somebody gets for why their private channels or direct messages
 * are missing. That is a support question if it is worded badly, so the wording deserves
 * to be reviewable in one place.
 */

/** Warnings raised by the preflight report. */
export const MIGRATION_WARNINGS = {
  /**
   * The archive contains public channels only.
   *
   * The common case rather than an error: Slack's Free and Pro plans cannot export
   * anything else. Worded to make clear this is a limit of the source workspace's plan,
   * not something nochat failed to do.
   */
  publicChannelsOnly:
    'This archive contains public channels only. Private channels and direct ' +
    'messages are not included, which is expected on Slack Free and Pro plans. ' +
    'Exporting private channels requires Business+ with an approved application, ' +
    'and direct messages require Enterprise Grid.',

  /** The archive includes private channels but no direct messages. */
  noDirectMessages:
    'This archive includes private channels but no direct messages. Exporting ' +
    'direct messages requires Enterprise Grid with Discovery API approval.',

  /**
   * Some Slack accounts could not be matched to a nochat account.
   *
   * Explicitly says the history is still imported and still readable, and that inviting
   * those people and re-running reattaches it. Without that, the natural reading is
   * that some history was lost.
   */
  unmatchedUsers: (count: number): string =>
    `${count} Slack ${count === 1 ? 'account' : 'accounts'} could not be matched ` +
    'to a nochat account by email. Their messages will be imported and attributed ' +
    'to placeholder members, so conversations stay complete and readable. Invite ' +
    'them and re-run the import to reattach their history to their real account.',
} as const;

/** Errors reported to an admin when a migration cannot start or cannot continue. */
export const MIGRATION_ERRORS = {
  /** The storage prefix does not contain the reference files an export always has. */
  missingReferenceFiles:
    'That location does not look like an unpacked Slack export. Expected to find ' +
    'users.json and channels.json at the top level.',

  /** A reference file is larger than we will read inside a Function. */
  referenceFileTooLarge:
    'A reference file in that archive is too large to process. Contact support so ' +
    'we can run the import out of band.',

  /** A reference file is present but not parseable. */
  referenceFileUnreadable:
    'A reference file in that archive could not be read as JSON. It may be ' +
    'truncated or still uploading.',

  /** Another import is already running for this organization. */
  importAlreadyRunning:
    'An import is already running for this organization. Wait for it to finish, ' +
    'or contact support if it appears to be stuck.',

  /** The requested import job does not exist. */
  importNotFound: 'No import with that identifier exists for this organization.',

  /** A daily channel file is larger than we will read inside a Function. */
  dailyFileTooLarge:
    'A channel history file in that archive is too large to process. Contact ' +
    'support so we can run the import out of band.',

  /** A daily channel file is present but not parseable. */
  dailyFileUnreadable:
    'A channel history file in that archive could not be read as JSON. It may ' +
    'be truncated or still uploading.',

  /** The Firestore job record is missing fields needed to resume. */
  importRecordIncomplete:
    'That import cannot be resumed because its stored plan is incomplete. ' +
    'Start a new import from the same archive; message ids are reused so ' +
    'history will not be duplicated.',
} as const;
