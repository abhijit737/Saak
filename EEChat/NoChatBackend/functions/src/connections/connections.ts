/**
 * Database connections, credential key names, and third-party network hosts.
 *
 * This is the only file to open when asking "where do we connect, and what
 * secret name do we look up?". Callables and importers do not invent a URL, a
 * timeout or an environment-variable name.
 *
 * Secrets themselves are never stored here. A committed token is a leaked token.
 * This file holds public hostnames, the *names* of Secret Manager / env keys,
 * HTTP timeouts, and helpers that read those keys at runtime.
 *
 * Keep key names identical to `nochat_data/lib/src/connections/connections.dart`
 * (`CredentialKeys`). A mismatch means one side looks up a name the other never
 * wrote.
 */

import { getApps, initializeApp, type App } from 'firebase-admin/app';
import { getAuth, type Auth } from 'firebase-admin/auth';
import { getDatabase, type Database } from 'firebase-admin/database';
import { getFirestore, type Firestore } from 'firebase-admin/firestore';
import { getStorage, type Storage } from 'firebase-admin/storage';

// ---------------------------------------------------------------------------
// Credential key *names*
// ---------------------------------------------------------------------------

/**
 * Names of environment / Secret Manager keys.
 *
 * Identifiers, not values. Functions read `process.env[CREDENTIAL_KEYS.x]`.
 * In production those env vars are bound to Secret Manager secrets, not typed
 * into a dashboard as plaintext.
 */
export const CREDENTIAL_KEYS = {
  /** Realtime Database URL, including region. */
  firebaseDatabaseUrl: 'NOCHAT_FIREBASE_DATABASE_URL',
  firebaseStorageBucket: 'NOCHAT_FIREBASE_STORAGE_BUCKET',
  firebaseProjectId: 'NOCHAT_FIREBASE_PROJECT_ID',

  /** Slack token used to fetch private file URLs during an import. */
  slackBotToken: 'NOCHAT_SLACK_BOT_TOKEN',

  /** Atlassian OAuth app for the Jira connector. */
  jiraClientId: 'NOCHAT_JIRA_CLIENT_ID',
  jiraClientSecret: 'NOCHAT_JIRA_CLIENT_SECRET',

  /** LiveKit Cloud, used to mint huddle tokens. */
  livekitUrl: 'NOCHAT_LIVEKIT_URL',
  livekitApiKey: 'NOCHAT_LIVEKIT_API_KEY',
  livekitApiSecret: 'NOCHAT_LIVEKIT_API_SECRET',

  /** Resend API key for invite mail. Invites are rare; the free tier covers them. */
  resendApiKey: 'NOCHAT_RESEND_API_KEY',
  /** Verified From address, e.g. `nochat <invites@example.com>`. */
  inviteFromEmail: 'NOCHAT_INVITE_FROM_EMAIL',
  /**
   * Optional HTTPS origin for a clickable invite link.
   * When empty the email carries organization id, invite id and token as text.
   */
  inviteBaseUrl: 'NOCHAT_INVITE_BASE_URL',
} as const;

export type CredentialKey = (typeof CREDENTIAL_KEYS)[keyof typeof CREDENTIAL_KEYS];

// ---------------------------------------------------------------------------
// Third-party hosts
// ---------------------------------------------------------------------------

/**
 * Public origins of every third-party service the backend talks to.
 *
 * Origins only — never a path that includes a token. A token in a URL ends up
 * in logs and crash reports.
 */
export const THIRD_PARTY_ENDPOINTS = {
  /** Slack Web API. */
  slackApi: 'https://slack.com/api',
  /** Slack private file host. Requests need `Authorization: Bearer`. */
  slackFiles: 'https://files.slack.com',
  slackAuthorize: 'https://slack.com/oauth/v2/authorize',
  slackAccess: 'https://slack.com/api/oauth.v2.access',

  atlassianAuthorize: 'https://auth.atlassian.com/authorize',
  atlassianToken: 'https://auth.atlassian.com/oauth/token',
  atlassianAudience: 'api.atlassian.com',
  atlassianAccessibleResources:
    'https://api.atlassian.com/oauth/token/accessible-resources',
  /** Appended to the customer's Jira Cloud site URL. */
  jiraRestApiPath: '/rest/api/3',
  jiraWebhookPath: '/rest/api/3/webhook',

  googleAccounts: 'https://accounts.google.com',
  microsoftLogin: 'https://login.microsoftonline.com',

  /** Resend transactional send. */
  resendEmails: 'https://api.resend.com/emails',
} as const;

