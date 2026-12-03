/**
 * The admin-facing surface for Slack migration.
 *
 * Planning and execution are separate callables. `startSlackImport` validates, plans and
 * writes channels; `executeSlackImport` walks the daily JSON files and writes messages.
 * A workspace export can hold more history than one Function timeout, so execution
 * persists progress and can be called again until the job completes. Message ids are
 * derived from Slack `ts`, so a resumed pass overwrites the same rows rather than
 * duplicating history.
 */

import { getAuth } from 'firebase-admin/auth';
import { getDatabase } from 'firebase-admin/database';
import { getFirestore } from 'firebase-admin/firestore';
import { getStorage } from 'firebase-admin/storage';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { logger } from 'firebase-functions/v2';

import { resolveAuthority } from '../authz/authority';
import { writeAuditEntry } from '../authz/audit';
import {
  requireCaller,
  requireObject,
  requirePermission,
  requireRecentMultiFactor,
  requireString,
} from '../authz/guards';
import { CHANNEL_FIELDS, IMPORT_FIELDS } from '../constants/field-keys';
import { MIGRATION_LIMITS, REQUEST_LIMITS } from '../constants/limits';
import { PATTERNS } from '../constants/patterns';
import {
  DbPaths,
  FirestorePaths,
  SlackExportFiles,
  StoragePaths,
} from '../constants/paths';
import {
  IMPORT_STATUS_VALUES,
  isSlackPlaceholder,
} from '../constants/wire-values';
import {
  buildImportPlan,
  buildPreflight,
  executeImportJob,
  markImportFailed,
  MIGRATION_ERRORS,
  writeStructure,
} from '../slack/importer';
import type { SlackConversation, SlackUser } from '../slack/types';
import { generateId } from '../util/ids';
import {
  MIGRATION_CALLABLE_OPTIONS,
  CALLABLE_OPTIONS,
  readOrganizationId,
} from './shared';

/** Payload field carrying the storage prefix of the unpacked archive. */
const FIELD_ARCHIVE_PREFIX = 'archivePrefix';

/** Payload field selecting preview rather than execution. */
const FIELD_PREVIEW_ONLY = 'previewOnly';

/** Payload field identifying an import job. */
const FIELD_IMPORT_ID = 'importId';

/** Bytes per megabyte, for phrasing the size limit in an error message. */
const BYTES_PER_MEGABYTE = 1024 * 1024;

/**
 * Reads and parses one reference file from the archive.
 *
 * Returns null when the file is absent, which is the normal case rather than an error:
 * which reference files exist is exactly how the source workspace's export tier is
 * detected.
 */
async function readJsonArray(
  bucketName: string,
  path: string,
): Promise<unknown[] | null> {
  const file = getStorage().bucket(bucketName).file(path);
  const [exists] = await file.exists();
  if (!exists) return null;

  // Size is checked before download, so an oversized file is refused rather than
  // discovered by an out-of-memory kill part way through reading it.
  const [metadata] = await file.getMetadata();
  const size = Number(metadata.size ?? 0);
  if (size > MIGRATION_LIMITS.maxReferenceFileBytes) {
    const limitMegabytes = MIGRATION_LIMITS.maxReferenceFileBytes / BYTES_PER_MEGABYTE;
    throw new HttpsError(
      'invalid-argument',
      `${MIGRATION_ERRORS.referenceFileTooLarge} (limit ${limitMegabytes} MB)`,
    );
  }

  const [contents] = await file.download();
  let parsed: unknown;
  try {
    parsed = JSON.parse(contents.toString('utf8'));
  } catch (error) {
    // The parse error is logged but not returned: it can quote fragments of file
    // contents, and the actionable part for the caller is only which file is bad.
    logger.warn('Malformed Slack reference file', {
      path,
      error: error instanceof Error ? error.message : String(error),
    });
    throw new HttpsError(
      'invalid-argument',
      MIGRATION_ERRORS.referenceFileUnreadable,
    );
  }

  if (!Array.isArray(parsed)) {
    throw new HttpsError(
      'invalid-argument',
      MIGRATION_ERRORS.referenceFileUnreadable,
    );
  }
  // `JSON.parse` is typed as `any`, and `Array.isArray` narrows only to `any[]`. Widening
  // to `unknown[]` here keeps that looseness from spreading into the planner, which would
  // silently disable type checking on every field of every imported record.
  return parsed as unknown[];
}

/**
 * Builds a map of verified email address to nochat user id for an organization's members.
 *
 * Addresses come from the Auth records rather than from member records, because Auth is
 * where a *verified* address lives. Matching on an unverified address would let somebody
 * claim another person's imported history simply by signing up with their email, which is
 * the one attack this whole import path really has to withstand.
 */
