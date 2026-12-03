/**
 * Shapes found in a Slack workspace export.
 *
 * These are hand-written rather than taken from a published type package because
 * an export archive is not the same as an API response: fields the API always
 * returns are frequently absent from an export, and everything here is therefore
 * optional and validated at the point of use.
 */

export interface SlackProfile {
  readonly real_name?: string;
  readonly email?: string;
  readonly image_192?: string;
  readonly image_72?: string;
}

export interface SlackUser {
  readonly id?: string;
  readonly name?: string;
  readonly real_name?: string;
  readonly deleted?: boolean;
  readonly is_bot?: boolean;
  readonly is_admin?: boolean;
  readonly is_owner?: boolean;
  readonly profile?: SlackProfile;
}

export interface SlackTextValue {
  readonly value?: string;
}

export interface SlackConversation {
  readonly id?: string;
  readonly name?: string;
  readonly created?: number;
  readonly is_archived?: boolean;
  readonly topic?: SlackTextValue;
  readonly purpose?: SlackTextValue;
  readonly members?: readonly string[];
}

export interface SlackFile {
  readonly id?: string;
  readonly name?: string;
  readonly title?: string;
  readonly mimetype?: string;
  readonly size?: number;
  readonly mode?: string;
  readonly is_external?: boolean;
  readonly url_private?: string;
  readonly url_private_download?: string;
}

export interface SlackReaction {
  readonly name?: string;
  readonly users?: readonly string[];
}

export interface SlackMessage {
  readonly type?: string;
  readonly subtype?: string;
  readonly ts?: string;
  readonly user?: string;
  readonly bot_id?: string;
  readonly username?: string;
  readonly text?: string;
  readonly thread_ts?: string;
  readonly edited?: { readonly ts?: string };
  readonly reactions?: readonly SlackReaction[];
  readonly files?: readonly SlackFile[];
}

/** Which conversation kinds a given archive actually contains. */
export type ImportScope =
  | 'public_channels_only'
  | 'public_and_private_channels'
  | 'everything_including_dms';

export interface ImportPreflight {
  readonly scope: ImportScope;
  readonly userCount: number;
  readonly channelCount: number;
  readonly directMessageCount: number;
  readonly matchedUserCount: number;
  readonly unmatchedUserCount: number;
  readonly warnings: readonly string[];
}

export interface ImportProgress {
  readonly status: 'preflight' | 'running' | 'completed' | 'failed';
  readonly channelsDone: number;
  readonly channelsTotal: number;
  readonly messagesImported: number;
  readonly filesCopied: number;
  readonly filesSkipped: number;
  readonly startedAt: number;
  readonly finishedAt?: number;
  readonly error?: string;
}

/**
 * Slack subtypes that represent generated events rather than something a person
 * typed. Importing these verbatim fills a migrated channel with "X has joined
 * the channel" noise, which buries the actual conversation.
 *
 * They are recorded with a `sub` marker instead of being discarded, so the client
 * can render them quietly or hide them, and so a channel's history is not
 * silently missing events somebody may be looking for.
 */
export const SYSTEM_SUBTYPES: ReadonlySet<string> = new Set([
  'channel_join',
  'channel_leave',
  'channel_topic',
  'channel_purpose',
  'channel_name',
  'channel_archive',
  'channel_unarchive',
  'group_join',
  'group_leave',
  'group_topic',
  'group_purpose',
  'group_name',
  'group_archive',
  'group_unarchive',
  'pinned_item',
  'unpinned_item',
  'bot_add',
  'bot_remove',
  'reminder_add',
]);

export function isSystemSubtype(subtype: string | undefined): boolean {
  return subtype !== undefined && SYSTEM_SUBTYPES.has(subtype);
}
