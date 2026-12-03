/**
 * Deciding what an import will do, before it does any of it.
 *
 * Planning is separated from execution so an admin can be shown "these 40 channels,
 * these 12 people we could not match" and decide, rather than finding out afterwards.
 * Everything here is pure: no database, no network, so it is fully unit testable.
 */

import { CHANNEL_KIND_VALUES, slackPlaceholderId } from '../constants/wire-values';
import { generateId } from '../util/ids';
import { MIGRATION_WARNINGS } from './messages';
import type { IdMaps } from './mrkdwn';
import type {
  ImportPreflight,
  ImportScope,
  SlackConversation,
  SlackUser,
} from './types';

/** Milliseconds per second, for converting Slack's second-based timestamps. */
const MILLIS_PER_SECOND = 1000;

/** A Slack account mapped onto a nochat identity. */
export interface ResolvedUser {
  /** The original Slack user id. */
  readonly slackId: string;

  /** The nochat user id their messages will be attributed to. */
  readonly nochatId: string;

  /**
   * True when [nochatId] is a placeholder rather than a real, matched account.
   *
   * Drives the preflight report, and tells {@link writeStructure} which member records
   * it needs to create.
   */
  readonly isPlaceholder: boolean;

  /** Best available display name, used for the placeholder member record. */
  readonly displayName: string;
}

/** Channel kinds an import can produce. */
export type ImportedChannelKind =
  | typeof CHANNEL_KIND_VALUES.public
  | typeof CHANNEL_KIND_VALUES.private
  | typeof CHANNEL_KIND_VALUES.direct
  | typeof CHANNEL_KIND_VALUES.groupDirect;

/** One Slack conversation mapped onto a nochat channel. */
export interface ChannelPlan {
  /** The original Slack conversation id. */
  readonly slackId: string;

  /**
   * The nochat channel id to write to.
   *
   * Reused from a previous import where one exists, which is what makes a re-run update
   * the same channel rather than create a twin beside it.
   */
  readonly nochatId: string;

  /** What kind of conversation this is. */
  readonly kind: ImportedChannelKind;

  /** Channel name, falling back to the Slack id when the export has none. */
  readonly name: string;

  /** Topic line, where the export carries one. */
  readonly topic?: string;

  /** Purpose description, where the export carries one. */
  readonly purpose?: string;

  /** Whether the channel was archived in Slack. */
  readonly archived: boolean;

  /** Members, already mapped to nochat ids. */
  readonly memberIds: readonly string[];

  /** Creation time, milliseconds since epoch. */
  readonly createdAt: number;
}

/** Everything an import needs, resolved and ready to execute. */
export interface ImportPlan {
  /** The organization being imported into. */
  readonly organizationId: string;

  /** Every Slack account, matched or placeholdered. */
  readonly users: readonly ResolvedUser[];

  /** Every conversation to import. */
  readonly channels: readonly ChannelPlan[];

  /** Lookup tables for translating mentions inside message bodies. */
  readonly maps: IdMaps;
}

/** Inputs to {@link buildImportPlan}. */
export interface ImportPlanOptions {
  /** The organization to import into. */
  readonly organizationId: string;

  /** Parsed `users.json`. */
  readonly slackUsers: readonly SlackUser[];

  /**
   * Existing nochat accounts, keyed by lowercased email address.
   *
   * Email is the only identifier the two systems share. Matching on display name would
   * be worse than not matching at all: two colleagues with the same name would have
   * their histories merged, and that is not reversible.
   */
  readonly nochatUserIdByEmail: ReadonlyMap<string, string>;

  /** Parsed `channels.json`. */
  readonly publicChannels: readonly SlackConversation[];

  /** Parsed `groups.json`, where the export tier included it. */
  readonly privateChannels?: readonly SlackConversation[];

  /** Parsed `dms.json`, where the export tier included it. */
  readonly directMessages?: readonly SlackConversation[];

  /** Parsed `mpims.json`, where the export tier included it. */
  readonly groupDirectMessages?: readonly SlackConversation[];

  /**
   * Channels already imported from this workspace, keyed by Slack id.
   *
   * Supplied on a re-run so the plan reuses existing channel ids.
   */
  readonly existingChannelIdBySlackId?: ReadonlyMap<string, string>;
}

/** Picks the most human of the several names a Slack user record may carry. */
function displayNameOf(slackUser: SlackUser, fallback: string): string {
  return (
    slackUser.real_name ??
    slackUser.profile?.real_name ??
    slackUser.name ??
    fallback
  );
}

/**
 * Matches Slack accounts to nochat accounts, creating placeholders for the rest.
 *
 * Nobody is dropped. Dropping an unmatched account would turn their messages into
 * "unknown user" and quietly damage every conversation they took part in, which is
 * precisely the history somebody migrated in order to keep.
 */
function resolveUsers(options: ImportPlanOptions): {
  users: ResolvedUser[];
  userIdBySlackId: Map<string, string>;
  displayNameBySlackId: Map<string, string>;
} {
  const users: ResolvedUser[] = [];
  const userIdBySlackId = new Map<string, string>();
  const displayNameBySlackId = new Map<string, string>();

  for (const slackUser of options.slackUsers) {
    const slackId = slackUser.id;
    if (slackId === undefined || slackId.length === 0) continue;

    const displayName = displayNameOf(slackUser, slackId);
    displayNameBySlackId.set(slackId, displayName);

    const email = slackUser.profile?.email?.toLowerCase();
    const matched =
      email === undefined ? undefined : options.nochatUserIdByEmail.get(email);
    const nochatId = matched ?? slackPlaceholderId(slackId);

    users.push({
      slackId,
      nochatId,
      isPlaceholder: matched === undefined,
      displayName,
    });
    userIdBySlackId.set(slackId, nochatId);
  }

  return { users, userIdBySlackId, displayNameBySlackId };
}

