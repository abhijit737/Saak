/**
 * Huddles: join, leave, topic and recording.
 *
 * Media is LiveKit's job. These callables decide who may enter a room, mint
 * the token, and keep a Realtime Database record so everybody else in the
 * channel can see that a huddle is happening.
 */

import { getDatabase } from 'firebase-admin/database';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { logger } from 'firebase-functions/v2';

import { can, resolveAuthority } from '../authz/authority';
import { writeAuditEntry } from '../authz/audit';
import {
  requireCaller,
  requireObject,
  requirePermission,
  requireRecentMultiFactor,
  requireString,
} from '../authz/guards';
import { CHANNEL_FIELDS, HUDDLE_FIELDS } from '../constants/field-keys';
import { HUDDLE_LIMITS, REQUEST_LIMITS } from '../constants/limits';
import { ERROR_MESSAGES } from '../constants/patterns';
import { DbPaths } from '../constants/paths';
import { CHANNEL_KIND_VALUES } from '../constants/wire-values';
import { generateId } from '../util/ids';
import {
  huddleRoomName,
  liveKitUrl,
  mintHuddleToken,
  startRoomRecording,
  stopRoomRecording,
} from '../livekit/tokens';
import { CALLABLE_OPTIONS, readOrganizationId } from './shared';

/** Payload field naming the channel the huddle belongs to. */
const FIELD_CHANNEL_ID = 'channelId';

/** Payload field carrying an optional topic. */
const FIELD_TOPIC = 'topic';

/** Shown when LiveKit credentials have not been bound. */
const LIVEKIT_NOT_CONFIGURED =
  'Huddles are not configured on this project. Set NOCHAT_LIVEKIT_URL, ' +
  'NOCHAT_LIVEKIT_API_KEY and NOCHAT_LIVEKIT_API_SECRET.';

interface ChannelRecord {
  readonly [CHANNEL_FIELDS.kind]?: unknown;
  readonly [CHANNEL_FIELDS.memberIds]?: unknown;
  readonly [CHANNEL_FIELDS.archived]?: unknown;
}

interface HuddleRecord {
  readonly [HUDDLE_FIELDS.roomName]?: unknown;
  readonly [HUDDLE_FIELDS.startedBy]?: unknown;
  readonly [HUDDLE_FIELDS.startedAt]?: unknown;
  readonly [HUDDLE_FIELDS.topic]?: unknown;
  readonly [HUDDLE_FIELDS.participants]?: unknown;
  readonly [HUDDLE_FIELDS.recording]?: unknown;
  readonly [HUDDLE_FIELDS.recordingId]?: unknown;
  readonly [HUDDLE_FIELDS.egressId]?: unknown;
}

function readChannelId(data: Record<string, unknown>): string {
  const channelId = requireString(data, FIELD_CHANNEL_ID, {
    maxLength: REQUEST_LIMITS.maxIdLength,
  });
  return channelId;
}

/**
 * Confirms the caller may see the channel the huddle hangs from.
 *
 * Mirrors the security rules: a public channel is open to any member; a
 * private or direct channel requires an explicit member record.
 */
async function requireChannelAccess(
  organizationId: string,
  channelId: string,
  userId: string,
): Promise<ChannelRecord> {
  const snapshot = await getDatabase()
    .ref(DbPaths.channel(organizationId, channelId))
    .get();
  if (!snapshot.exists()) {
    throw new HttpsError('not-found', 'That channel does not exist.');
  }

  const channel = (snapshot.val() ?? {}) as ChannelRecord;
  const kind = channel[CHANNEL_FIELDS.kind];
  const isPublic = kind === CHANNEL_KIND_VALUES.public;
  const membersRaw = channel[CHANNEL_FIELDS.memberIds];
  const members =
    membersRaw !== undefined &&
    typeof membersRaw === 'object' &&
    membersRaw !== null
      ? (membersRaw as Record<string, unknown>)
      : {};

  if (!isPublic && members[userId] !== true) {
    throw new HttpsError('permission-denied', ERROR_MESSAGES.notAMember);
  }
  return channel;
}

/** Reads the huddle record, or an empty object when none is running. */
async function readHuddle(
  organizationId: string,
  channelId: string,
): Promise<HuddleRecord> {
  const snapshot = await getDatabase()
    .ref(DbPaths.huddle(organizationId, channelId))
    .get();
  return (snapshot.val() ?? {}) as HuddleRecord;
}

