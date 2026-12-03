/**
 * Converting Slack messages into nochat records and writing them.
 *
 * Three properties matter more than the parsing:
 *
 * Idempotency. Message ids come from Slack's `ts`, which is unique per message, so
 * re-running an import that died halfway overwrites the same rows rather than duplicating
 * history. Imports of tens of thousands of messages do fail halfway, and duplicated
 * history is unrecoverable without manual surgery.
 *
 * Attribution. Every author resolves to something, falling back to a placeholder, so no
 * message is dropped for want of a matching account.
 *
 * Ordering. Ids encode the original timestamp, so imported messages interleave correctly
 * with anything written natively afterwards, with no re-sorting.
 */

import { getDatabase } from 'firebase-admin/database';
import { logger } from 'firebase-functions/v2';

import { ATTACHMENT_FIELDS, MESSAGE_FIELDS } from '../constants/field-keys';
import { MIGRATION_LIMITS } from '../constants/limits';
import { PATTERNS } from '../constants/patterns';
import { DbPaths } from '../constants/paths';
import {
  IMPORT_SOURCE_VALUES,
  slackPlaceholderId,
} from '../constants/wire-values';
import { messageIdFromSlackTs } from '../util/ids';
import { translateSlackText, type IdMaps } from './mrkdwn';
import type { ChannelPlan, ImportPlan } from './plan';
import { isSystemSubtype, type SlackFile, type SlackMessage } from './types';

/** Milliseconds per second, for converting Slack's second-based timestamps. */
const MILLIS_PER_SECOND = 1000;

/** Name used for an attachment whose export record carries none. */
const FALLBACK_FILE_NAME = 'file';

/** Resolves a Slack file to a path in our own bucket, or null if it could not be copied. */
export type AttachmentPathResolver = (file: SlackFile) => Promise<string | null>;

/** What one channel's import produced. */
export interface MessageImportResult {
  /** Messages written. */
  readonly imported: number;

  /** Messages skipped for want of a timestamp or an author. */
  readonly skipped: number;

  /** How many of the written messages were thread replies. */
  readonly threadReplies: number;
}

/** Inputs to {@link importChannelMessages}. */
export interface ChannelImportOptions {
  /** The plan this channel belongs to, carrying the identifier maps. */
  readonly plan: ImportPlan;

  /** The channel being imported. */
  readonly channel: ChannelPlan;

  /** The channel's messages, in export order. */
  readonly messages: readonly SlackMessage[];

  /**
   * Copies a Slack file into our storage, or returns null if it cannot be copied.
   *
   * Injected rather than performed here, because copying bytes out of Slack is slow, fails
   * independently of the message import, and belongs in a job with a long timeout. Passing
   * it in also keeps this function testable with no network access.
   */
  readonly attachmentPathResolver?: AttachmentPathResolver;
}

/** Converts a Slack `ts` to milliseconds since epoch. */
function millisFromSlackTs(slackTs: string): number {
  return Math.round(Number.parseFloat(slackTs) * MILLIS_PER_SECOND);
}

/** Maps a Slack user id to a nochat id, falling back to a placeholder. */
function resolveAuthorId(slackUserId: string, maps: IdMaps): string {
  return maps.users.get(slackUserId) ?? slackPlaceholderId(slackUserId);
}

/**
 * Converts Slack reactions into the nochat representation.
 *
 * Returns undefined when there is nothing to write, so the caller can omit the field
 * rather than storing an empty object on every message.
 *
 * Emoji names are validated against the same pattern the security rules apply. An emoji
 * name is a database key, so an unvalidated one could contain path characters, and a
 * custom emoji from the source workspace is exactly where a surprising name comes from.
 */
