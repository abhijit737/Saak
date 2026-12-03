/**
 * Sends an organization invitation through Resend.
 *
 * Resend is the cheapest fit for this volume: invites are rare, the free tier
 * covers thousands a month, and the send is one HTTPS call — no SMTP daemon
 * and no AWS account. If the key is missing the invite is still minted; the
 * admin copies the token instead of the Function failing after the write.
 */

import { logger } from 'firebase-functions/v2';

import {
  CREDENTIAL_KEYS,
  NETWORK_POLICY,
  THIRD_PARTY_ENDPOINTS,
  optionalCredential,
} from '../connections/connections';

export interface InviteEmailContent {
  readonly subject: string;
  readonly text: string;
}

export function buildInviteEmail(options: {
  organizationName: string;
  organizationId: string;
  inviteId: string;
  token: string;
  inviteBaseUrl: string | null;
}): InviteEmailContent {
  const lines = [
    `You have been invited to join ${options.organizationName} on nochat.`,
    '',
    `Organization id: ${options.organizationId}`,
    `Invite id: ${options.inviteId}`,
    `Token: ${options.token}`,
    '',
    'Open nochat, sign in with this email address, then Accept invitation and paste those three values.',
  ];
  if (options.inviteBaseUrl !== null && options.inviteBaseUrl.length > 0) {
    const url = new URL(options.inviteBaseUrl);
    url.searchParams.set('organizationId', options.organizationId);
    url.searchParams.set('inviteId', options.inviteId);
    url.searchParams.set('token', options.token);
    lines.push('', url.toString());
  }
  return {
    subject: `Invitation to ${options.organizationName}`,
    text: lines.join('\n'),
  };
}

/** Sends the invite. Returns false when mail is not configured or Resend fails. */
export async function sendInviteEmail(options: {
  to: string;
  organizationName: string;
  organizationId: string;
  inviteId: string;
  token: string;
}): Promise<boolean> {
  const apiKey = optionalCredential(CREDENTIAL_KEYS.resendApiKey);
  const from = optionalCredential(CREDENTIAL_KEYS.inviteFromEmail);
  if (apiKey === null || from === null) {
    return false;
  }

  const content = buildInviteEmail({
    organizationName: options.organizationName,
    organizationId: options.organizationId,
    inviteId: options.inviteId,
    token: options.token,
    inviteBaseUrl: optionalCredential(CREDENTIAL_KEYS.inviteBaseUrl),
  });

  const controller = new AbortController();
  const timer = setTimeout(
    () => controller.abort(),
    NETWORK_POLICY.inviteEmailTimeoutMs,
  );
  try {
    const response = await fetch(THIRD_PARTY_ENDPOINTS.resendEmails, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        from,
        to: [options.to],
        subject: content.subject,
        text: content.text,
      }),
      signal: controller.signal,
    });
    if (!response.ok) {
      logger.warn('Invite email was not sent', {
        organizationId: options.organizationId,
        status: response.status,
      });
      return false;
    }
    return true;
  } catch (error) {
    logger.warn('Invite email send failed', {
      organizationId: options.organizationId,
      error: error instanceof Error ? error.message : 'unknown',
    });
    return false;
  } finally {
    clearTimeout(timer);
  }
}
