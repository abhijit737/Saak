/**
 * Jira Cloud OAuth 3LO connect.
 *
 * Tokens never land in a client-readable document. Metadata (site URL, cloud id)
 * goes in `integrations/jira`; the refresh token goes in `integrationSecrets/jira`,
 * which Firestore rules deny to every client.
 */

import { getFirestore } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions/v2';
import { HttpsError, onCall, onRequest } from 'firebase-functions/v2/https';

import { resolveAuthority } from '../authz/authority';
import { writeAuditEntry } from '../authz/audit';
import {
  requireCaller,
  requireObject,
  requirePermission,
} from '../authz/guards';
import {
  CREDENTIAL_KEYS,
  JIRA_OAUTH,
  NETWORK_POLICY,
  THIRD_PARTY_ENDPOINTS,
  optionalCredential,
  requireCredential,
} from '../connections/connections';
import { CALLABLE_FIELDS } from '../constants/callable-names';
import { RUNTIME } from '../constants/limits';
import { FirestorePaths } from '../constants/paths';
import { generateId } from '../util/ids';
import { CALLABLE_OPTIONS, readOrganizationId } from './shared';

const HTTP_OPTIONS = {
  region: RUNTIME.region,
  cors: true,
  maxInstances: RUNTIME.maxInstances,
};

export const startJiraOAuth = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);
  const organizationId = readOrganizationId(data);
  const authority = await resolveAuthority(caller, organizationId);
  requirePermission(authority, 'installApp');

  const clientId = optionalCredential(CREDENTIAL_KEYS.jiraClientId);
  if (clientId === null) {
    throw new HttpsError(
      'failed-precondition',
      'Jira is not configured on the server.',
    );
  }
  const redirectUri = jiraRedirectUri();
  const state = generateId();
  const expiresAt = Date.now() + JIRA_OAUTH.stateTtlMillis;

  await getFirestore()
    .collection(FirestorePaths.organizations)
    .doc(organizationId)
    .collection(FirestorePaths.oauthStates)
    .doc(state)
    .set({
      userId: authority.userId,
      expiresAt,
    });

  const url = new URL(THIRD_PARTY_ENDPOINTS.atlassianAuthorize);
  url.searchParams.set('audience', THIRD_PARTY_ENDPOINTS.atlassianAudience);
  url.searchParams.set('client_id', clientId);
  url.searchParams.set('scope', JIRA_OAUTH.scopes);
  url.searchParams.set('redirect_uri', redirectUri);
  url.searchParams.set('state', `${organizationId}.${state}`);
  url.searchParams.set('response_type', 'code');
  url.searchParams.set('prompt', 'consent');

  return {
    [CALLABLE_FIELDS.url]: url.toString(),
    [CALLABLE_FIELDS.redirectUri]: redirectUri,
  };
});

export const getJiraStatus = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);
  const organizationId = readOrganizationId(data);
  const authority = await resolveAuthority(caller, organizationId);
  requirePermission(authority, 'installApp');

  const snapshot = await getFirestore()
    .collection(FirestorePaths.organizations)
    .doc(organizationId)
    .collection(FirestorePaths.integrations)
    .doc(JIRA_OAUTH.integrationId)
    .get();

  const record = snapshot.data() ?? {};
  return {
    [CALLABLE_FIELDS.connected]: snapshot.exists,
    [CALLABLE_FIELDS.siteUrl]:
      typeof record.siteUrl === 'string' ? record.siteUrl : null,
  };
});

export const disconnectJira = onCall(CALLABLE_OPTIONS, async (request) => {
  const caller = requireCaller(request);
  const data = requireObject(request.data);
  const organizationId = readOrganizationId(data);
  const authority = await resolveAuthority(caller, organizationId);
  requirePermission(authority, 'installApp');

  const orgRef = getFirestore()
    .collection(FirestorePaths.organizations)
    .doc(organizationId);
  await orgRef.collection(FirestorePaths.integrations).doc(JIRA_OAUTH.integrationId).delete();
  await orgRef
    .collection(FirestorePaths.integrationSecrets)
    .doc(JIRA_OAUTH.integrationId)
    .delete();

  await writeAuditEntry({
    organizationId,
    action: 'integration.removed',
    actorUserId: authority.userId,
    targetId: JIRA_OAUTH.integrationId,
  });

  return { [CALLABLE_FIELDS.connected]: false };
});

/**
 * Browser redirect from Atlassian. App Check cannot wrap this: the user agent
 * is Atlassian's redirect, not our app.
 */
