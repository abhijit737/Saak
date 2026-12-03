/**
 * Cloud Functions entry point.
 *
 * The Admin SDK is initialised once at module load. Function instances are reused across
 * invocations, so initialising per request would leak connections and add latency to every
 * call.
 *
 * The module layout is:
 *
 *  - `connections` — database handles, credential key names, third-party hosts.
 *  - `constants` — wire format, paths, limits and runtime configuration. No dependencies.
 *  - `authz` — who a caller is and what they may do. The enforcement boundary.
 *  - `util` — identifiers, tokens, and the Firestore membership mirror.
 *  - `slack` — migration, split by stage.
 *  - `callable` — thin handlers. Validate, authorize, delegate, audit.
 *
 * A handler contains no business logic beyond ordering those steps, which is what keeps
 * the authorization checks visible at the top of each one rather than buried in the work.
 */

import { setGlobalOptions } from 'firebase-functions/v2';

import { initializeAdminApp } from './connections/connections';
import { RUNTIME } from './constants/limits';

initializeAdminApp();

setGlobalOptions({
  region: RUNTIME.region,
  maxInstances: RUNTIME.maxInstances,
});

export {
  setMemberRole,
  setMemberPermission,
  removeMember,
} from './callable/members';

export {
  createOrganization,
  inviteMember,
  acceptInvite,
  setRecordingPolicy,
  setOrganizationSuspended,
} from './callable/organizations';

export {
  startSlackImport,
  getSlackImportStatus,
  executeSlackImport,
} from './callable/migration';

export {
  joinHuddle,
  leaveHuddle,
  setHuddleTopic,
  startHuddleRecording,
  stopHuddleRecording,
} from './callable/huddles';

export { archiveChannel } from './callable/channels';

export { searchMessages } from './callable/search';

export {
  startJiraOAuth,
  getJiraStatus,
  disconnectJira,
  jiraOAuthCallback,
} from './callable/jira';

export { sweepStalePresence } from './scheduled/presence-sweeper';

export { onMessageWritten } from './triggers/messages';
