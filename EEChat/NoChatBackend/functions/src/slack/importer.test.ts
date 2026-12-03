import { describe, expect, it } from 'vitest';

import { buildImportPlan, buildPreflight } from './importer';
import type { SlackConversation, SlackUser } from './types';

const slackUsers: SlackUser[] = [
  {
    id: 'U001',
    name: 'alice',
    real_name: 'Alice Smith',
    profile: { email: 'alice@acme.test' },
  },
  {
    id: 'U002',
    name: 'bob',
    real_name: 'Bob Jones',
    profile: { email: 'bob@acme.test' },
  },
  {
    id: 'U003',
    name: 'carol',
    real_name: 'Carol Diaz',
    deleted: true,
    profile: { email: 'carol@old.test' },
  },
  { id: 'B900', name: 'jenkins', is_bot: true },
];

const publicChannels: SlackConversation[] = [
  {
    id: 'C100',
    name: 'general',
    created: 1_600_000_000,
    topic: { value: 'Everything' },
    members: ['U001', 'U002'],
  },
  { id: 'C200', name: 'archived-stuff', created: 1_600_000_100, is_archived: true },
];

const organizationId = '01H0000000000000000000000A';

const emailIndex = new Map([
  ['alice@acme.test', 'nc_alice'],
  ['bob@acme.test', 'nc_bob'],
]);

describe('buildImportPlan', () => {
  it('matches Slack accounts to nochat accounts by email', () => {
    const plan = buildImportPlan({
      organizationId,
      slackUsers,
      nochatUserIdByEmail: emailIndex,
      publicChannels,
    });
    expect(plan.maps.users.get('U001')).toBe('nc_alice');
    expect(plan.maps.users.get('U002')).toBe('nc_bob');
  });

  it('gives unmatched people a placeholder rather than dropping them', () => {
    // Dropping them would turn their messages into "unknown user" and quietly
    // damage every conversation they took part in.
    const plan = buildImportPlan({
      organizationId,
      slackUsers,
      nochatUserIdByEmail: emailIndex,
      publicChannels,
    });
    expect(plan.maps.users.get('U003')).toBe('slack_U003');
    expect(plan.maps.users.get('B900')).toBe('slack_B900');

    const carol = plan.users.find((user) => user.slackId === 'U003');
    expect(carol?.isPlaceholder).toBe(true);
    expect(carol?.displayName).toBe('Carol Diaz');
  });

  it('derives placeholder ids from the Slack id so a re-run reuses them', () => {
    const first = buildImportPlan({
      organizationId,
      slackUsers,
      nochatUserIdByEmail: emailIndex,
      publicChannels,
    });
    const second = buildImportPlan({
      organizationId,
      slackUsers,
      nochatUserIdByEmail: emailIndex,
      publicChannels,
    });
    expect(first.maps.users.get('U003')).toBe(second.maps.users.get('U003'));
  });

  it('reuses the channel id from a previous import', () => {
    // Without this, importing twice leaves the customer with two #general
    // channels side by side.
    const plan = buildImportPlan({
      organizationId,
      slackUsers,
      nochatUserIdByEmail: emailIndex,
      publicChannels,
      existingChannelIdBySlackId: new Map([['C100', '01H0000000000000000000000B']]),
    });
    const general = plan.channels.find((channel) => channel.slackId === 'C100');
    expect(general?.nochatId).toBe('01H0000000000000000000000B');
  });

  it('generates rules-valid ids for channels it has not seen before', () => {
    const plan = buildImportPlan({
      organizationId,
      slackUsers,
      nochatUserIdByEmail: emailIndex,
      publicChannels,
    });
    for (const channel of plan.channels) {
      expect(channel.nochatId).toMatch(/^[0-9A-HJKMNP-TV-Z]{26}$/);
    }
  });

  it('carries topic, archived state and membership across', () => {
    const plan = buildImportPlan({
      organizationId,
      slackUsers,
      nochatUserIdByEmail: emailIndex,
      publicChannels,
    });
    const general = plan.channels.find((channel) => channel.slackId === 'C100');
    expect(general?.topic).toBe('Everything');
    expect(general?.memberIds).toEqual(['nc_alice', 'nc_bob']);

    const archived = plan.channels.find((channel) => channel.slackId === 'C200');
    expect(archived?.archived).toBe(true);
  });

  it('classifies private channels and direct messages by their source file', () => {
    const plan = buildImportPlan({
      organizationId,
      slackUsers,
      nochatUserIdByEmail: emailIndex,
      publicChannels,
      privateChannels: [{ id: 'G300', name: 'leadership', members: ['U001'] }],
      directMessages: [{ id: 'D400', members: ['U001', 'U002'] }],
      groupDirectMessages: [{ id: 'G500', members: ['U001', 'U002'] }],
    });
    const byId = new Map(plan.channels.map((channel) => [channel.slackId, channel.kind]));
    expect(byId.get('C100')).toBe('public');
    expect(byId.get('G300')).toBe('private');
    expect(byId.get('D400')).toBe('dm');
    expect(byId.get('G500')).toBe('mpdm');
  });

  it('names a direct message channel after its Slack id when it has no name', () => {
    const plan = buildImportPlan({
      organizationId,
      slackUsers,
      nochatUserIdByEmail: emailIndex,
      publicChannels: [],
      directMessages: [{ id: 'D400', members: ['U001', 'U002'] }],
    });
    expect(plan.channels[0]?.name).toBe('D400');
  });

  it('skips records with no id rather than importing a broken channel', () => {
    const plan = buildImportPlan({
      organizationId,
      slackUsers,
      nochatUserIdByEmail: emailIndex,
      publicChannels: [{ name: 'nameless' }, ...publicChannels],
    });
    expect(plan.channels).toHaveLength(2);
  });
});

