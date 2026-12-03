/**
 * Minting LiveKit access tokens and starting room-composite egress.
 *
 * The API secret never leaves this process. A client receives a short-lived
 * JWT scoped to one room; that is what keeps a leaked client build from
 * joining arbitrary huddles.
 */

import {
  AccessToken,
  EncodedFileOutput,
  EncodedFileType,
  EgressClient,
  type VideoGrant,
} from 'livekit-server-sdk';

import {
  CREDENTIAL_KEYS,
  optionalCredential,
  requireCredential,
} from '../connections/connections';
import { HUDDLE_LIMITS } from '../constants/limits';

/** LiveKit connection details a client needs to join a room. */
export interface LiveKitJoinCredentials {
  /** WebSocket URL of the LiveKit project. */
  readonly url: string;
  /** Short-lived JWT scoped to [roomName]. */
  readonly token: string;
  /** Room the token is valid for. */
  readonly roomName: string;
}

/** Builds a LiveKit room name that cannot collide across tenants. */
export function huddleRoomName(
  organizationId: string,
  channelId: string,
): string {
  return `h-${organizationId}-${channelId}`;
}

/** Reads the LiveKit URL, or null when huddles have not been configured. */
export function liveKitUrl(): string | null {
  return optionalCredential(CREDENTIAL_KEYS.livekitUrl);
}

/**
 * Mints a join token for one participant in one huddle.
 *
 * Identity is the nochat user id, not a display name. LiveKit logs identities,
 * and a real name in that field would become PII in their telemetry.
 */
export async function mintHuddleToken(options: {
  userId: string;
  displayName: string;
  roomName: string;
  canRecord: boolean;
}): Promise<LiveKitJoinCredentials> {
  const url = liveKitUrl();
  if (url === null) {
    throw new Error('LiveKit is not configured.');
  }

  const apiKey = requireCredential(CREDENTIAL_KEYS.livekitApiKey);
  const apiSecret = requireCredential(CREDENTIAL_KEYS.livekitApiSecret);

  const token = new AccessToken(apiKey, apiSecret, {
    identity: options.userId,
    name: options.displayName,
    ttl: HUDDLE_LIMITS.tokenTtlSeconds,
  });

  const grant: VideoGrant = {
    room: options.roomName,
    roomJoin: true,
    roomCreate: true,
    canPublish: true,
    canSubscribe: true,
    canPublishData: true,
    canUpdateOwnMetadata: true,
    roomRecord: options.canRecord,
  };
  token.addGrant(grant);

  return {
    url,
    token: await token.toJwt(),
    roomName: options.roomName,
  };
}

/**
 * Starts a room-composite recording, or returns null if egress is unavailable.
 *
 * LiveKit Cloud needs an output destination configured on the project. When
 * that is missing the huddle still runs; only the recording button fails.
 */
export async function startRoomRecording(
  roomName: string,
  filePath: string,
): Promise<string | null> {
  const url = liveKitUrl();
  if (url === null) return null;

  const apiKey = requireCredential(CREDENTIAL_KEYS.livekitApiKey);
  const apiSecret = requireCredential(CREDENTIAL_KEYS.livekitApiSecret);
  const egress = new EgressClient(url, apiKey, apiSecret);

  const output = new EncodedFileOutput({
    fileType: EncodedFileType.MP4,
    filepath: filePath,
  });

  const info = await egress.startRoomCompositeEgress(roomName, { file: output });
  return info.egressId ?? null;
}

/** Stops an egress started by {@link startRoomRecording}. */
export async function stopRoomRecording(egressId: string): Promise<void> {
  const url = liveKitUrl();
  if (url === null) return;

  const apiKey = requireCredential(CREDENTIAL_KEYS.livekitApiKey);
  const apiSecret = requireCredential(CREDENTIAL_KEYS.livekitApiSecret);
  const egress = new EgressClient(url, apiKey, apiSecret);
  await egress.stopEgress(egressId);
}
