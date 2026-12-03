/**
 * Writing the members and channels an import needs before any message lands.
 *
 * Structure is written first because a message record referencing a channel that does not
 * exist, or an author with no member record, renders as an orphan. Doing this in one
 * multi-location update means an import either has its scaffolding or it does not, rather
 * than half of it.
 */

import { getDatabase } from 'firebase-admin/database';

import { CHANNEL_FIELDS, MEMBER_FIELDS } from '../constants/field-keys';
import { DbPaths } from '../constants/paths';
import { ROLE_VALUES } from '../constants/wire-values';
import type { ChannelPlan, ImportPlan } from './plan';

/** Builds the member record for a placeholder standing in for a Slack account. */
function placeholderMemberRecord(
  displayName: string,
  now: number,
): Record<string, unknown> {
  return {
    [MEMBER_FIELDS.role]: ROLE_VALUES.member,
    [MEMBER_FIELDS.joinedAt]: now,
    // Written deactivated. A placeholder must exist for a client to resolve an author's
    // name, but it must not be able to sign in or count towards a seat, and
    // `deactivated` already means exactly that everywhere else in the system.
    [MEMBER_FIELDS.deactivated]: true,
    [MEMBER_FIELDS.displayName]: displayName,
  };
}

/** Builds the channel record for one planned channel. */
function channelRecord(channel: ChannelPlan): Record<string, unknown> {
  const record: Record<string, unknown> = {
    [CHANNEL_FIELDS.kind]: channel.kind,
    [CHANNEL_FIELDS.name]: channel.name,
    [CHANNEL_FIELDS.createdAt]: channel.createdAt,
    [CHANNEL_FIELDS.archived]: channel.archived,
    // The provenance marker. Written only here, through the Admin SDK, and rejected from
    // clients by the rules, because it is what a re-run matches on.
    [CHANNEL_FIELDS.slackChannelId]: channel.slackId,
  };

  if (channel.topic !== undefined) {
    record[CHANNEL_FIELDS.topic] = channel.topic;
  }
  if (channel.purpose !== undefined) {
    record[CHANNEL_FIELDS.purpose] = channel.purpose;
  }
  if (channel.memberIds.length > 0) {
    record[CHANNEL_FIELDS.memberIds] = Object.fromEntries(
      channel.memberIds.map((userId) => [userId, true]),
    );
  }
  return record;
}

/**
 * Writes placeholder members and channel records for [plan].
 *
 * Safe to re-run. Every path is written with a fixed key derived from the plan, so a
 * second execution overwrites the same records rather than adding to them.
 */
export async function writeStructure(plan: ImportPlan): Promise<void> {
  const updates: Record<string, unknown> = {};
  const now = Date.now();

  for (const user of plan.users) {
    if (!user.isPlaceholder) continue;
    updates[DbPaths.member(plan.organizationId, user.nochatId)] =
      placeholderMemberRecord(user.displayName, now);
  }

  for (const channel of plan.channels) {
    updates[DbPaths.channel(plan.organizationId, channel.nochatId)] =
      channelRecord(channel);
  }

  if (Object.keys(updates).length === 0) return;
  await getDatabase().ref().update(updates);
}