function participantIds(record: HuddleRecord): string[] {
  const raw = record[HUDDLE_FIELDS.participants];
  if (raw === undefined || typeof raw !== 'object' || raw === null) return [];
  return Object.keys(raw as Record<string, unknown>);
}

/**
 * Joins the huddle on a channel, creating it if nobody is in it yet.
 *
 * Returns LiveKit credentials. The client connects to LiveKit with those;
 * this Function never proxies media.
 */
export const joinHuddle = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);
  const organizationId = readOrganizationId(data);
  const channelId = readChannelId(data);

  const authority = await resolveAuthority(caller, organizationId);
  requirePermission(authority, 'startHuddle');
  await requireChannelAccess(organizationId, channelId, authority.userId);

  if (liveKitUrl() === null) {
    throw new HttpsError('failed-precondition', LIVEKIT_NOT_CONFIGURED);
  }

  const existing = await readHuddle(organizationId, channelId);
  const already = participantIds(existing);
  if (
    !already.includes(authority.userId) &&
    already.length >= HUDDLE_LIMITS.maxParticipants
  ) {
    throw new HttpsError(
      'resource-exhausted',
      `A huddle can have at most ${HUDDLE_LIMITS.maxParticipants} people.`,
    );
  }

  const roomName =
    typeof existing[HUDDLE_FIELDS.roomName] === 'string'
      ? (existing[HUDDLE_FIELDS.roomName] as string)
      : huddleRoomName(organizationId, channelId);
  const now = Date.now();
  const startedBy =
    typeof existing[HUDDLE_FIELDS.startedBy] === 'string'
      ? (existing[HUDDLE_FIELDS.startedBy] as string)
      : authority.userId;
  const startedAt =
    typeof existing[HUDDLE_FIELDS.startedAt] === 'number'
      ? (existing[HUDDLE_FIELDS.startedAt] as number)
      : now;

  const displayName =
    typeof caller.token.name === 'string' && caller.token.name.length > 0
      ? caller.token.name
      : authority.userId;

  const credentials = await mintHuddleToken({
    userId: authority.userId,
    displayName,
    roomName,
    canRecord: can(authority, 'startRecording'),
  });

  await getDatabase()
    .ref(DbPaths.huddle(organizationId, channelId))
    .update({
      [HUDDLE_FIELDS.roomName]: roomName,
      [HUDDLE_FIELDS.startedBy]: startedBy,
      [HUDDLE_FIELDS.startedAt]: startedAt,
      [`${HUDDLE_FIELDS.participants}/${authority.userId}`]: true,
    });

  logger.info('Huddle joined', {
    organizationId,
    channelId,
    actorUserId: authority.userId,
  });

  return {
    url: credentials.url,
    token: credentials.token,
    roomName: credentials.roomName,
    topic:
      typeof existing[HUDDLE_FIELDS.topic] === 'string'
        ? existing[HUDDLE_FIELDS.topic]
        : null,
    recording: existing[HUDDLE_FIELDS.recording] === true,
  };
});

/**
 * Leaves the huddle. The last person leaving clears the record so the channel
 * does not keep showing a huddle that nobody is in.
 */
export const leaveHuddle = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);
  const organizationId = readOrganizationId(data);
  const channelId = readChannelId(data);

  const authority = await resolveAuthority(caller, organizationId);
  await requireChannelAccess(organizationId, channelId, authority.userId);

  const existing = await readHuddle(organizationId, channelId);
  const remaining = participantIds(existing).filter(
    (id) => id !== authority.userId,
  );

  if (remaining.length === 0) {
    const egressId = existing[HUDDLE_FIELDS.egressId];
    if (typeof egressId === 'string' && egressId.length > 0) {
      try {
        await stopRoomRecording(egressId);
      } catch (error) {
        logger.warn('Failed to stop huddle egress on last leave', {
          organizationId,
          channelId,
          error: error instanceof Error ? error.message : String(error),
        });
      }
    }
    await getDatabase().ref(DbPaths.huddle(organizationId, channelId)).remove();
  } else {
    await getDatabase()
      .ref(DbPaths.huddleParticipant(organizationId, channelId, authority.userId))
      .remove();
  }

  return { left: true, remaining: remaining.length };
});

