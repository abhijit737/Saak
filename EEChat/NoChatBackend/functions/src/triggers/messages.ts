/**
 * Side effects of a message write: search index and push notifications.
 *
 * Both belong on the write rather than on a polling job. The index must update
 * in the same minute a message is sent or search looks broken; a push after a
 * delay is worse than no push.
 */

import { getDatabase } from 'firebase-admin/database';
import { getFirestore } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';
import { logger } from 'firebase-functions/v2';
import { onValueWritten } from 'firebase-functions/v2/database';

import {
  CHANNEL_FIELDS,
  FCM_TOKEN_FIELDS,
  MEMBER_FIELDS,
  MESSAGE_FIELDS,
  SEARCH_MESSAGE_FIELDS,
} from '../constants/field-keys';
import { FCM_LIMITS, RUNTIME } from '../constants/limits';
import { DbPaths, FirestorePaths } from '../constants/paths';
import { CHANNEL_KIND_VALUES } from '../constants/wire-values';
import { hasBroadcastMention, mentionedUserIds } from '../notify/mentions';
import { tokenizeMessageBody } from '../search/tokenize';

export const onMessageWritten = onValueWritten(
  {
    ref: 'orgs/{organizationId}/messages/{channelId}/{messageId}',
    region: RUNTIME.region,
  },
  async (event) => {
    const organizationId = event.params.organizationId;
    const channelId = event.params.channelId;
    const messageId = event.params.messageId;
    if (
      typeof organizationId !== 'string' ||
      typeof channelId !== 'string' ||
      typeof messageId !== 'string'
    ) {
      return;
    }

    const after = event.data.after.val() as Record<string, unknown> | null;
    const created = !event.data.before.exists() && event.data.after.exists();

    await syncSearchIndex({
      organizationId,
      channelId,
      messageId,
      after,
    });

    if (created && after !== null) {
      await notifyRecipients({
        organizationId,
        channelId,
        messageId,
        message: after,
      });
    }
  },
);

async function syncSearchIndex(options: {
  organizationId: string;
  channelId: string;
  messageId: string;
  after: Record<string, unknown> | null;
}): Promise<void> {
  const document = getFirestore()
    .collection(FirestorePaths.organizations)
    .doc(options.organizationId)
    .collection(FirestorePaths.searchMessages)
    .doc(`${options.channelId}_${options.messageId}`);

  const after = options.after;
  if (after === null || typeof after[MESSAGE_FIELDS.deletedAt] === 'number') {
    await document.delete();
    return;
  }

  const body = after[MESSAGE_FIELDS.body];
  if (typeof body !== 'string' || body.length === 0) {
    await document.delete();
    return;
  }

  await document.set({
    [SEARCH_MESSAGE_FIELDS.channelId]: options.channelId,
    [SEARCH_MESSAGE_FIELDS.authorId]: after[MESSAGE_FIELDS.authorId],
    [SEARCH_MESSAGE_FIELDS.body]: body,
    [SEARCH_MESSAGE_FIELDS.createdAt]: after[MESSAGE_FIELDS.createdAt],
    [SEARCH_MESSAGE_FIELDS.tokens]: tokenizeMessageBody(body),
  });
}

async function notifyRecipients(options: {
  organizationId: string;
  channelId: string;
  messageId: string;
  message: Record<string, unknown>;
}): Promise<void> {
  const authorId = options.message[MESSAGE_FIELDS.authorId];
  const body = options.message[MESSAGE_FIELDS.body];
  if (typeof authorId !== 'string' || typeof body !== 'string') return;

  const channelSnapshot = await getDatabase()
    .ref(DbPaths.channel(options.organizationId, options.channelId))
    .get();
  if (!channelSnapshot.exists()) return;
  const channel = channelSnapshot.val() as Record<string, unknown>;
  const kind = channel[CHANNEL_FIELDS.kind];
  const memberMap =
    channel[CHANNEL_FIELDS.memberIds] !== null &&
    typeof channel[CHANNEL_FIELDS.memberIds] === 'object'
      ? (channel[CHANNEL_FIELDS.memberIds] as Record<string, unknown>)
      : {};

  const recipients = new Set<string>();
  for (const userId of mentionedUserIds(body)) {
    if (userId !== authorId) recipients.add(userId);
  }

  const isDirect =
    kind === CHANNEL_KIND_VALUES.direct ||
    kind === CHANNEL_KIND_VALUES.groupDirect;
  const isPrivate = kind === CHANNEL_KIND_VALUES.private;
  if (isDirect || (isPrivate && hasBroadcastMention(body))) {
    for (const userId of Object.keys(memberMap)) {
      if (userId !== authorId && memberMap[userId] === true) {
        recipients.add(userId);
      }
    }
  }

  if (recipients.size === 0) return;

  const tokens: string[] = [];
  for (const userId of recipients) {
    const member = await getDatabase()
      .ref(DbPaths.member(options.organizationId, userId))
      .get();
    if (!member.exists()) continue;
    const record = member.val() as Record<string, unknown>;
    if (record[MEMBER_FIELDS.deactivated] === true) continue;

    const tokenSnapshot = await getDatabase().ref(DbPaths.fcmTokens(userId)).get();
    if (!tokenSnapshot.exists()) continue;
    const stored = tokenSnapshot.val() as Record<string, unknown>;
    for (const entry of Object.values(stored)) {
      if (entry === null || typeof entry !== 'object') continue;
      const token = (entry as Record<string, unknown>)[FCM_TOKEN_FIELDS.token];
      if (typeof token === 'string' && token.length > 0) tokens.push(token);
    }
  }

  if (tokens.length === 0) return;

  const preview =
    body.length <= FCM_LIMITS.previewLength
      ? body
      : `${body.slice(0, FCM_LIMITS.previewLength)}…`;
  const channelName =
    typeof channel[CHANNEL_FIELDS.name] === 'string'
      ? (channel[CHANNEL_FIELDS.name] as string)
      : options.channelId;

  for (let index = 0; index < tokens.length; index += FCM_LIMITS.multicastBatchSize) {
    const batch = tokens.slice(index, index + FCM_LIMITS.multicastBatchSize);
    try {
      await getMessaging().sendEachForMulticast({
        tokens: batch,
        notification: {
          title: channelName,
          body: preview,
        },
        data: {
          organizationId: options.organizationId,
          channelId: options.channelId,
          messageId: options.messageId,
        },
      });
    } catch (error) {
      logger.warn('FCM send failed', {
        organizationId: options.organizationId,
        error: error instanceof Error ? error.message : 'unknown',
      });
    }
  }
}
