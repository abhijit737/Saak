/**
 * Walking an unpacked Slack export and writing its messages.
 *
 * Planning and structure happen first, in a separate callable, so an admin can
 * see the preflight report before any history is touched. This module is the
 * part that makes previous chats appear: it reads each channel's daily JSON
 * files and writes them through {@link importChannelMessages}.
 *
 * Message ids are derived from Slack `ts`, so a timed-out invocation can be
 * resumed without duplicating history. Progress is written after every channel
 * so a client watching the job sees movement rather than a silent hang.
 */

import { getDatabase } from 'firebase-admin/database';
import { getFirestore } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions/v2';

import { IMPORT_FIELDS } from '../constants/field-keys';
import { MIGRATION_LIMITS, RUNTIME } from '../constants/limits';
import { DbPaths, FirestorePaths } from '../constants/paths';
import { IMPORT_STATUS_VALUES } from '../constants/wire-values';
import { importChannelMessages } from './message-writer';
import { readChannelMessages } from './archive-files';
import { createSlackAttachmentResolver } from './file-copy';
import type { ImportPlan } from './plan';

/** What one execution pass produced. */
export interface ImportExecutionResult {
  /** True when every remaining channel was imported in this pass. */
  readonly completed: boolean;
  /** Channels finished after this pass (includes ones finished earlier). */
  readonly channelsDone: number;
  /** Channels in the job overall. */
  readonly channelsTotal: number;
  /** Messages written across every pass so far. */
  readonly messagesImported: number;
  /** Slack files copied into our bucket across every pass so far. */
  readonly filesCopied: number;
  /** Slack files skipped (missing token, host, or download failure). */
  readonly filesSkipped: number;
}

/** Inputs to {@link executeImportJob}. */
export interface ImportExecutionOptions {
  /** The organization being imported into. */
  readonly organizationId: string;
  /** The job record to update. */
  readonly importId: string;
  /** Storage prefix of the unpacked archive. */
  readonly archivePrefix: string;
  /** Storage bucket holding the archive. */
  readonly bucketName: string;
  /** The resolved plan, including identifier maps. */
  readonly plan: ImportPlan;
  /**
   * Channel index to start from.
   *
   * Carried on the job record so a follow-up invocation does not re-walk
   * channels the previous one already finished.
   */
  readonly startChannelIndex: number;
  /** Messages already written by earlier passes. */
  readonly messagesImportedSoFar: number;
  /** Files already copied by earlier passes. */
  readonly filesCopiedSoFar: number;
  /** Files already skipped by earlier passes. */
  readonly filesSkippedSoFar: number;
}

/** Milliseconds reserved so the job record can be written before timeout. */
function executionDeadlineMillis(): number {
  return (
    Date.now() +
    (RUNTIME.migrationTimeoutSeconds - MIGRATION_LIMITS.executionSafetySeconds) *
      1000
  );
}

/** Writes live progress to the Realtime Database copy an admin can subscribe to. */
async function writeProgress(options: {
  organizationId: string;
  importId: string;
  channelsDone: number;
  channelsTotal: number;
  messagesImported: number;
  filesCopied: number;
  filesSkipped: number;
  nextChannelIndex: number;
  status: string;
  finishedAt?: number;
  error?: string;
}): Promise<void> {
  const { organizationId, importId } = options;
  const updates: Record<string, unknown> = {
    [IMPORT_FIELDS.status]: options.status,
    [IMPORT_FIELDS.channelsDone]: options.channelsDone,
    [IMPORT_FIELDS.channelsTotal]: options.channelsTotal,
    [IMPORT_FIELDS.messagesImported]: options.messagesImported,
    [IMPORT_FIELDS.filesCopied]: options.filesCopied,
    [IMPORT_FIELDS.filesSkipped]: options.filesSkipped,
    [IMPORT_FIELDS.nextChannelIndex]: options.nextChannelIndex,
  };
  if (options.finishedAt !== undefined) {
    updates[IMPORT_FIELDS.finishedAt] = options.finishedAt;
  }
  if (options.error !== undefined) {
    updates[IMPORT_FIELDS.error] = options.error;
  }

  await getDatabase()
    .ref(DbPaths.importJob(organizationId, importId))
    .update(updates);

  await getFirestore()
    .collection(FirestorePaths.organizations)
    .doc(organizationId)
    .collection(FirestorePaths.imports)
    .doc(importId)
    .update({
      status: options.status,
      channelsDone: options.channelsDone,
      messagesImported: options.messagesImported,
      filesCopied: options.filesCopied,
      filesSkipped: options.filesSkipped,
      nextChannelIndex: options.nextChannelIndex,
      ...(options.finishedAt === undefined
        ? {}
        : { finishedAt: options.finishedAt }),
      ...(options.error === undefined ? {} : { error: options.error }),
    });
}

