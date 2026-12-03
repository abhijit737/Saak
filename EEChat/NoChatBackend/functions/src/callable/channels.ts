/**
 * Channel administration that cannot live in the security rules.
 *
 * Clients may create a channel. They may not update one: an archived flag
 * written from a device would let anybody freeze a conversation. Archive and
 * unarchive therefore go through this Function, which checks
 * {@link Permission} `archiveChannel` and writes via the Admin SDK.
 */

import { getDatabase } from 'firebase-admin/database';
import { HttpsError, onCall } from 'firebase-functions/v2/https';

import { resolveAuthority } from '../authz/authority';
import { writeAuditEntry } from '../authz/audit';
import {
  requireBoolean,
  requireCaller,
  requireObject,
  requirePermission,
  requireString,
} from '../authz/guards';
import { CHANNEL_FIELDS } from '../constants/field-keys';
import { REQUEST_LIMITS } from '../constants/limits';
import { ERROR_MESSAGES } from '../constants/patterns';
import { DbPaths } from '../constants/paths';
import { CALLABLE_OPTIONS, readOrganizationId } from './shared';

const FIELD_CHANNEL_ID = 'channelId';
const FIELD_ARCHIVED = 'archived';

export const archiveChannel = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);
  const organizationId = readOrganizationId(data);
  const channelId = requireString(data, FIELD_CHANNEL_ID, {
    maxLength: REQUEST_LIMITS.maxIdLength,
  });
  const archived = requireBoolean(data, FIELD_ARCHIVED);

  const authority = await resolveAuthority(caller, organizationId);
  requirePermission(authority, 'archiveChannel');

  const reference = getDatabase().ref(DbPaths.channel(organizationId, channelId));
  const snapshot = await reference.get();
  if (!snapshot.exists()) {
    throw new HttpsError('not-found', ERROR_MESSAGES.notFound);
  }

  await reference.child(CHANNEL_FIELDS.archived).set(archived);

  await writeAuditEntry({
    organizationId,
    action: 'channel.archived',
    actorUserId: authority.userId,
    targetId: channelId,
    detail: { archived },
  });

  return { channelId, archived };
});
