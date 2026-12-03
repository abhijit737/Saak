/**
 * The audit trail.
 *
 * Every privileged action writes here. The log is readable only by organization admins
 * and writable by no client at all, which is the point: the actions worth auditing are
 * exactly the ones an attacker would want to erase, so a log a client can touch is not
 * evidence of anything.
 */

import { getDatabase } from 'firebase-admin/database';
import { logger } from 'firebase-functions/v2';

import { AUDIT_FIELDS } from '../constants/field-keys';
import { DbPaths } from '../constants/paths';

/**
 * Every auditable action.
 *
 * A closed union rather than a free string, so that a typo in an action name is a
 * compile error. An audit log where the same event is recorded under two spellings
 * cannot be queried, and the discovery usually happens during an incident.
 */
export const AUDIT_ACTIONS = [
  // Organization lifecycle.
  'org.created',
  'org.settings_changed',
  'org.suspended',
  'org.unsuspended',

  // Membership.
  'member.invited',
  'member.joined',
  'member.removed',
  'member.role_changed',
  'member.permission_granted',
  'member.permission_revoked',

  // Channels and messages.
  'channel.archived',
  'channel.members_changed',
  'message.deleted_by_admin',

  // Huddles and recording. Recorded in more detail than anything else here, because
  // these are the events a compliance review asks about.
  'recording.started',
  'recording.stopped',
  'recording.consent_recorded',
  'recording.downloaded',

  // Integrations and migration.
  'integration.installed',
  'integration.removed',
  'migration.started',
  'migration.completed',
  'migration.failed',
] as const;

/** An auditable action identifier. */
export type AuditAction = (typeof AUDIT_ACTIONS)[number];

/** Values permitted in an audit entry's detail object. */
export type AuditDetailValue = string | number | boolean | null;

/** One entry in the audit trail. */
export interface AuditEntry {
  /** The organization the action was performed in. */
  readonly organizationId: string;

  /** What was done. */
  readonly action: AuditAction;

  /** Who did it. */
  readonly actorUserId: string;

  /** The member, channel or message the action was performed on. */
  readonly targetId?: string;

  /**
   * Additional context.
   *
   * Must never contain message bodies, tokens or anything else sensitive. An audit log
   * is retained for years and read by more people than the data it describes, so it is
   * the wrong place for content even when the content would be convenient.
   */
  readonly detail?: Record<string, AuditDetailValue>;

  /** Ties this entry back to the request that produced it. */
  readonly correlationId?: string;
}

/**
 * Appends to the audit log.
 *
 * Failure to write is logged but never rethrown. For every action in
 * {@link AUDIT_ACTIONS} the user-visible operation has already succeeded by the time this
 * runs, so failing the request would tell the caller a completed change did not happen
 * and invite a retry that duplicates it. The structured error below is what alerting
 * watches, so a persistent logging outage surfaces rather than passing unnoticed.
 */
export async function writeAuditEntry(entry: AuditEntry): Promise<void> {
  try {
    // `push` rather than a generated id: audit keys are never referenced from anywhere
    // else, and push keys are already chronologically ordered, which is the only access
    // pattern this log has.
    const reference = getDatabase()
      .ref(DbPaths.audit(entry.organizationId))
      .push();

    await reference.set({
      [AUDIT_FIELDS.action]: entry.action,
      [AUDIT_FIELDS.actorUserId]: entry.actorUserId,
      [AUDIT_FIELDS.occurredAt]: Date.now(),
      ...(entry.targetId === undefined
        ? {}
        : { [AUDIT_FIELDS.targetId]: entry.targetId }),
      ...(entry.detail === undefined
        ? {}
        : { [AUDIT_FIELDS.detail]: entry.detail }),
      ...(entry.correlationId === undefined
        ? {}
        : { [AUDIT_FIELDS.correlationId]: entry.correlationId }),
    });
  } catch (error) {
    logger.error('Failed to write audit entry', {
      action: entry.action,
      organizationId: entry.organizationId,
      actorUserId: entry.actorUserId,
      correlationId: entry.correlationId,
      error: error instanceof Error ? error.message : String(error),
    });
  }
}