async function buildEmailIndex(
  organizationId: string,
): Promise<ReadonlyMap<string, string>> {
  const snapshot = await getDatabase().ref(DbPaths.members(organizationId)).get();
  const members = (snapshot.val() as Record<string, unknown> | null) ?? {};

  // Placeholders have no Auth record by definition, so looking them up would be a wasted
  // round trip per departed colleague.
  const userIds = Object.keys(members).filter((uid) => !isSlackPlaceholder(uid));

  const auth = getAuth();
  const index = new Map<string, string>();

  for (
    let offset = 0;
    offset < userIds.length;
    offset += MIGRATION_LIMITS.authLookupBatchSize
  ) {
    const chunk = userIds
      .slice(offset, offset + MIGRATION_LIMITS.authLookupBatchSize)
      .map((uid) => ({ uid }));
    const result = await auth.getUsers(chunk);
    for (const user of result.users) {
      if (user.email !== undefined && user.emailVerified) {
        index.set(user.email.toLowerCase(), user.uid);
      }
    }
  }
  return index;
}

/**
 * Validates the archive prefix.
 *
 * The prefix is concatenated into object paths, so an unvalidated value could read outside
 * the organization's own area. Both checks are needed: the prefix constraint stops a
 * caller naming another tenant's bucket area outright, and the traversal check stops them
 * starting inside their own and climbing out.
 */
function assertArchivePrefix(archivePrefix: string, organizationId: string): void {
  const expectedRoot = StoragePaths.slackImportRoot(organizationId);
  if (!archivePrefix.startsWith(expectedRoot)) {
    throw new HttpsError(
      'invalid-argument',
      `${FIELD_ARCHIVE_PREFIX} must sit inside this organization's import area.`,
    );
  }
  if (PATTERNS.pathTraversal.test(archivePrefix)) {
    throw new HttpsError(
      'invalid-argument',
      `${FIELD_ARCHIVE_PREFIX} is not a valid path.`,
    );
  }
}

/**
 * Reads existing Slack-to-nochat channel mappings.
 *
 * Supplied to the planner so a re-run updates the channels a previous run created rather
 * than making duplicates beside them.
 */
async function readExistingChannelMap(
  organizationId: string,
): Promise<Map<string, string>> {
  const snapshot = await getDatabase().ref(DbPaths.channels(organizationId)).get();
  const channels =
    (snapshot.val() as Record<string, Record<string, unknown>> | null) ?? {};

  const mapping = new Map<string, string>();
  for (const [channelId, record] of Object.entries(channels)) {
    const slackId = record[CHANNEL_FIELDS.slackChannelId];
    if (typeof slackId === 'string') mapping.set(slackId, channelId);
  }
  return mapping;
}

/** The reference files an export carries, with absent tiers left null. */
interface ReferenceFiles {
  /** Parsed `users.json`. Present in every export. */
  readonly users: unknown[];
  /** Parsed `channels.json`. Present in every export. */
  readonly channels: unknown[];
  /** Parsed `groups.json`, or null on a plan that cannot export private channels. */
  readonly privateChannels: unknown[] | null;
  /** Parsed `dms.json`, or null without Enterprise Grid. */
  readonly directMessages: unknown[] | null;
  /** Parsed `mpims.json`, or null without Enterprise Grid. */
  readonly groupDirectMessages: unknown[] | null;
}

/**
 * Reads every reference file the archive may contain.
 *
 * The five reads are issued together. Sequentially this would be five round trips before
 * any work starts, on a request an admin is already waiting on.
 */
async function readReferenceFiles(
  bucketName: string,
  archivePrefix: string,
): Promise<ReferenceFiles> {
  const [users, channels, privateChannels, directMessages, groupDirectMessages] =
    await Promise.all([
      readJsonArray(bucketName, `${archivePrefix}/${SlackExportFiles.users}`),
      readJsonArray(bucketName, `${archivePrefix}/${SlackExportFiles.channels}`),
      readJsonArray(
        bucketName,
        `${archivePrefix}/${SlackExportFiles.privateChannels}`,
      ),
      readJsonArray(
        bucketName,
        `${archivePrefix}/${SlackExportFiles.directMessages}`,
      ),
      readJsonArray(
        bucketName,
        `${archivePrefix}/${SlackExportFiles.groupDirectMessages}`,
      ),
    ]);

  // Both are present in every export at every Slack tier, so their absence means this is
  // not an unpacked export rather than that it is a limited one.
  if (users === null || channels === null) {
    throw new HttpsError(
      'invalid-argument',
      MIGRATION_ERRORS.missingReferenceFiles,
    );
  }

  return {
    users,
    channels,
    privateChannels,
    directMessages,
    groupDirectMessages,
  };
}