export const jiraOAuthCallback = onRequest(HTTP_OPTIONS, async (request, response) => {
  const code = stringQuery(request.query.code);
  const stateRaw = stringQuery(request.query.state);
  if (code === null || stateRaw === null) {
    response.status(400).send('Missing code or state.');
    return;
  }

  const separator = stateRaw.indexOf('.');
  if (separator <= 0) {
    response.status(400).send('Invalid state.');
    return;
  }
  const organizationId = stateRaw.slice(0, separator);
  const state = stateRaw.slice(separator + 1);

  const stateRef = getFirestore()
    .collection(FirestorePaths.organizations)
    .doc(organizationId)
    .collection(FirestorePaths.oauthStates)
    .doc(state);
  const stateSnapshot = await stateRef.get();
  const stateRecord = stateSnapshot.data();
  if (
    !stateSnapshot.exists ||
    stateRecord === undefined ||
    typeof stateRecord.expiresAt !== 'number' ||
    stateRecord.expiresAt < Date.now()
  ) {
    response.status(400).send('That sign-in expired. Start Connect Jira again.');
    return;
  }
  await stateRef.delete();

  try {
    const tokens = await exchangeJiraCode(code);
    const site = await firstAccessibleResource(tokens.access_token);
    const orgRef = getFirestore()
      .collection(FirestorePaths.organizations)
      .doc(organizationId);
    await orgRef.collection(FirestorePaths.integrationSecrets).doc(JIRA_OAUTH.integrationId).set({
      refreshToken: tokens.refresh_token,
      accessToken: tokens.access_token,
      expiresAt: Date.now() + tokens.expires_in * 1000,
    });
    await orgRef.collection(FirestorePaths.integrations).doc(JIRA_OAUTH.integrationId).set({
      provider: JIRA_OAUTH.integrationId,
      cloudId: site.id,
      siteUrl: site.url,
      connectedAt: Date.now(),
    });
    if (typeof stateRecord.userId === 'string') {
      await writeAuditEntry({
        organizationId,
        action: 'integration.installed',
        actorUserId: stateRecord.userId,
        targetId: JIRA_OAUTH.integrationId,
        detail: { siteUrl: site.url },
      });
    }
    response
      .status(200)
      .type('html')
      .send(
        '<!doctype html><title>Jira connected</title><p>Jira is connected. You can close this window.</p>',
      );
  } catch (error) {
    logger.warn('Jira OAuth callback failed', {
      organizationId,
      error: error instanceof Error ? error.message : 'unknown',
    });
    response.status(502).send('Jira could not be connected. Try again from nochat.');
  }
});

function jiraRedirectUri(): string {
  const projectId =
    optionalCredential(CREDENTIAL_KEYS.firebaseProjectId) ??
    process.env.GCLOUD_PROJECT ??
    process.env.GCP_PROJECT;
  if (projectId === undefined || projectId.length === 0) {
    throw new HttpsError('failed-precondition', 'Firebase project id is not configured.');
  }
  return `https://${RUNTIME.region}-${projectId}.cloudfunctions.net/jiraOAuthCallback`;
}

function stringQuery(value: unknown): string | null {
  if (typeof value === 'string' && value.length > 0) return value;
  if (Array.isArray(value) && typeof value[0] === 'string') return value[0];
  return null;
}

async function exchangeJiraCode(code: string): Promise<{
  access_token: string;
  refresh_token: string;
  expires_in: number;
}> {
  const body = new URLSearchParams({
    grant_type: 'authorization_code',
    client_id: requireCredential(CREDENTIAL_KEYS.jiraClientId),
    client_secret: requireCredential(CREDENTIAL_KEYS.jiraClientSecret),
    code,
    redirect_uri: jiraRedirectUri(),
  });
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), NETWORK_POLICY.jiraTimeoutMs);
  try {
    const response = await fetch(THIRD_PARTY_ENDPOINTS.atlassianToken, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(Object.fromEntries(body)),
      signal: controller.signal,
    });
    if (!response.ok) {
      throw new Error(`Atlassian token HTTP ${response.status}`);
    }
    const payload = (await response.json()) as Record<string, unknown>;
    const access = payload.access_token;
    const refresh = payload.refresh_token;
    const expires = payload.expires_in;
    if (
      typeof access !== 'string' ||
      typeof refresh !== 'string' ||
      typeof expires !== 'number'
    ) {
      throw new Error('Atlassian token response incomplete');
    }
    return { access_token: access, refresh_token: refresh, expires_in: expires };
  } finally {
    clearTimeout(timer);
  }
}

async function firstAccessibleResource(
  accessToken: string,
): Promise<{ id: string; url: string }> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), NETWORK_POLICY.jiraTimeoutMs);
  try {
    const response = await fetch(THIRD_PARTY_ENDPOINTS.atlassianAccessibleResources, {
      method: 'GET',
      headers: { Authorization: `Bearer ${accessToken}` },
      signal: controller.signal,
    });
    if (!response.ok) {
      throw new Error(`Atlassian resources HTTP ${response.status}`);
    }
    const payload = (await response.json()) as unknown;
    if (!Array.isArray(payload) || payload.length === 0) {
      throw new Error('No Jira site is attached to that Atlassian account');
    }
    const first = payload[0] as Record<string, unknown>;
    if (typeof first.id !== 'string' || typeof first.url !== 'string') {
      throw new Error('Atlassian resource missing id or url');
    }
    return { id: first.id, url: first.url };
  } finally {
    clearTimeout(timer);
  }
}
