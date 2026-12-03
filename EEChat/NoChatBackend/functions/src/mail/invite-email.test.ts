import { describe, expect, it } from 'vitest';

import { buildInviteEmail } from './invite-email';

describe('buildInviteEmail', () => {
  it('includes the three redeem values and no link when no base url is set', () => {
    const email = buildInviteEmail({
      organizationName: 'Acme',
      organizationId: 'org1',
      inviteId: 'inv1',
      token: 'tok',
      inviteBaseUrl: null,
    });
    expect(email.subject).toContain('Acme');
    expect(email.text).toContain('Organization id: org1');
    expect(email.text).toContain('Invite id: inv1');
    expect(email.text).toContain('Token: tok');
    expect(email.text).not.toContain('http');
  });

  it('appends a query link when a base url is configured', () => {
    const email = buildInviteEmail({
      organizationName: 'Acme',
      organizationId: 'org1',
      inviteId: 'inv1',
      token: 'tok',
      inviteBaseUrl: 'https://app.example/invite',
    });
    expect(email.text).toContain(
      'https://app.example/invite?organizationId=org1&inviteId=inv1&token=tok',
    );
  });
});
