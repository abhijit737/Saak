/**
 * Organization lifecycle: creation, invitation, joining, policy and suspension.
 */

import { getDatabase } from 'firebase-admin/database';
import { getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { logger } from 'firebase-functions/v2';

import { resolveAuthority, resolvePlatformAuthority } from '../authz/authority';
import { writeAuditEntry } from '../authz/audit';
import {
  optionalBoolean,
  optionalInteger,
  requireBoolean,
  requireCaller,
  requireObject,
  requirePermission,
  requireRecentMultiFactor,
  requireString,
} from '../authz/guards';
import { ASSIGNABLE_ROLES, isRole, type Role } from '../authz/permissions';
import {
  CHANNEL_FIELDS,
  MEMBER_FIELDS,
  ORG_FIELDS,
  PLATFORM_ORG_FIELDS,
  RECORDING_FIELDS,
} from '../constants/field-keys';
import {
  ORGANIZATION_LIMITS,
  RECORDING_LIMITS,
  REQUEST_LIMITS,
} from '../constants/limits';
import { ERROR_MESSAGES, PATTERNS } from '../constants/patterns';
import { DbPaths, FirestorePaths } from '../constants/paths';
import {
  CHANNEL_KIND_VALUES,
  CONSENT_MODE_VALUES,
  ROLE_VALUES,
  TOKEN_KEYS,
} from '../constants/wire-values';
import { generateId } from '../util/ids';
import { mirrorMembership } from '../util/membership-mirror';
import { mintInviteToken, verifyInviteToken } from '../util/invite-tokens';
import { sendInviteEmail } from '../mail/invite-email';
import { CALLABLE_OPTIONS, readOrganizationId } from './shared';

/** The billing plan a newly created organization starts on. */
const DEFAULT_PLAN = 'free';

/** The name of the channel every new organization is created with. */
const DEFAULT_CHANNEL_NAME = 'general';

/** Payload field naming the organization or invitation. */
const FIELD_NAME = 'name';

/** Payload field carrying the invited email address. */
const FIELD_EMAIL = 'email';

/** Payload field naming the role to grant. */
const FIELD_ROLE = 'role';

/** Payload field identifying an invitation. */
const FIELD_INVITE_ID = 'inviteId';

/** Payload field carrying the plaintext invitation token. */
const FIELD_TOKEN = 'token';

/** Payload field toggling whether recording is available. */
const FIELD_RECORDING_ENABLED = 'enabled';

/** Payload field selecting the consent mode. */
const FIELD_CONSENT_MODE = 'consentMode';

/** Payload field carrying the retention period in days. */
const FIELD_RETENTION_DAYS = 'retentionDays';

/** Payload field toggling recording of direct-message huddles. */
const FIELD_ALLOW_DM_HUDDLES = 'allowDirectMessageHuddles';

/** Payload field toggling suspension. */
const FIELD_SUSPENDED = 'suspended';

/** Payload field carrying the justification for a platform-level action. */
const FIELD_REASON = 'reason';

/** Longest invitation token accepted, generous enough for any encoding of 32 bytes. */
const MAX_TOKEN_LENGTH = 128;

/** The stored shape of an invitation document. */
interface InviteRecord {
  /** Digest of the token; the plaintext is never stored. */
  readonly tokenHash?: unknown;
  /** The address the invitation was issued to. */
  readonly email?: unknown;
  /** The role the invitation grants. */
  readonly role?: unknown;
  /** When it stops being redeemable, milliseconds since epoch. */
  readonly expiresAt?: unknown;
  /** When it was redeemed, or null while unused. */
  readonly acceptedAt?: unknown;
}

/**
 * Returns a reference to an organization's invitation collection.
 *
 * Invitations live in Firestore rather than the Realtime Database because no client
 * ever reads them: redemption goes through {@link acceptInvite}, so they belong
 * somewhere the rules deny outright.
 */
function inviteCollection(organizationId: string) {
  return getFirestore()
    .collection(FirestorePaths.organizations)
    .doc(organizationId)
    .collection(FirestorePaths.invites);
}

/**
 * Reads a role from a payload, defaulting to member.
 *
 * Only the roles in {@link ASSIGNABLE_ROLES} are accepted, which excludes `superadmin`:
 * were it grantable through an invitation, anybody able to invite could manufacture
 * platform staff.
 */
function readAssignableRole(value: unknown): Role {
  if (value === undefined) return ROLE_VALUES.member;
  if (!isRole(value) || !ASSIGNABLE_ROLES.includes(value)) {
    throw new HttpsError(
      'invalid-argument',
      `${FIELD_ROLE} must be one of: ${ASSIGNABLE_ROLES.join(', ')}.`,
    );
  }
  return value;
}

/**
 * Creates an organization, with the caller as its first admin.
 *
 * The creator is made an admin in the same write as the organization itself. Splitting
 * them would leave a window in which an organization exists with no administrator, and
 * if the second write failed it would be unrecoverable without our intervention.
 */
export const createOrganization = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);
  const name = requireString(data, FIELD_NAME, {
    maxLength: ORGANIZATION_LIMITS.maxNameLength,
  }).trim();

  if (name.length < ORGANIZATION_LIMITS.minNameLength) {
    throw new HttpsError(
      'invalid-argument',
      `An organization name must be at least ${ORGANIZATION_LIMITS.minNameLength} characters.`,
    );
  }

  const database = getDatabase();

  // Creation is open to any signed-up user, so without a ceiling it is a free way to
  // run up our storage and quota.
  const existing = await database.ref(DbPaths.userOrgs(caller.uid)).get();
  const currentCount = existing.exists()
    ? Object.keys(existing.val() as Record<string, unknown>).length
    : 0;
  if (currentCount >= ORGANIZATION_LIMITS.maxOrganizationsPerUser) {
    throw new HttpsError(
      'resource-exhausted',
      `You can belong to at most ${ORGANIZATION_LIMITS.maxOrganizationsPerUser} organizations.`,
    );
  }

  const organizationId = generateId();
  const generalChannelId = generateId();
  const now = Date.now();

  // One multi-location update, so the organization, its first admin, its default
  // channel and the caller's index all appear atomically. A partially created
  // organization is worse than none: it is visible but unusable.
  await database.ref().update({
    [DbPaths.orgMeta(organizationId)]: {
      [ORG_FIELDS.name]: name,
      [ORG_FIELDS.createdAt]: now,
      [ORG_FIELDS.plan]: DEFAULT_PLAN,
      [ORG_FIELDS.suspended]: false,
      // Recording off, all-party consent. The strict setting is what you get without
      // deciding, because the wrong default here is a legal problem.
      [ORG_FIELDS.recording]: {
        [RECORDING_FIELDS.enabled]: false,
        [RECORDING_FIELDS.consentMode]: CONSENT_MODE_VALUES.allParty,
        [RECORDING_FIELDS.retentionDays]: RECORDING_LIMITS.defaultRetentionDays,
        [RECORDING_FIELDS.allowDirectMessageHuddles]: false,
      },
    },
    [DbPaths.member(organizationId, caller.uid)]: {
      [MEMBER_FIELDS.role]: ROLE_VALUES.admin,
      [MEMBER_FIELDS.joinedAt]: now,
      [MEMBER_FIELDS.deactivated]: false,
    },
    [DbPaths.channel(organizationId, generalChannelId)]: {
      [CHANNEL_FIELDS.kind]: CHANNEL_KIND_VALUES.public,
      [CHANNEL_FIELDS.name]: DEFAULT_CHANNEL_NAME,
      [CHANNEL_FIELDS.createdAt]: now,
      [CHANNEL_FIELDS.createdBy]: caller.uid,
      [CHANNEL_FIELDS.archived]: false,
    },
    [DbPaths.userOrgEntry(caller.uid, organizationId)]: true,
    [DbPaths.platformOrg(organizationId)]: {
      [PLATFORM_ORG_FIELDS.name]: name,
      [PLATFORM_ORG_FIELDS.createdAt]: now,
      [PLATFORM_ORG_FIELDS.plan]: DEFAULT_PLAN,
      [PLATFORM_ORG_FIELDS.suspended]: false,
      [PLATFORM_ORG_FIELDS.ownerUserId]: caller.uid,
    },
  });

  await mirrorMembership(organizationId, caller.uid, {
    role: ROLE_VALUES.admin,
    deactivated: false,
  });

  await writeAuditEntry({
    organizationId,
    action: 'org.created',
    actorUserId: caller.uid,
    detail: { name },
  });

  logger.info('Organization created', {
    organizationId,
    actorUserId: caller.uid,
  });
  return { organizationId, generalChannelId };
});