// ---------------------------------------------------------------------------
// HTTP policy
// ---------------------------------------------------------------------------

/**
 * Timeouts and retries for outbound HTTP.
 *
 * A missing timeout is an unbounded wait. An unbounded wait on a Slack file
 * download holds a Function instance until the platform kills it.
 */
export const NETWORK_POLICY = {
  /** Default timeout for a third-party call, in milliseconds. */
  requestTimeoutMs: 15_000,
  /** Slack private-file download. Files can be large. */
  slackFileTimeoutMs: 60_000,
  /** Jira Cloud REST. */
  jiraTimeoutMs: 20_000,
  /** LiveKit room / token API. */
  livekitTimeoutMs: 10_000,
  /** Invite email send. */
  inviteEmailTimeoutMs: 10_000,
  /**
   * Retries for transient (5xx / timeout) failures.
   *
   * 4xx is never retried: it fails the same way again and we pay for each try.
   */
  maxRetries: 3,
  retryBackoffMs: 400,
} as const;

/** Jira OAuth 3LO settings. Scopes are the smallest set that completes a connect. */
export const JIRA_OAUTH = {
  scopes: 'read:jira-work read:jira-user offline_access',
  /** How long an authorize `state` stays valid. */
  stateTtlMillis: 10 * 60 * 1000,
  integrationId: 'jira',
} as const;

// ---------------------------------------------------------------------------
// Database connection handle
// ---------------------------------------------------------------------------

/**
 * Reads a credential from the environment.
 *
 * Throws rather than returning empty. A missing Slack token that is discovered
 * halfway through a 40-channel import is worse than a start-up failure that
 * names the key.
 */
export function requireCredential(key: CredentialKey): string {
  const value = process.env[key];
  if (value === undefined || value.length === 0) {
    throw new Error(
      `Missing credential ${key}. Bind it from Secret Manager; do not hard-code it.`,
    );
  }
  return value;
}

/** Returns a credential or null when it is not configured. */
export function optionalCredential(key: CredentialKey): string | null {
  const value = process.env[key];
  if (value === undefined || value.length === 0) return null;
  return value;
}

/**
 * Initialises the Admin SDK once, using the database URL from the environment
 * when one is supplied.
 *
 * Function instances are reused, so this must be called at module load, not
 * per request. A second `initializeApp` on a warm instance throws.
 */
export function initializeAdminApp(): App {
  const existing = getApps()[0];
  if (existing !== undefined) return existing;

  const databaseURL = optionalCredential(CREDENTIAL_KEYS.firebaseDatabaseUrl);
  const storageBucket = optionalCredential(CREDENTIAL_KEYS.firebaseStorageBucket);
  return initializeApp({
    ...(databaseURL === null ? {} : { databaseURL }),
    ...(storageBucket === null ? {} : { storageBucket }),
  });
}

/** Shared Admin SDK services. Constructed once per instance. */
export interface BackendConnections {
  readonly app: App;
  readonly auth: Auth;
  readonly database: Database;
  readonly firestore: Firestore;
  readonly storage: Storage;
}

let cached: BackendConnections | undefined;

/**
 * Returns the process-wide Admin SDK handles.
 *
 * Repositories and callables should take these as arguments in tests. At
 * runtime they call this function so there is one Auth, one Database and one
 * Firestore client per instance, not one per request.
 */
export function getBackendConnections(): BackendConnections {
  if (cached !== undefined) return cached;
  const app = initializeAdminApp();
  cached = {
    app,
    auth: getAuth(app),
    database: getDatabase(app),
    firestore: getFirestore(app),
    storage: getStorage(app),
  };
  return cached;
}