/**
 * Records a started import in both datastores.
 *
 * The Realtime Database copy is live progress a client can subscribe to; the Firestore copy
 * is the durable record, and it carries the resolved identifier maps so the Cloud Run job
 * does not have to rebuild the plan. Rebuilding it would risk deriving different channel
 * ids and importing every channel a second time alongside the first.
 */
async function recordImportStarted(options: {
  organizationId: string;
  importId: string;
  startedBy: string;
  archivePrefix: string;
  plan: ReturnType<typeof buildImportPlan>;
  preflight: ReturnType<typeof buildPreflight>;
  now: number;
}): Promise<void> {
  const { organizationId, importId, plan, preflight, now } = options;

  await getDatabase().ref(DbPaths.importJob(organizationId, importId)).set({
    [IMPORT_FIELDS.status]: IMPORT_STATUS_VALUES.running,
    [IMPORT_FIELDS.channelsDone]: 0,
    [IMPORT_FIELDS.channelsTotal]: plan.channels.length,
    [IMPORT_FIELDS.messagesImported]: 0,
    [IMPORT_FIELDS.filesCopied]: 0,
    [IMPORT_FIELDS.filesSkipped]: 0,
    [IMPORT_FIELDS.startedAt]: now,
    [IMPORT_FIELDS.nextChannelIndex]: 0,
  });

  await getFirestore()
    .collection(FirestorePaths.organizations)
    .doc(organizationId)
    .collection(FirestorePaths.imports)
    .doc(importId)
    .set({
      status: IMPORT_STATUS_VALUES.running,
      startedAt: now,
      startedBy: options.startedBy,
      archivePrefix: options.archivePrefix,
      scope: preflight.scope,
      channelsTotal: plan.channels.length,
      matchedUserCount: preflight.matchedUserCount,
      unmatchedUserCount: preflight.unmatchedUserCount,
      channelMap: Object.fromEntries(
        plan.channels.map((channel) => [channel.slackId, channel.nochatId]),
      ),
      userMap: Object.fromEntries(plan.maps.users),
    });
}

/**
 * Plans an import and, unless asked only to preview, starts it.
 *
 * Preview is the default, and deliberately so: `previewOnly` has to be explicitly `false`
 * to write anything. An admin should see how many channels and people are involved, and
 * which of them could not be matched, before any history is touched.
 */
export const startSlackImport = onCall(
  MIGRATION_CALLABLE_OPTIONS,
  async (request) => {
    const caller = requireCaller(request);
    const data = requireObject(request.data);

    const organizationId = readOrganizationId(data);
    const archivePrefix = requireString(data, FIELD_ARCHIVE_PREFIX, {
      maxLength: REQUEST_LIMITS.maxStoragePrefixLength,
    });
    const previewOnly = data[FIELD_PREVIEW_ONLY] !== false;

    assertArchivePrefix(archivePrefix, organizationId);

    const authority = await resolveAuthority(caller, organizationId);
    requirePermission(authority, 'runMigration');
    requireRecentMultiFactor(caller);

    const files = await readReferenceFiles(
      getStorage().bucket().name,
      archivePrefix,
    );

    const [emailIndex, existingChannelIdBySlackId] = await Promise.all([
      buildEmailIndex(organizationId),
      readExistingChannelMap(organizationId),
    ]);

    const plan = buildImportPlan({
      organizationId,
      slackUsers: files.users as SlackUser[],
      nochatUserIdByEmail: emailIndex,
      publicChannels: files.channels as SlackConversation[],
      ...(files.privateChannels === null
        ? {}
        : { privateChannels: files.privateChannels as SlackConversation[] }),
      ...(files.directMessages === null
        ? {}
        : { directMessages: files.directMessages as SlackConversation[] }),
      ...(files.groupDirectMessages === null
        ? {}
        : {
            groupDirectMessages:
              files.groupDirectMessages as SlackConversation[],
          }),
      existingChannelIdBySlackId,
    });

    const preflight = buildPreflight(plan, {
      privateChannels: files.privateChannels !== null,
      directMessages: files.directMessages !== null,
    });

    if (previewOnly) {
      return { previewOnly: true, preflight };
    }

    const importId = generateId();
    const now = Date.now();

    // Channels and placeholder members are written from here, because they are bounded in
    // number and because the Cloud Run job needs them to exist before it can attach
    // messages. The messages themselves are the job's work.
    await writeStructure(plan);

    await recordImportStarted({
      organizationId,
      importId,
      startedBy: authority.userId,
      archivePrefix,
      plan,
      preflight,
      now,
    });

    await writeAuditEntry({
      organizationId,
      action: 'migration.started',
      actorUserId: authority.userId,
      targetId: importId,
      detail: {
        scope: preflight.scope,
        channels: preflight.channelCount,
        directMessages: preflight.directMessageCount,
      },
    });

    logger.info('Slack import started', {
      organizationId,
      importId,
      actorUserId: authority.userId,
      channelsTotal: plan.channels.length,
    });

    return { previewOnly: false, importId, preflight };
  },
);

