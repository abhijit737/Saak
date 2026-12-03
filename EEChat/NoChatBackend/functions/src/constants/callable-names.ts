/**
 * HTTPS callable names exported from `index.ts`.
 *
 * The Flutter client looks these up by the same literals. A mismatch presents
 * as a not-found error rather than as anything that mentions names, so they
 * live in one file on each side rather than being typed at every call site.
 *
 * Keep identical to `nochat_data/lib/src/constants/callable_names.dart`.
 */

export const CALLABLE_NAMES = {
  createOrganization: 'createOrganization',
  inviteMember: 'inviteMember',
  acceptInvite: 'acceptInvite',
  setRecordingPolicy: 'setRecordingPolicy',
  setOrganizationSuspended: 'setOrganizationSuspended',
  setMemberRole: 'setMemberRole',
  setMemberPermission: 'setMemberPermission',
  removeMember: 'removeMember',
  startSlackImport: 'startSlackImport',
  getSlackImportStatus: 'getSlackImportStatus',
  executeSlackImport: 'executeSlackImport',
  joinHuddle: 'joinHuddle',
  leaveHuddle: 'leaveHuddle',
  setHuddleTopic: 'setHuddleTopic',
  startHuddleRecording: 'startHuddleRecording',
  stopHuddleRecording: 'stopHuddleRecording',
  archiveChannel: 'archiveChannel',
  searchMessages: 'searchMessages',
  startJiraOAuth: 'startJiraOAuth',
  getJiraStatus: 'getJiraStatus',
  disconnectJira: 'disconnectJira',
} as const;

/** Payload field names shared by every callable. */
export const CALLABLE_FIELDS = {
  organizationId: 'organizationId',
  userId: 'userId',
  name: 'name',
  email: 'email',
  role: 'role',
  inviteId: 'inviteId',
  token: 'token',
  archivePrefix: 'archivePrefix',
  previewOnly: 'previewOnly',
  importId: 'importId',
  channelId: 'channelId',
  topic: 'topic',
  archived: 'archived',
  query: 'query',
  limit: 'limit',
  hits: 'hits',
  messageId: 'messageId',
  authorId: 'authorId',
  body: 'body',
  createdAt: 'createdAt',
  connected: 'connected',
  siteUrl: 'siteUrl',
  redirectUri: 'redirectUri',
  url: 'url',
  emailed: 'emailed',
} as const;
