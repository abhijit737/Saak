/**
 * Mirroring membership from the Realtime Database into Firestore.
 *
 * The mirror exists for one reason: Cloud Storage security rules can read Firestore
 * but cannot read the Realtime Database, and attachment access has to be gated on
 * organization membership. Without the mirror, either every attachment would be
 * readable by any signed-in user, or every download would have to go through a
 * Function.
 *
 * The Realtime Database copy stays authoritative. This copy is written only here and
 * read only by rules, so there is exactly one direction of flow and one writer.
 */

import { getFirestore } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions/v2';

import { FirestorePaths } from '../constants/paths';
import type { Role } from '../authz/permissions';

/** The fields the Storage and Firestore rules read from a mirrored record. */
export interface MirroredMembership {
  /** The member's role, for rules that distinguish an admin. */
  readonly role: Role;
  /** Whether the membership is revoked, checked on every rule evaluation. */
  readonly deactivated: boolean;
}

/**
 * Writes, updates or removes the Firestore mirror of one membership.
 *
 * @param record `null` to delete the mirrored document, for a membership that never
 *   should have existed. An ordinary departure passes `deactivated: true` instead, so
 *   that the record survives and old attachments keep resolving to a named person.
 *
 * Failures are logged and swallowed rather than propagated. The Realtime Database
 * write has already committed by the time this runs, and throwing here would report
 * failure for an operation that actually succeeded, prompting a retry that duplicates
 * the audit entry. A stale mirror is self-correcting on the next change; a caller who
 * believes a completed removal failed is not.
 */
export async function mirrorMembership(
  organizationId: string,
  userId: string,
  record: MirroredMembership | null,
): Promise<void> {
  const document = getFirestore()
    .collection(FirestorePaths.organizations)
    .doc(organizationId)
    .collection(FirestorePaths.members)
    .doc(userId);

  try {
    if (record === null) {
      await document.delete();
      return;
    }
    await document.set(
      {
        role: record.role,
        deactivated: record.deactivated,
        updatedAt: Date.now(),
      },
      { merge: true },
    );
  } catch (error) {
    logger.error('Failed to mirror membership to Firestore', {
      organizationId,
      userId,
      error: error instanceof Error ? error.message : 'unknown',
    });
  }
}
