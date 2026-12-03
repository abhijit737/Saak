/**
 * Workspace message search against the Firestore index.
 *
 * Clients used to scan the last page of each channel. That misses history and
 * downloads bodies the caller is not allowed to see if a private channel id is
 * guessed. This callable reads the index, then drops any hit whose channel the
 * caller cannot read.
 */

import { getDatabase } from 'firebase-admin/database';
import { getFirestore } from 'firebase-admin/firestore';
import { onCall } from 'firebase-functions/v2/https';

import { resolveAuthority } from '../authz/authority';
import {
  requireCaller,
  requireObject,
  requirePermission,
  requireString,
} from '../authz/guards';
import { CALLABLE_FIELDS } from '../constants/callable-names';
import {
  CHANNEL_FIELDS,
  SEARCH_MESSAGE_FIELDS,
} from '../constants/field-keys';
import { REQUEST_LIMITS, SEARCH_LIMITS } from '../constants/limits';
import { DbPaths, FirestorePaths } from '../constants/paths';
import { CHANNEL_KIND_VALUES } from '../constants/wire-values';
import { tokenizeMessageBody } from '../search/tokenize';
import { CALLABLE_OPTIONS, readOrganizationId } from './shared';

const FIELD_QUERY = 'query';
const FIELD_CHANNEL_ID = 'channelId';

export const searchMessages = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);
  const organizationId = readOrganizationId(data);
  const query = requireString(data, FIELD_QUERY, {
    maxLength: SEARCH_LIMITS.maxQueryLength,
  }).trim();
  const channelIdRaw = data[FIELD_CHANNEL_ID];
  const channelId =
    typeof channelIdRaw === 'string' && channelIdRaw.length > 0
      ? requireString(data, FIELD_CHANNEL_ID, {
          maxLength: REQUEST_LIMITS.maxIdLength,
        })
      : null;

  const authority = await resolveAuthority(caller, organizationId);
  requirePermission(authority, 'readMessages');

  const tokens = tokenizeMessageBody(query);
  if (tokens.length === 0) {
    return { [CALLABLE_FIELDS.hits]: [] };
  }

  let indexQuery = getFirestore()
    .collection(FirestorePaths.organizations)
    .doc(organizationId)
    .collection(FirestorePaths.searchMessages)
    .where(SEARCH_MESSAGE_FIELDS.tokens, 'array-contains', tokens[0]);

  if (channelId !== null) {
    indexQuery = indexQuery.where(SEARCH_MESSAGE_FIELDS.channelId, '==', channelId);
  }

  const snapshot = await indexQuery.limit(SEARCH_LIMITS.maxResults * 2).get();
  const needle = query.toLowerCase();
  const channelCache = new Map<string, boolean>();
  const hits: Record<string, unknown>[] = [];

  for (const document of snapshot.docs) {
    const record = document.data();
    const body = record[SEARCH_MESSAGE_FIELDS.body];
    const hitChannelId = record[SEARCH_MESSAGE_FIELDS.channelId];
    if (typeof body !== 'string' || typeof hitChannelId !== 'string') continue;
    if (!body.toLowerCase().includes(needle)) continue;

    const readable = await canReadChannel(
      organizationId,
      authority.userId,
      hitChannelId,
      channelCache,
    );
    if (!readable) continue;

    hits.push({
      [CALLABLE_FIELDS.messageId]: document.id.includes('_')
        ? document.id.slice(document.id.indexOf('_') + 1)
        : document.id,
      [CALLABLE_FIELDS.channelId]: hitChannelId,
      [CALLABLE_FIELDS.authorId]: record[SEARCH_MESSAGE_FIELDS.authorId],
      [CALLABLE_FIELDS.body]: body,
      [CALLABLE_FIELDS.createdAt]: record[SEARCH_MESSAGE_FIELDS.createdAt],
    });
    if (hits.length >= SEARCH_LIMITS.maxResults) break;
  }

  return { [CALLABLE_FIELDS.hits]: hits };
});

async function canReadChannel(
  organizationId: string,
  userId: string,
  channelId: string,
  cache: Map<string, boolean>,
): Promise<boolean> {
  const cached = cache.get(channelId);
  if (cached !== undefined) return cached;

  const snapshot = await getDatabase()
    .ref(DbPaths.channel(organizationId, channelId))
    .get();
  if (!snapshot.exists()) {
    cache.set(channelId, false);
    return false;
  }
  const channel = snapshot.val() as Record<string, unknown>;
  const kind = channel[CHANNEL_FIELDS.kind];
  if (kind === CHANNEL_KIND_VALUES.public) {
    cache.set(channelId, true);
    return true;
  }
  const members = channel[CHANNEL_FIELDS.memberIds];
  const allowed =
    members !== null &&
    typeof members === 'object' &&
    (members as Record<string, unknown>)[userId] === true;
  cache.set(channelId, allowed);
  return allowed;
}