/** Maps a conversation's Slack member ids onto nochat ids, dropping any unknown. */
function mapMemberIds(
  conversation: SlackConversation,
  userIdBySlackId: ReadonlyMap<string, string>,
): string[] {
  const memberIds: string[] = [];
  for (const slackMemberId of conversation.members ?? []) {
    const mapped = userIdBySlackId.get(slackMemberId);
    if (mapped !== undefined) memberIds.push(mapped);
  }
  return memberIds;
}

/** Builds one channel plan from a Slack conversation. */
function planConversation(
  conversation: SlackConversation,
  slackId: string,
  kind: ImportedChannelKind,
  nochatId: string,
  userIdBySlackId: ReadonlyMap<string, string>,
): ChannelPlan {
  return {
    slackId,
    nochatId,
    kind,
    // A direct conversation has no name in the export. Falling back to the Slack id keeps
    // the record valid; the interface shows participant names for these anyway.
    name: conversation.name ?? slackId,
    ...(conversation.topic?.value === undefined
      ? {}
      : { topic: conversation.topic.value }),
    ...(conversation.purpose?.value === undefined
      ? {}
      : { purpose: conversation.purpose.value }),
    archived: conversation.is_archived === true,
    memberIds: mapMemberIds(conversation, userIdBySlackId),
    createdAt:
      conversation.created === undefined
        ? Date.now()
        : conversation.created * MILLIS_PER_SECOND,
  };
}

/** Maps one tier of Slack conversations onto channel plans. */
function planConversations(
  conversations: readonly SlackConversation[] | undefined,
  kind: ImportedChannelKind,
  userIdBySlackId: ReadonlyMap<string, string>,
  existingChannelIdBySlackId: ReadonlyMap<string, string> | undefined,
  into: { channels: ChannelPlan[]; channelIdBySlackId: Map<string, string> },
): void {
  for (const conversation of conversations ?? []) {
    const slackId = conversation.id;
    if (slackId === undefined || slackId.length === 0) continue;

    // Reusing an existing id is what makes a re-run update the same channel rather than
    // create a twin beside it.
    const nochatId = existingChannelIdBySlackId?.get(slackId) ?? generateId();

    into.channels.push(
      planConversation(conversation, slackId, kind, nochatId, userIdBySlackId),
    );
    into.channelIdBySlackId.set(slackId, nochatId);
  }
}

/** Builds the plan for an import. */
export function buildImportPlan(options: ImportPlanOptions): ImportPlan {
  const { users, userIdBySlackId, displayNameBySlackId } = resolveUsers(options);

  const accumulator = {
    channels: [] as ChannelPlan[],
    channelIdBySlackId: new Map<string, string>(),
  };

  planConversations(
    options.publicChannels,
    CHANNEL_KIND_VALUES.public,
    userIdBySlackId,
    options.existingChannelIdBySlackId,
    accumulator,
  );
  planConversations(
    options.privateChannels,
    CHANNEL_KIND_VALUES.private,
    userIdBySlackId,
    options.existingChannelIdBySlackId,
    accumulator,
  );
  planConversations(
    options.directMessages,
    CHANNEL_KIND_VALUES.direct,
    userIdBySlackId,
    options.existingChannelIdBySlackId,
    accumulator,
  );
  planConversations(
    options.groupDirectMessages,
    CHANNEL_KIND_VALUES.groupDirect,
    userIdBySlackId,
    options.existingChannelIdBySlackId,
    accumulator,
  );

  return {
    organizationId: options.organizationId,
    users,
    channels: accumulator.channels,
    maps: {
      users: userIdBySlackId,
      channels: accumulator.channelIdBySlackId,
      userNames: displayNameBySlackId,
    },
  };
}

/**
 * Reports what will and will not migrate.
 *
 * Which reference files an archive contains reveals the source workspace's plan. Free
 * and Pro export public channels only; private channels need Business+ with an approved
 * application, and direct messages effectively need Enterprise Grid with Discovery API
 * access. Telling somebody after the fact that their direct messages were never in the
 * archive is a bad experience, so this runs before anything is written.
 */
export function buildPreflight(
  plan: ImportPlan,
  present: { privateChannels: boolean; directMessages: boolean },
): ImportPreflight {
  const scope: ImportScope = present.directMessages
    ? 'everything_including_dms'
    : present.privateChannels
      ? 'public_and_private_channels'
      : 'public_channels_only';

  const matchedUserCount = plan.users.filter((user) => !user.isPlaceholder).length;
  const unmatchedUserCount = plan.users.length - matchedUserCount;

  const warnings: string[] = [];
  if (scope === 'public_channels_only') {
    warnings.push(MIGRATION_WARNINGS.publicChannelsOnly);
  } else if (scope === 'public_and_private_channels') {
    warnings.push(MIGRATION_WARNINGS.noDirectMessages);
  }
  if (unmatchedUserCount > 0) {
    warnings.push(MIGRATION_WARNINGS.unmatchedUsers(unmatchedUserCount));
  }

  const isNamedChannel = (channel: ChannelPlan): boolean =>
    channel.kind === CHANNEL_KIND_VALUES.public ||
    channel.kind === CHANNEL_KIND_VALUES.private;

  return {
    scope,
    userCount: plan.users.length,
    channelCount: plan.channels.filter(isNamedChannel).length,
    directMessageCount: plan.channels.filter(
      (channel) => !isNamedChannel(channel),
    ).length,
    matchedUserCount,
    unmatchedUserCount,
    warnings,
  };
}