/** Sets the huddle topic. Any participant may do this. */
export const setHuddleTopic = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);
  const organizationId = readOrganizationId(data);
  const channelId = readChannelId(data);
  const topic = requireString(data, FIELD_TOPIC, {
    maxLength: HUDDLE_LIMITS.maxTopicLength,
  }).trim();

  const authority = await resolveAuthority(caller, organizationId);
  await requireChannelAccess(organizationId, channelId, authority.userId);

  const existing = await readHuddle(organizationId, channelId);
  if (!participantIds(existing).includes(authority.userId)) {
    throw new HttpsError(
      'failed-precondition',
      'Join the huddle before setting a topic.',
    );
  }

  await getDatabase()
    .ref(DbPaths.huddle(organizationId, channelId))
    .update({ [HUDDLE_FIELDS.topic]: topic });

  return { topic };
});

/**
 * Starts recording the huddle.
 *
 * Requires a recent second factor: turning a conversation into a stored file
 * is the action with legal consequences.
 */
export const startHuddleRecording = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);
  const organizationId = readOrganizationId(data);
  const channelId = readChannelId(data);

  const authority = await resolveAuthority(caller, organizationId);
  requirePermission(authority, 'startRecording');
  requireRecentMultiFactor(caller);
  await requireChannelAccess(organizationId, channelId, authority.userId);

  const existing = await readHuddle(organizationId, channelId);
  if (!participantIds(existing).includes(authority.userId)) {
    throw new HttpsError(
      'failed-precondition',
      'Join the huddle before starting a recording.',
    );
  }
  if (existing[HUDDLE_FIELDS.recording] === true) {
    return {
      recordingId: existing[HUDDLE_FIELDS.recordingId] ?? null,
      alreadyRecording: true,
    };
  }

  const roomName =
    typeof existing[HUDDLE_FIELDS.roomName] === 'string'
      ? (existing[HUDDLE_FIELDS.roomName] as string)
      : huddleRoomName(organizationId, channelId);
  const recordingId = generateId();
  const filePath = `orgs/${organizationId}/recordings/${recordingId}.mp4`;

  let egressId: string | null = null;
  try {
    egressId = await startRoomRecording(roomName, filePath);
  } catch (error) {
    logger.warn('LiveKit egress failed to start', {
      organizationId,
      channelId,
      error: error instanceof Error ? error.message : String(error),
    });
    throw new HttpsError(
      'failed-precondition',
      'Recording could not start. Confirm LiveKit Cloud egress is configured.',
    );
  }

  await getDatabase().ref().update({
    [DbPaths.huddle(organizationId, channelId) + `/${HUDDLE_FIELDS.recording}`]:
      true,
    [DbPaths.huddle(organizationId, channelId) + `/${HUDDLE_FIELDS.recordingId}`]:
      recordingId,
    [DbPaths.huddle(organizationId, channelId) + `/${HUDDLE_FIELDS.egressId}`]:
      egressId,
    [DbPaths.recording(organizationId, recordingId)]: {
      channelId,
      startedBy: authority.userId,
      startedAt: Date.now(),
      filePath,
      egressId,
    },
  });

  await writeAuditEntry({
    organizationId,
    action: 'recording.started',
    actorUserId: authority.userId,
    targetId: recordingId,
    detail: { channelId },
  });

  return { recordingId, egressId, alreadyRecording: false };
});

/** Stops a huddle recording. The starter or an admin may do this. */
export const stopHuddleRecording = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);
  const organizationId = readOrganizationId(data);
  const channelId = readChannelId(data);

  const authority = await resolveAuthority(caller, organizationId);
  await requireChannelAccess(organizationId, channelId, authority.userId);

  const existing = await readHuddle(organizationId, channelId);
  const startedBy = existing[HUDDLE_FIELDS.startedBy];
  const isStarter = startedBy === authority.userId;
  if (!isStarter) {
    requirePermission(authority, 'stopAnyRecording');
  }

  const egressId = existing[HUDDLE_FIELDS.egressId];
  if (typeof egressId === 'string' && egressId.length > 0) {
    try {
      await stopRoomRecording(egressId);
    } catch (error) {
      logger.warn('LiveKit egress failed to stop', {
        organizationId,
        channelId,
        error: error instanceof Error ? error.message : String(error),
      });
    }
  }

  await getDatabase()
    .ref(DbPaths.huddle(organizationId, channelId))
    .update({
      [HUDDLE_FIELDS.recording]: false,
      [HUDDLE_FIELDS.egressId]: null,
    });

  await writeAuditEntry({
    organizationId,
    action: 'recording.stopped',
    actorUserId: authority.userId,
    targetId:
      typeof existing[HUDDLE_FIELDS.recordingId] === 'string'
        ? (existing[HUDDLE_FIELDS.recordingId] as string)
        : channelId,
    detail: { channelId },
  });

  return { stopped: true };
});