/**
 * Creates an invitation.
 *
 * Only a digest of the token is stored; the plaintext is returned once, to be delivered
 * by email, and never persisted. See {@link mintInviteToken}.
 */
export const inviteMember = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);

  const organizationId = readOrganizationId(data);
  const email = requireString(data, FIELD_EMAIL, {
    maxLength: REQUEST_LIMITS.maxEmailLength,
  })
    .toLowerCase()
    .trim();
  const role = readAssignableRole(data[FIELD_ROLE]);

  if (!PATTERNS.email.test(email)) {
    throw new HttpsError('invalid-argument', 'A valid email address is required.');
  }

  const authority = await resolveAuthority(caller, organizationId);
  requirePermission(authority, 'inviteMember');

  const now = Date.now();
  const inviteId = generateId(now);
  const minted = mintInviteToken(now);

  await inviteCollection(organizationId).doc(inviteId).set({
    tokenHash: minted.tokenHash,
    email,
    role,
    invitedBy: authority.userId,
    createdAt: now,
    expiresAt: minted.expiresAt,
    acceptedAt: null,
  });

  await writeAuditEntry({
    organizationId,
    action: 'member.invited',
    actorUserId: authority.userId,
    // The address is the point of the record, and it is what makes the log useful to an
    // admin reviewing who was granted access.
    detail: { email, role },
  });

  const meta = await getDatabase().ref(DbPaths.orgMeta(organizationId)).get();
  const storedName = (meta.val() as Record<string, unknown> | null)?.[ORG_FIELDS.name];
  const organizationName =
    typeof storedName === 'string' && storedName.length > 0
      ? storedName
      : 'a nochat organization';

  const emailed = await sendInviteEmail({
    to: email,
    organizationName,
    organizationId,
    inviteId,
    token: minted.token,
  });

  return {
    inviteId,
    token: minted.token,
    expiresAt: minted.expiresAt,
    emailed,
  };
});

