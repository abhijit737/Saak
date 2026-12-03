/**
 * Expires presence nodes whose heartbeat is older than {@link PRESENCE_TIMINGS}.
 *
 * Clients write `{s, hb}` on a timer. Windows has no `onDisconnect`, so without
 * this job a closed laptop stays "active" until somebody happens to read the
 * node and the client filters it. The sweeper deletes the stale row so the
 * stored view matches what the client already treats as offline.
 */

import { getDatabase } from 'firebase-admin/database';
import { logger } from 'firebase-functions/v2';
import { onSchedule } from 'firebase-functions/v2/scheduler';

import { PRESENCE_FIELDS } from '../constants/field-keys';
import { PRESENCE_TIMINGS, RUNTIME } from '../constants/limits';
import { DbPaths } from '../constants/paths';

export const sweepStalePresence = onSchedule(
  {
    schedule: PRESENCE_TIMINGS.sweepSchedule,
    region: RUNTIME.region,
    timeoutSeconds: RUNTIME.defaultTimeoutSeconds,
  },
  async () => {
    const database = getDatabase();
    const orgsSnapshot = await database.ref(DbPaths.organizations).get();
    if (!orgsSnapshot.exists()) return;

    const cutoff = Date.now() - PRESENCE_TIMINGS.expiryMillis;
    const organizations = orgsSnapshot.val() as Record<string, unknown>;
    let removed = 0;

    for (const organizationId of Object.keys(organizations)) {
      const presenceSnapshot = await database
        .ref(DbPaths.presence(organizationId))
        .get();
      if (!presenceSnapshot.exists()) continue;

      const presence = presenceSnapshot.val() as Record<string, unknown>;
      const updates: Record<string, null> = {};
      for (const [userId, record] of Object.entries(presence)) {
        if (record === null || typeof record !== 'object') {
          updates[userId] = null;
          continue;
        }
        const heartbeat = (record as Record<string, unknown>)[
          PRESENCE_FIELDS.heartbeatAt
        ];
        if (typeof heartbeat !== 'number' || heartbeat < cutoff) {
          updates[userId] = null;
        }
      }
      if (Object.keys(updates).length === 0) continue;
      await presenceSnapshot.ref.update(updates);
      removed += Object.keys(updates).length;
    }

    if (removed > 0) {
      logger.info('Swept stale presence', { removed });
    }
  },
);
