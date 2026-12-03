/**
 * Reading daily message files out of an unpacked Slack export in Cloud Storage.
 *
 * Slack writes one JSON array per calendar day, in a folder named after the
 * channel (`general/2020-01-01.json`) or, for direct messages, the conversation
 * id. Other files sit in those folders too; only the date-named ones are history.
 */

import { getStorage } from 'firebase-admin/storage';
import { HttpsError } from 'firebase-functions/v2/https';
import { logger } from 'firebase-functions/v2';

import { MIGRATION_LIMITS } from '../constants/limits';
import { PATTERNS } from '../constants/patterns';
import { MIGRATION_ERRORS } from './messages';
import type { ChannelPlan } from './plan';
import type { SlackMessage } from './types';

/** Bytes per megabyte, for phrasing the size limit in an error message. */
const BYTES_PER_MEGABYTE = 1024 * 1024;

/**
 * Folder names Slack may have used for one conversation.
 *
 * Named channels use the channel name. Direct messages usually have no name
 * and use the Slack conversation id. Trying both is cheaper than failing an
 * import because a DM folder was looked up under the wrong key.
 */
export function archiveFolderCandidates(channel: ChannelPlan): string[] {
  const folders = [channel.name, channel.slackId];
  return [...new Set(folders.filter((folder) => folder.length > 0))];
}

/** Whether [fileName] is a Slack daily message file rather than other folder clutter. */
export function isSlackDailyFile(fileName: string): boolean {
  return PATTERNS.slackDailyFile.test(fileName);
}

/** The file name of a storage object path, without its prefix. */
function fileNameOf(objectPath: string): string {
  const segments = objectPath.split('/');
  return segments[segments.length - 1] ?? '';
}

/**
 * Lists daily message object paths for one channel.
 *
 * Sorted so a channel is imported in calendar order. Order does not affect
 * correctness (ids encode the original timestamp) but it does keep progress
 * logs readable.
 */
export async function listDailyFilePaths(
  bucketName: string,
  archivePrefix: string,
  folderNames: readonly string[],
): Promise<string[]> {
  const bucket = getStorage().bucket(bucketName);
  const paths = new Set<string>();

  for (const folder of folderNames) {
    const prefix = `${archivePrefix}/${folder}/`;
    const [files] = await bucket.getFiles({ prefix });
    for (const file of files) {
      if (isSlackDailyFile(fileNameOf(file.name))) {
        paths.add(file.name);
      }
    }
  }

  return [...paths].sort();
}

/**
 * Reads and parses one daily message file.
 *
 * Size is checked before download so an oversized day is refused rather than
 * discovered by an out-of-memory kill part way through reading it.
 */
export async function readDailyMessages(
  bucketName: string,
  objectPath: string,
): Promise<SlackMessage[]> {
  const file = getStorage().bucket(bucketName).file(objectPath);
  const [exists] = await file.exists();
  if (!exists) return [];

  const [metadata] = await file.getMetadata();
  const size = Number(metadata.size ?? 0);
  if (size > MIGRATION_LIMITS.maxDailyFileBytes) {
    const limitMegabytes = MIGRATION_LIMITS.maxDailyFileBytes / BYTES_PER_MEGABYTE;
    throw new HttpsError(
      'invalid-argument',
      `${MIGRATION_ERRORS.dailyFileTooLarge} (limit ${limitMegabytes} MB)`,
    );
  }

  const [contents] = await file.download();
  let parsed: unknown;
  try {
    parsed = JSON.parse(contents.toString('utf8'));
  } catch (error) {
    logger.warn('Malformed Slack daily file', {
      path: objectPath,
      error: error instanceof Error ? error.message : String(error),
    });
    throw new HttpsError(
      'invalid-argument',
      MIGRATION_ERRORS.dailyFileUnreadable,
    );
  }

  if (!Array.isArray(parsed)) {
    throw new HttpsError(
      'invalid-argument',
      MIGRATION_ERRORS.dailyFileUnreadable,
    );
  }

  return parsed as SlackMessage[];
}

/**
 * Loads every message Slack stored for one channel, in export order.
 *
 * An empty result is valid: a channel can exist in `channels.json` and still
 * have no dated files, which is common for channels created and immediately
 * archived.
 */
export async function readChannelMessages(
  bucketName: string,
  archivePrefix: string,
  channel: ChannelPlan,
): Promise<SlackMessage[]> {
  const paths = await listDailyFilePaths(
    bucketName,
    archivePrefix,
    archiveFolderCandidates(channel),
  );

  const days: SlackMessage[][] = [];
  for (const path of paths) {
    days.push(await readDailyMessages(bucketName, path));
  }
  return days.flat();
}