/**
 * Accepts an invitation.
 *
 * The invitation is bound to the address it was sent to, and the caller's address must
 * be verified. Without both, an intercepted invitation link could be redeemed by
 * whoever found it.
 *
 * Every failure below the existence check returns {@link ERROR_MESSAGES.invitationInvalid}
 * rather than naming the cause, so that the endpoint cannot be used to discover which
 * organizations exist or which addresses have been invited.
 */
export const acceptInvite = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);

  const organizationId = readOrganizationId(data);
  const inviteId = requireString(data, FIELD_INVITE_ID, {
    maxLength: REQUEST_LIMITS.maxIdLength,
  });
  const token = requireString(data, FIELD_TOKEN, { maxLength: MAX_TOKEN_LENGTH });

  const callerEmail = caller.token[TOKEN_KEYS.email];
  const emailVerified = caller.token[TOKEN_KEYS.emailVerified];
  if (typeof callerEmail !== 'string' || emailVerified !== true) {
    throw new HttpsError('failed-precondition', ERROR_MESSAGES.verifyEmailFirst);
  }

  const inviteReference = inviteCollection(organizationId).doc(inviteId);
  const snapshot = await inviteReference.get();
  if (!snapshot.exists) {
    throw new HttpsError('not-found', ERROR_MESSAGES.invitationInvalid);
  }

  const invite = snapshot.data() as InviteRecord;
  const alreadyUsed =
    invite.acceptedAt !== null && invite.acceptedAt !== undefined;
  const expired =
    typeof invite.expiresAt !== 'number' || invite.expiresAt < Date.now();
  const tokenMatches = verifyInviteToken(token, invite.tokenHash);
  const addressMatches =
    typeof invite.email === 'string' &&
    invite.email.toLowerCase() === callerEmail.toLowerCase();

  if (!tokenMatches || alreadyUsed || expired || !addressMatches) {
    logger.warn('Invitation rejected', {
      organizationId,
      inviteId,
      callerUserId: caller.uid,
      // Enough to diagnose a support request, without echoing the address or token.
      reason: !tokenMatches
        ? 'token_mismatch'
        : alreadyUsed
          ? 'already_used'
          : expired
            ? 'expired'
            : 'address_mismatch',
    });
    throw new HttpsError('permission-denied', ERROR_MESSAGES.invitationInvalid);
  }

  const role = isRole(invite.role) && ASSIGNABLE_ROLES.includes(invite.role)
    ? invite.role
    : ROLE_VALUES.member;
  const now = Date.now();

  await getDatabase().ref().update({
    [DbPaths.member(organizationId, caller.uid)]: {
      [MEMBER_FIELDS.role]: role,
      [MEMBER_FIELDS.joinedAt]: now,
      [MEMBER_FIELDS.deactivated]: false,
    },
    [DbPaths.userOrgEntry(caller.uid, organizationId)]: true,
  });

  await mirrorMembership(organizationId, caller.uid, {
    role,
    deactivated: false,
  });

  // Marked used only after the membership is written. The other order would burn the
  // invitation on a failure and leave the invited person unable to retry.
  await inviteReference.update({ acceptedAt: now, acceptedBy: caller.uid });

  await writeAuditEntry({
    organizationId,
    action: 'member.joined',
    actorUserId: caller.uid,
    detail: { role },
  });

  return { organizationId, role };
});

