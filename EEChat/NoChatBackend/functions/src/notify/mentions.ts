/**
 * Mention extraction for push fan-out.
 *
 * Mirrors the Dart `mentionedUserIds` / `hasBroadcastMention` helpers so a
 * notification decision here matches what the client rendered.
 */

const USER_MENTION = /<@([0-9A-HJKMNP-TV-Z]{26})>/g;
const BROADCAST = /<!(channel|here|everyone)>/;

/** Distinct user ids mentioned in a stored message body. */
export function mentionedUserIds(body: string): string[] {
  const ids = new Set<string>();
  for (const match of body.matchAll(USER_MENTION)) {
    const id = match[1];
    if (id !== undefined) ids.add(id);
  }
  return [...ids];
}

/** True when the body addresses the whole channel. */
export function hasBroadcastMention(body: string): boolean {
  return BROADCAST.test(body);
}
