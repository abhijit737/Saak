/**
 * Slack `mrkdwn` to nochat body format.
 *
 * Mirrors `nochat_core/lib/src/slack/slack_mrkdwn.dart`. The Dart copy parses stored bodies
 * for display; this copy runs during import and produces them. Both are covered by the same
 * cases, in `mrkdwn.test.ts` here and `slack_mrkdwn_test.dart` there, because a divergence
 * would show up as history rendering as raw markup rather than as an error anybody would
 * notice.
 *
 * Getting this wrong is the difference between imported history reading like conversation
 * and reading like `<@U024BE7LH> look at <#C024BE7LR|general>`.
 */

/**
 * Sigils introducing a mention in both Slack's syntax and ours.
 *
 * The two formats happen to use the same three characters, so one set serves for reading
 * and writing.
 */
const SIGILS = {
  /** A user mention. */
  user: '@',
  /** A channel mention. */
  channel: '#',
  /** A broadcast such as `@here`. */
  broadcast: '!',
} as const;

/** Separator between target and label inside a Slack control sequence. */
const LABEL_SEPARATOR = '|';

/**
 * Slack's angle-bracket control sequences.
 *
 * Slack escapes every literal `<`, `>` and `&` a user typed, so any remaining unescaped
 * `<...>` is a control sequence and can be matched unambiguously.
 */
const SLACK_ENTITY = /<([^<>]*)>/g;

/** Prefix Slack uses for a user group mention, as in `!subteam^S012345`. */
const SUBTEAM_PREFIX = 'subteam';

/** Label used for a user group mention that carries no usable label of its own. */
const UNNAMED_GROUP_LABEL = '@group';

/** The scheme Slack uses for email links. */
const MAILTO_SCHEME = 'mailto:';

/** Broadcast keywords nochat recognises. */
const BROADCAST_KEYWORDS: ReadonlySet<string> = new Set([
  'here',
  'channel',
  'everyone',
]);

/** Lookup tables for translating identifiers inside a message body. */
export interface IdMaps {
  /** Slack user id to nochat user id. */
  readonly users: ReadonlyMap<string, string>;

  /** Slack channel id to nochat channel id. */
  readonly channels: ReadonlyMap<string, string>;

  /**
   * Slack user id to display name.
   *
   * Used when a mention cannot be mapped to an account, so the sentence still names a
   * person rather than showing a raw Slack id.
   */
  readonly userNames: ReadonlyMap<string, string>;
}

/**
 * Reverses Slack's HTML escaping.
 *
 * Order matters. `&amp;` must be replaced last: otherwise `&amp;lt;`, which is a literal
 * "&lt;" that somebody typed, would decode all the way to `<` and could then be mistaken
 * for markup.
 */
export function unescapeSlackText(input: string): string {
  return input
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&amp;/g, '&');
}

/** Whether a label captured from a control sequence is usable. */
function hasLabel(label: string | undefined): label is string {
  return label !== undefined && label.length > 0;
}

/** Translates a user mention. */
function translateUserMention(
  slackUserId: string,
  label: string | undefined,
  maps: IdMaps,
): string {
  const mapped = maps.users.get(slackUserId);
  if (mapped !== undefined) return `<${SIGILS.user}${mapped}>`;

  // An unmatched mention is expected: people leave companies and their messages remain.
  const name = hasLabel(label) ? label : maps.userNames.get(slackUserId);
  return hasLabel(name)
    ? `${SIGILS.user}${name}`
    : `${SIGILS.user}${slackUserId}`;
}

/** Translates a channel mention. */
function translateChannelMention(
  slackChannelId: string,
  label: string | undefined,
  maps: IdMaps,
): string {
  const name = hasLabel(label) ? label : slackChannelId;
  const mapped = maps.channels.get(slackChannelId);
  return mapped === undefined
    ? `${SIGILS.channel}${name}`
    : `<${SIGILS.channel}${mapped}${LABEL_SEPARATOR}${name}>`;
}

/** Translates `<!here>`, `<!subteam^S123|@team>` and similar. */
function translateBroadcast(keyword: string, label: string | undefined): string {
  // nochat has no user group concept, so the label Slack supplied is the best available
  // rendering.
  if (keyword.startsWith(SUBTEAM_PREFIX)) {
    return hasLabel(label) ? label : UNNAMED_GROUP_LABEL;
  }
  if (BROADCAST_KEYWORDS.has(keyword)) {
    return `<${SIGILS.broadcast}${keyword}>`;
  }
  return label ?? `${SIGILS.user}${keyword}`;
}

/** Translates a link entity into either a bare URL or markdown. */
function translateLink(target: string, label: string | undefined): string {
  const url = unescapeSlackText(target);
  if (!hasLabel(label) || label === target) return url;

  // Slack writes email links as `<mailto:a@b.com|a@b.com>`, where the label is the address
  // and the target differs only by the scheme. A markdown link there would show the reader
  // "[a@b.com](mailto:a@b.com)".
  if (url.startsWith(MAILTO_SCHEME) && url.slice(MAILTO_SCHEME.length) === label) {
    return label;
  }
  return `[${unescapeSlackText(label)}](${url})`;
}

/** Translates the inside of one `<...>` control sequence. */
function translateEntity(inner: string, maps: IdMaps): string {
  const separator = inner.indexOf(LABEL_SEPARATOR);
  const target = separator >= 0 ? inner.slice(0, separator) : inner;
  const label = separator >= 0 ? inner.slice(separator + 1) : undefined;

  if (target.startsWith(SIGILS.user)) {
    return translateUserMention(target.slice(1), label, maps);
  }
  if (target.startsWith(SIGILS.channel)) {
    return translateChannelMention(target.slice(1), label, maps);
  }
  if (target.startsWith(SIGILS.broadcast)) {
    return translateBroadcast(target.slice(1), label);
  }
  return translateLink(target, label);
}

/** Translates one Slack message's text into a nochat body. */
export function translateSlackText(slackText: string, maps: IdMaps): string {
  if (slackText.length === 0) return '';

  let output = '';
  let cursor = 0;

  // `matchAll` rather than `exec` in a loop, so the shared `lastIndex` on the module-level
  // global regex cannot leak state between calls. That bug would make the same input
  // translate differently on alternate invocations, which is close to undebuggable in an
  // import of a hundred thousand messages.
  for (const match of slackText.matchAll(SLACK_ENTITY)) {
    const start = match.index;
    // Text between entities is user-typed and still HTML-escaped by Slack.
    output += unescapeSlackText(slackText.slice(cursor, start));
    output += translateEntity(match[1] ?? '', maps);
    cursor = start + match[0].length;
  }
  output += unescapeSlackText(slackText.slice(cursor));
  return output;
}