/**
 * Progress for one import, as returned to an admin.
 *
 * An explicit shape rather than the raw record, for two reasons. The stored record uses the
 * abbreviated field keys, which no client should have to know; and returning a database
 * value directly means any field added to the record later is published to callers without
 * anybody deciding to.
 */
export interface SlackImportStatus {
  /** Job status, one of {@link IMPORT_STATUS_VALUES}. */
  readonly status: string;
  /** Channels finished so far. */
  readonly channelsDone: number;
  /** Channels in the job overall. */
  readonly channelsTotal: number;
  /** Messages written so far. */
  readonly messagesImported: number;
  /** Attachments copied into our storage. */
  readonly filesCopied: number;
  /** Attachments that could not be copied. */
  readonly filesSkipped: number;
  /** Job start time, milliseconds since epoch. */
  readonly startedAt: number | null;
  /** Job finish time, or null while still running. */
  readonly finishedAt: number | null;
  /** Failure summary, or null unless the job failed. */
  readonly error: string | null;
}

/** Reads a numeric field from a stored record, defaulting to zero. */
function numberField(record: Record<string, unknown>, key: string): number {
  const value = record[key];
  return typeof value === 'number' ? value : 0;
}

/** Reads an optional numeric field from a stored record. */
function optionalNumberField(
  record: Record<string, unknown>,
  key: string,
): number | null {
  const value = record[key];
  return typeof value === 'number' ? value : null;
}

/**
 * Progress for one import, so an admin can watch a long migration.
 *
 * Read through a callable rather than directly from the database, because the progress
 * record is only useful to somebody who may run migrations, and that is a permission check
 * rather than a membership check.
 */
export const getSlackImportStatus = onCall(
  CALLABLE_OPTIONS,
  async (request): Promise<SlackImportStatus> => {
    const caller = requireCaller(request);
    const data = requireObject(request.data);

    const organizationId = readOrganizationId(data);
    const importId = requireString(data, FIELD_IMPORT_ID, {
      maxLength: REQUEST_LIMITS.maxIdLength,
    });

    const authority = await resolveAuthority(caller, organizationId);
    requirePermission(authority, 'runMigration');

    const snapshot = await getDatabase()
      .ref(DbPaths.importJob(organizationId, importId))
      .get();
    if (!snapshot.exists()) {
      throw new HttpsError('not-found', MIGRATION_ERRORS.importNotFound);
    }

    const record = (snapshot.val() ?? {}) as Record<string, unknown>;
    const status = record[IMPORT_FIELDS.status];
    const error = record[IMPORT_FIELDS.error];

    return {
      status: typeof status === 'string' ? status : IMPORT_STATUS_VALUES.running,
      channelsDone: numberField(record, IMPORT_FIELDS.channelsDone),
      channelsTotal: numberField(record, IMPORT_FIELDS.channelsTotal),
      messagesImported: numberField(record, IMPORT_FIELDS.messagesImported),
      filesCopied: numberField(record, IMPORT_FIELDS.filesCopied),
      filesSkipped: numberField(record, IMPORT_FIELDS.filesSkipped),
      startedAt: optionalNumberField(record, IMPORT_FIELDS.startedAt),
      finishedAt: optionalNumberField(record, IMPORT_FIELDS.finishedAt),
      error: typeof error === 'string' ? error : null,
    };
  },
);

/**
 * Rebuilds the import plan from the archive a job already recorded.
 *
 * Rebuilt rather than stored in full: the plan holds identifier maps that are
 * cheaper to derive again from the same reference files than to keep in sync
 * across a long-running job. Channel ids come from the existing mapping so a
 * resume writes into the same channels the first pass created.
 */