describe('buildPreflight', () => {
  it('reports public-only scope and explains why', () => {
    // Telling somebody after the fact that their DMs were never in the archive is
    // the worst version of this experience.
    const plan = buildImportPlan({
      organizationId,
      slackUsers,
      nochatUserIdByEmail: emailIndex,
      publicChannels,
    });
    const preflight = buildPreflight(plan, {
      privateChannels: false,
      directMessages: false,
    });
    expect(preflight.scope).toBe('public_channels_only');
    expect(preflight.warnings.join(' ')).toContain('public channels only');
    expect(preflight.warnings.join(' ')).toContain('Business+');
  });

  it('reports private channels present but direct messages absent', () => {
    const plan = buildImportPlan({
      organizationId,
      slackUsers,
      nochatUserIdByEmail: emailIndex,
      publicChannels,
      privateChannels: [{ id: 'G300', name: 'leadership' }],
    });
    const preflight = buildPreflight(plan, {
      privateChannels: true,
      directMessages: false,
    });
    expect(preflight.scope).toBe('public_and_private_channels');
    expect(preflight.warnings.join(' ')).toContain('Enterprise Grid');
  });

  it('counts matched and unmatched people separately', () => {
    const plan = buildImportPlan({
      organizationId,
      slackUsers,
      nochatUserIdByEmail: emailIndex,
      publicChannels,
    });
    const preflight = buildPreflight(plan, {
      privateChannels: false,
      directMessages: false,
    });
    expect(preflight.matchedUserCount).toBe(2);
    expect(preflight.unmatchedUserCount).toBe(2);
    expect(preflight.warnings.join(' ')).toContain('re-run the import');
  });

  it('counts channels and direct messages separately', () => {
    const plan = buildImportPlan({
      organizationId,
      slackUsers,
      nochatUserIdByEmail: emailIndex,
      publicChannels,
      directMessages: [{ id: 'D400' }, { id: 'D401' }],
    });
    const preflight = buildPreflight(plan, {
      privateChannels: false,
      directMessages: true,
    });
    expect(preflight.channelCount).toBe(2);
    expect(preflight.directMessageCount).toBe(2);
    expect(preflight.scope).toBe('everything_including_dms');
  });

  it('raises no scope warning when everything is present and matched', () => {
    const plan = buildImportPlan({
      organizationId,
      slackUsers: [slackUsers[0]!, slackUsers[1]!],
      nochatUserIdByEmail: emailIndex,
      publicChannels,
      privateChannels: [{ id: 'G300', name: 'leadership' }],
      directMessages: [{ id: 'D400' }],
    });
    const preflight = buildPreflight(plan, {
      privateChannels: true,
      directMessages: true,
    });
    expect(preflight.warnings).toEqual([]);
  });
});