/**
 * Updates recording policy for an organization.
 *
 * Separated from general settings because it is the setting with legal consequences, and
 * because an admin turning recording on is exactly the event a later compliance review
 * will want to find in the audit log.
 *
 * Every field is optional, so a caller can change one setting without restating the
 * others and accidentally reverting a change somebody else made in between.
 */
export const setRecordingPolicy = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);
  const organizationId = readOrganizationId(data);

  const authority = await resolveAuthority(caller, organizationId);
  requirePermission(authority, 'manageOrganizationSettings');

  const changes = readRecordingPolicyChanges(data);
  if (Object.keys(changes.updates).length === 0) {
    throw new HttpsError(
      'invalid-argument',
      'No recording settings were provided.',
    );
  }

  await getDatabase()
    .ref(DbPaths.orgRecordingPolicy(organizationId))
    .update(changes.updates);

  await writeAuditEntry({
    organizationId,
    action: 'org.settings_changed',
    actorUserId: authority.userId,
    detail: { area: 'recording', ...changes.auditDetail },
  });

  return { updated: Object.keys(changes.updates).length };
});

/**
 * Suspends or restores an organization. Platform staff only.
 *
 * Suspension freezes writes but preserves reads, so a billing lapse does not present to
 * the customer as data loss. The rules implement the freeze by consulting
 * `meta/s`, which is why this only has to flip one flag.
 */