async function rebuildPlan(
  organizationId: string,
  archivePrefix: string,
): Promise<ReturnType<typeof buildImportPlan>> {
  const files = await readReferenceFiles(
    getStorage().bucket().name,
    archivePrefix,
  );

  const [emailIndex, existingChannelIdBySlackId] = await Promise.all([
    buildEmailIndex(organizationId),
    readExistingChannelMap(organizationId),
  ]);

  return buildImportPlan({
    organizationId,
    slackUsers: files.users as SlackUser[],
    nochatUserIdByEmail: emailIndex,
    publicChannels: files.channels as SlackConversation[],
    ...(files.privateChannels === null
      ? {}
      : { privateChannels: files.privateChannels as SlackConversation[] }),
    ...(files.directMessages === null
      ? {}
      : { directMessages: files.directMessages as SlackConversation[] }),
    ...(files.groupDirectMessages === null
      ? {}
      : {
          groupDirectMessages:
            files.groupDirectMessages as SlackConversation[],
        }),
    existingChannelIdBySlackId,
  });
}

/**
 * Walks daily JSON files and writes messages for a started import.
 *
 * Separated from {@link startSlackImport} so planning can finish and return a
 * preflight report without also having to finish every channel in the same
 * invocation. Safe to call again: finished channels are skipped via
 * `nextChannelIndex`, and message ids are derived from Slack `ts`.
 */
export const executeSlackImport = onCall(
  MIGRATION_CALLABLE_OPTIONS,
  async (request) => {
    const caller = requireCaller(request);
    const data = requireObject(request.data);

    const organizationId = readOrganizationId(data);
    const importId = requireString(data, FIELD_IMPORT_ID, {
      maxLength: REQUEST_LIMITS.maxIdLength,
    });

    const authority = await resolveAuthority(caller, organizationId);
    requirePermission(authority, 'runMigration');

    const jobSnapshot = await getFirestore()
      .collection(FirestorePaths.organizations)
      .doc(organizationId)
      .collection(FirestorePaths.imports)
      .doc(importId)
      .get();
    if (!jobSnapshot.exists) {
      throw new HttpsError('not-found', MIGRATION_ERRORS.importNotFound);
    }

    const job = (jobSnapshot.data() ?? {}) as Record<string, unknown>;
    const archivePrefix = job.archivePrefix;
    if (typeof archivePrefix !== 'string' || archivePrefix.length === 0) {
      throw new HttpsError(
        'failed-precondition',
        MIGRATION_ERRORS.importRecordIncomplete,
      );
    }

    const progressSnapshot = await getDatabase()
      .ref(DbPaths.importJob(organizationId, importId))
      .get();
    const progress = (progressSnapshot.val() ?? {}) as Record<string, unknown>;
    const status = progress[IMPORT_FIELDS.status];
    if (status === IMPORT_STATUS_VALUES.completed) {
      return {
        completed: true,
        channelsDone: numberField(progress, IMPORT_FIELDS.channelsDone),
        channelsTotal: numberField(progress, IMPORT_FIELDS.channelsTotal),
        messagesImported: numberField(progress, IMPORT_FIELDS.messagesImported),
        filesCopied: numberField(progress, IMPORT_FIELDS.filesCopied),
        filesSkipped: numberField(progress, IMPORT_FIELDS.filesSkipped),
      };
    }

    assertArchivePrefix(archivePrefix, organizationId);
    const plan = await rebuildPlan(organizationId, archivePrefix);
    const startChannelIndex = numberField(
      progress,
      IMPORT_FIELDS.nextChannelIndex,
    );
    const messagesImportedSoFar = numberField(
      progress,
      IMPORT_FIELDS.messagesImported,
    );
    const filesCopiedSoFar = numberField(progress, IMPORT_FIELDS.filesCopied);
    const filesSkippedSoFar = numberField(progress, IMPORT_FIELDS.filesSkipped);

    try {
      const result = await executeImportJob({
        organizationId,
        importId,
        archivePrefix,
        bucketName: getStorage().bucket().name,
        plan,
        startChannelIndex,
        messagesImportedSoFar,
        filesCopiedSoFar,
        filesSkippedSoFar,
      });
      return result;
    } catch (error) {
      const message =
        error instanceof HttpsError
          ? error.message
          : MIGRATION_ERRORS.dailyFileUnreadable;
      await markImportFailed({
        organizationId,
        importId,
        error: message,
        channelsDone: startChannelIndex,
        channelsTotal: plan.channels.length,
        messagesImported: messagesImportedSoFar,
        filesCopied: filesCopiedSoFar,
        filesSkipped: filesSkippedSoFar,
        nextChannelIndex: startChannelIndex,
      });
      throw error;
    }
  },
);
