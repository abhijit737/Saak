/**
 * Builds the keyword list stored on a search-index document.
 *
 * Firestore has no substring query. Tokens let the callable use
 * `array-contains` on the first significant word and then filter the phrase
 * in memory. Markup is stripped so `<@userId>` does not become a token soup.
 */

import { SEARCH_LIMITS } from '../constants/limits';

const MARKUP = /<[^>]+>/g;
const SPLITTER = /[^a-z0-9_+]+/g;

/** Distinct lowercase tokens of at least two characters. */
export function tokenizeMessageBody(body: string): string[] {
  const plain = body.toLowerCase().replace(MARKUP, ' ');
  const seen = new Set<string>();
  for (const part of plain.split(SPLITTER)) {
    if (part.length < 2) continue;
    seen.add(part);
    if (seen.size >= SEARCH_LIMITS.maxTokens) break;
  }
  return [...seen];
}