/**
 * Imports remaining channels for a started job.
 *
 * Stops before the Function timeout when more channels remain, leaving the job
 * marked running so a follow-up invocation can continue. Stopping is better
 * than being killed mid-channel: the last completed index is already stored.
 */
export async function executeImportJob(
  options: ImportExecutionOptions,
): Promise<ImportExecutionResult> {
  const {
    organizationId,
    importId,
    archivePrefix,
    bucketName,
    plan,
    startChannelIndex,
  } = options;

  const deadline = executionDeadlineMillis();
  let messagesImported = options.messagesImportedSoFar;
  let filesCopied = options.filesCopiedSoFar;
  let filesSkipped = options.filesSkippedSoFar;
  let nextIndex = startChannelIndex;

  const attachmentPathResolver = createSlackAttachmentResolver({
    organizationId,
    importId,
    bucketName,
    archivePrefix,
    onCopied: () => {
      filesCopied += 1;
    },
    onSkipped: () => {
      filesSkipped += 1;
    },
  });

  for (let index = startChannelIndex; index < plan.channels.length; index += 1) {
    if (Date.now() >= deadline) {
      await writeProgress({
        organizationId,
        importId,
        channelsDone: index,
        channelsTotal: plan.channels.length,
        messagesImported,
        filesCopied,
        filesSkipped,
        nextChannelIndex: index,
        status: IMPORT_STATUS_VALUES.running,
      });
      logger.info('Slack import pausing before timeout', {
        organizationId,
        importId,
        nextChannelIndex: index,
        channelsTotal: plan.channels.length,
      });
      return {
        completed: false,
        channelsDone: index,
        channelsTotal: plan.channels.length,
        messagesImported,
        filesCopied,
        filesSkipped,
      };
    }

    const channel = plan.channels[index];
    if (channel === undefined) continue;

    const messages = await readChannelMessages(
      bucketName,
      archivePrefix,
      channel,
    );
    const result = await importChannelMessages({
      plan,
      channel,
      messages,
      attachmentPathResolver,
    });
    messagesImported += result.imported;
    nextIndex = index + 1;

    await writeProgress({
      organizationId,
      importId,
      channelsDone: nextIndex,
      channelsTotal: plan.channels.length,
      messagesImported,
      filesCopied,
      filesSkipped,
      nextChannelIndex: nextIndex,
      status: IMPORT_STATUS_VALUES.running,
    });
  }

  const now = Date.now();
  await writeProgress({
    organizationId,
    importId,
    channelsDone: plan.channels.length,
    channelsTotal: plan.channels.length,
    messagesImported,
    filesCopied,
    filesSkipped,
    nextChannelIndex: plan.channels.length,
    status: IMPORT_STATUS_VALUES.completed,
    finishedAt: now,
  });

  logger.info('Slack import completed', {
    organizationId,
    importId,
    channelsTotal: plan.channels.length,
    messagesImported,
    filesCopied,
    filesSkipped,
  });

  return {
    completed: true,
    channelsDone: plan.channels.length,
    channelsTotal: plan.channels.length,
    messagesImported,
    filesCopied,
    filesSkipped,
  };
}

/**
 * Records a failure on the job without throwing away channels already written.
 *
 * History already imported stays; a retry overwrites the same rows. The error
 * is what an admin sees, so it must not quote file contents or internal paths.
 */
export async function markImportFailed(options: {
  organizationId: string;
  importId: string;
  error: string;
  channelsDone: number;
  channelsTotal: number;
  messagesImported: number;
  nextChannelIndex: number;
  filesCopied?: number;
  filesSkipped?: number;
}): Promise<void> {
  await writeProgress({
    organizationId: options.organizationId,
    importId: options.importId,
    channelsDone: options.channelsDone,
    channelsTotal: options.channelsTotal,
    messagesImported: options.messagesImported,
    filesCopied: options.filesCopied ?? 0,
    filesSkipped: options.filesSkipped ?? 0,
    nextChannelIndex: options.nextChannelIndex,
    status: IMPORT_STATUS_VALUES.failed,
    finishedAt: Date.now(),
    error: options.error,
  });
}