function buildReactions(
  message: SlackMessage,
  maps: IdMaps,
): Record<string, Record<string, true>> | undefined {
  if (message.reactions === undefined || message.reactions.length === 0) {
    return undefined;
  }

  const reactions: Record<string, Record<string, true>> = {};
  for (const reaction of message.reactions) {
    const name = reaction.name;
    if (name === undefined || !PATTERNS.emojiShortname.test(name)) continue;

    const reactors: Record<string, true> = {};
    for (const slackReactorId of reaction.users ?? []) {
      reactors[resolveAuthorId(slackReactorId, maps)] = true;
    }
    if (Object.keys(reactors).length > 0) reactions[name] = reactors;
  }

  return Object.keys(reactions).length > 0 ? reactions : undefined;
}

/**
 * Copies a message's files and returns their attachment records.
 *
 * A file that cannot be copied is skipped rather than failing the message. Losing the
 * text of a message because one attachment had been deleted in Slack would be the worse
 * outcome, and it is a common one in an old export.
 */
async function buildAttachments(
  message: SlackMessage,
  resolver: AttachmentPathResolver,
): Promise<Record<string, unknown>[]> {
  const attachments: Record<string, unknown>[] = [];

  for (const file of message.files ?? []) {
    const fileId = file.id;
    if (fileId === undefined) continue;

    const fileName = file.name ?? file.title ?? FALLBACK_FILE_NAME;
    const storagePath = await resolver(file);
    if (storagePath === null) continue;

    attachments.push({
      [ATTACHMENT_FIELDS.id]: fileId,
      [ATTACHMENT_FIELDS.name]: fileName,
      [ATTACHMENT_FIELDS.storagePath]: storagePath,
      ...(file.mimetype === undefined
        ? {}
        : { [ATTACHMENT_FIELDS.mimeType]: file.mimetype }),
      ...(file.size === undefined
        ? {}
        : { [ATTACHMENT_FIELDS.sizeBytes]: file.size }),
    });
  }

  return attachments;
}

/** A converted message, ready to write. */
interface ConvertedMessage {
  /** The derived nochat message id. */
  readonly messageId: string;

  /** The record to write. */
  readonly record: Record<string, unknown>;

  /** The thread root this message replies to, if any. */
  readonly threadRootId: string | null;
}

/**
 * Adds the fields that are present on only some messages.
 *
 * Returns the thread root, if this message is a reply, so the caller can accumulate reply
 * counts without re-inspecting the record it just built.
 */
function addOptionalFields(
  record: Record<string, unknown>,
  message: SlackMessage,
  slackTs: string,
): string | null {
  // `thread_ts` is present on a thread's parent too, where it equals `ts`. Treating its
  // presence as proof of being a reply would reparent every thread root to itself and
  // collapse the thread.
  let threadRootId: string | null = null;
  if (message.thread_ts !== undefined && message.thread_ts !== slackTs) {
    threadRootId = messageIdFromSlackTs(message.thread_ts);
    record[MESSAGE_FIELDS.threadRootId] = threadRootId;
  }

  if (message.edited?.ts !== undefined) {
    record[MESSAGE_FIELDS.editedAt] = millisFromSlackTs(message.edited.ts);
  }
  if (isSystemSubtype(message.subtype)) {
    record[MESSAGE_FIELDS.systemEvent] = message.subtype;
  }

  return threadRootId;
}

/**
 * Converts one Slack message, or returns null if it cannot be converted.
 *
 * Null is returned for a message with no timestamp or no author. Neither is recoverable:
 * without a timestamp there is no id to write it under, and without an author there is
 * nothing to attribute it to.
 */