export const setOrganizationSuspended = onCall(
  CALLABLE_OPTIONS,
  async (request) => {
    const caller = requireCaller(request);
    const data = requireObject(request.data);

    const organizationId = readOrganizationId(data);
    const suspended = requireBoolean(data, FIELD_SUSPENDED);
    const reason = requireString(data, FIELD_REASON, {
      maxLength: REQUEST_LIMITS.maxReasonLength,
    });

    const authority = resolvePlatformAuthority(caller);
    requirePermission(authority, 'suspendOrganization');
    requireRecentMultiFactor(caller);

    // Both copies in one update. The tenant copy is what the rules consult; the platform
    // copy is what our own staff surface reads, and leaving them able to disagree would
    // make an incident harder to read than it already is.
    await getDatabase().ref().update({
      [DbPaths.orgSuspended(organizationId)]: suspended,
      [`${DbPaths.platformOrg(organizationId)}/${PLATFORM_ORG_FIELDS.suspended}`]:
        suspended,
    });

    await writeAuditEntry({
      organizationId,
      action: suspended ? 'org.suspended' : 'org.unsuspended',
      actorUserId: authority.userId,
      detail: { reason },
    });

    logger.warn('Organization suspension changed', {
      organizationId,
      suspended,
      actorUserId: authority.userId,
    });

    return { suspended };
  },
);

/** A validated recording policy change, ready to write and to audit. */
interface RecordingPolicyChanges {
  /** Field updates, keyed by {@link RECORDING_FIELDS}. */
  readonly updates: Record<string, unknown>;

  /**
   * The same changes under readable names, for the audit entry.
   *
   * The audit log is read by people and retained for years, so it records
   * `consentMode` rather than `cm`.
   */
  readonly auditDetail: Record<string, string | number | boolean>;
}

/**
 * Reads and validates a partial recording policy update.
 *
 * Every field is optional, so a caller can change one setting without restating the others
 * and accidentally reverting a change somebody else made in between.
 */
function readRecordingPolicyChanges(
  data: Record<string, unknown>,
): RecordingPolicyChanges {
  const updates: Record<string, unknown> = {};
  const auditDetail: Record<string, string | number | boolean> = {};

  const enabled = optionalBoolean(data, FIELD_RECORDING_ENABLED);
  if (enabled !== undefined) {
    updates[RECORDING_FIELDS.enabled] = enabled;
    auditDetail[FIELD_RECORDING_ENABLED] = enabled;
  }

  const allowDirectMessageHuddles = optionalBoolean(data, FIELD_ALLOW_DM_HUDDLES);
  if (allowDirectMessageHuddles !== undefined) {
    updates[RECORDING_FIELDS.allowDirectMessageHuddles] =
      allowDirectMessageHuddles;
    auditDetail[FIELD_ALLOW_DM_HUDDLES] = allowDirectMessageHuddles;
  }

  const retentionDays = optionalInteger(data, FIELD_RETENTION_DAYS, {
    min: RECORDING_LIMITS.minRetentionDays,
    max: RECORDING_LIMITS.maxRetentionDays,
  });
  if (retentionDays !== undefined) {
    updates[RECORDING_FIELDS.retentionDays] = retentionDays;
    auditDetail[FIELD_RETENTION_DAYS] = retentionDays;
  }

  const consentMode = data[FIELD_CONSENT_MODE];
  if (consentMode !== undefined) {
    if (
      consentMode !== CONSENT_MODE_VALUES.allParty &&
      consentMode !== CONSENT_MODE_VALUES.disclose
    ) {
      throw new HttpsError(
        'invalid-argument',
        `${FIELD_CONSENT_MODE} must be ${CONSENT_MODE_VALUES.allParty} or ${CONSENT_MODE_VALUES.disclose}.`,
      );
    }
    // Relaxing consent is a decision about the law in the customer's jurisdiction rather
    // than a preference, which is why it is always audited.
    updates[RECORDING_FIELDS.consentMode] = consentMode;
    auditDetail[FIELD_CONSENT_MODE] = consentMode;
  }

  return { updates, auditDetail };
}