async function convertMessage(
  message: SlackMessage,
  plan: ImportPlan,
  resolver: AttachmentPathResolver | undefined,
): Promise<ConvertedMessage | null> {
  const slackTs = message.ts;
  if (slackTs === undefined || slackTs.length === 0) return null;

  const authorSlackId = message.user ?? message.bot_id;
  if (authorSlackId === undefined || authorSlackId.length === 0) return null;

  const record: Record<string, unknown> = {
    [MESSAGE_FIELDS.authorId]: resolveAuthorId(authorSlackId, plan.maps),
    [MESSAGE_FIELDS.body]: translateSlackText(message.text ?? '', plan.maps),
    [MESSAGE_FIELDS.createdAt]: millisFromSlackTs(slackTs),
    [MESSAGE_FIELDS.importedFrom]: IMPORT_SOURCE_VALUES.slack,
  };

  const threadRootId = addOptionalFields(record, message, slackTs);

  const reactions = buildReactions(message, plan.maps);
  if (reactions !== undefined) {
    record[MESSAGE_FIELDS.reactions] = reactions;
  }

  if (resolver !== undefined && message.files !== undefined) {
    const attachments = await buildAttachments(message, resolver);
    if (attachments.length > 0) {
      record[MESSAGE_FIELDS.attachments] = attachments;
    }
  }

  return { messageId: messageIdFromSlackTs(slackTs), record, threadRootId };
}

/**
 * Writes accumulated reply counts onto the thread roots that actually exist.
 *
 * Counts are written once at the end rather than incremented per reply, which would be a
 * write per reply on top of the reply itself and roughly double the cost of importing a
 * threaded channel.
 *
 * Roots are checked for existence first. A reply whose parent is missing from the archive
 * would otherwise create a record holding nothing but a reply count, which fails the
 * message shape validation the moment a client reads the channel.
 */
async function writeReplyCounts(
  organizationId: string,
  channelId: string,
  replyCounts: ReadonlyMap<string, number>,
): Promise<void> {
  if (replyCounts.size === 0) return;

  const database = getDatabase();
  const rootIds = [...replyCounts.keys()];

  const presence = await Promise.all(
    rootIds.map(async (rootId) => {
      const path = DbPaths.message(organizationId, channelId, rootId);
      const snapshot = await database
        .ref(`${path}/${MESSAGE_FIELDS.authorId}`)
        .get();
      return snapshot.exists() ? rootId : null;
    }),
  );

  const updates: Record<string, number> = {};
  for (const rootId of presence) {
    if (rootId === null) continue;
    const count = replyCounts.get(rootId);
    if (count === undefined) continue;
    const path = DbPaths.message(organizationId, channelId, rootId);
    updates[`${path}/${MESSAGE_FIELDS.replyCount}`] = count;
  }

  if (Object.keys(updates).length > 0) {
    await database.ref().update(updates);
  }
}

/** Converts one channel's messages and writes them. */
export async function importChannelMessages(
  options: ChannelImportOptions,
): Promise<MessageImportResult> {
  const { plan, channel, messages, attachmentPathResolver } = options;
  const database = getDatabase();
  const replyCounts = new Map<string, number>();

  let batch: Record<string, unknown> = {};
  let batchCount = 0;
  let imported = 0;
  let skipped = 0;
  let threadReplies = 0;

  const flush = async (): Promise<void> => {
    if (batchCount === 0) return;
    await database.ref().update(batch);
    batch = {};
    batchCount = 0;
  };

  for (const message of messages) {
    const converted = await convertMessage(
      message,
      plan,
      attachmentPathResolver,
    );
    if (converted === null) {
      skipped += 1;
      continue;
    }

    if (converted.threadRootId !== null) {
      replyCounts.set(
        converted.threadRootId,
        (replyCounts.get(converted.threadRootId) ?? 0) + 1,
      );
      threadReplies += 1;
    }

    batch[
      DbPaths.message(plan.organizationId, channel.nochatId, converted.messageId)
    ] = converted.record;
    batchCount += 1;
    imported += 1;

    if (batchCount >= MIGRATION_LIMITS.messageBatchSize) await flush();
  }

  await flush();
  await writeReplyCounts(plan.organizationId, channel.nochatId, replyCounts);

  logger.info('Imported Slack channel', {
    organizationId: plan.organizationId,
    channelId: channel.nochatId,
    slackChannelId: channel.slackId,
    imported,
    skipped,
    threadReplies,
  });

  return { imported, skipped, threadReplies };
}
