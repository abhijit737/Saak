import { describe, expect, it } from 'vitest';

import { translateSlackText, unescapeSlackText, type IdMaps } from './mrkdwn';

/**
 * These cases intentionally mirror `slack_mrkdwn_test.dart` in nochat_core. The
 * two implementations sit either side of the import boundary: this one writes
 * bodies, the Dart one renders them. A divergence would surface as migrated
 * history displaying raw markup, which no test on either side would catch alone.
 */
const maps: IdMaps = {
  users: new Map([
    ['U024BE7LH', 'nc_alice'],
    ['U099', 'nc_bob'],
  ]),
  channels: new Map([['C024BE7LR', 'nc_general']]),
  userNames: new Map([['U777', 'Carol Diaz']]),
};

describe('mentions', () => {
  it('rewrites a user mention to the mapped nochat id', () => {
    expect(translateSlackText('hey <@U024BE7LH> look at this', maps)).toBe(
      'hey <@nc_alice> look at this',
    );
  });

  it('keeps the label when a user cannot be mapped', () => {
    expect(translateSlackText('thanks <@U555|carol>', maps)).toBe('thanks @carol');
  });

  it('falls back to a known display name when there is no label', () => {
    // Someone who has left the company still reads as a person rather than as an
    // opaque Slack id.
    expect(translateSlackText('ping <@U777>', maps)).toBe('ping @Carol Diaz');
  });

  it('falls back to the raw id when nothing else is known', () => {
    expect(translateSlackText('ping <@U888>', maps)).toBe('ping @U888');
  });

  it('rewrites a channel mention to the mapped channel', () => {
    expect(translateSlackText('see <#C024BE7LR|general>', maps)).toBe(
      'see <#nc_general|general>',
    );
  });

  it('degrades an unmapped channel to plain text', () => {
    expect(translateSlackText('see <#C999|random>', maps)).toBe('see #random');
  });

  it('preserves broadcast mentions', () => {
    expect(translateSlackText('<!here> standup', maps)).toBe('<!here> standup');
    expect(translateSlackText('<!channel> ship it', maps)).toBe('<!channel> ship it');
  });

  it('renders a user group mention using its label', () => {
    expect(
      translateSlackText('<!subteam^S0614TZR7|@design-team> review please', maps),
    ).toBe('@design-team review please');
  });
});

describe('links', () => {
  it('unwraps a bare link', () => {
    expect(translateSlackText('docs at <https://example.com/a>', maps)).toBe(
      'docs at https://example.com/a',
    );
  });

  it('converts a labelled link to markdown', () => {
    expect(translateSlackText('<https://example.com|our site>', maps)).toBe(
      '[our site](https://example.com)',
    );
  });

  it('collapses an email link to the bare address', () => {
    expect(translateSlackText('<mailto:a@b.com|a@b.com>', maps)).toBe('a@b.com');
  });

  it('keeps a labelled email link as a link', () => {
    expect(translateSlackText('<mailto:a@b.com|email Alice>', maps)).toBe(
      '[email Alice](mailto:a@b.com)',
    );
  });

  it('unescapes entities inside a url', () => {
    expect(translateSlackText('<https://example.com/s?a=1&amp;b=2>', maps)).toBe(
      'https://example.com/s?a=1&b=2',
    );
  });
});

describe('escaping', () => {
  it('unescapes the entities Slack introduces', () => {
    expect(translateSlackText('if a &lt; b &amp;&amp; b &gt; c', maps)).toBe(
      'if a < b && b > c',
    );
  });

  it('does not decode an escaped entity twice', () => {
    // A user who literally typed "&lt;" is stored by Slack as "&amp;lt;".
    // Decoding that to "<" would turn their text into markup.
    expect(translateSlackText('type &amp;lt; here', maps)).toBe('type &lt; here');
  });

  it('leaves an empty body empty', () => {
    expect(translateSlackText('', maps)).toBe('');
  });

  it('handles text with no entities at all', () => {
    expect(translateSlackText('just plain words', maps)).toBe('just plain words');
  });

  it('unescapes independently of the translator', () => {
    expect(unescapeSlackText('&lt;b&gt; &amp; &lt;/b&gt;')).toBe('<b> & </b>');
  });
});

describe('regex state', () => {
  it('does not leak match position between calls', () => {
    // The entity pattern is a module-level global regex. Using exec in a loop
    // would carry lastIndex across calls, so the second message in a channel
    // would silently lose its first mention.
    const first = translateSlackText('<@U024BE7LH> one', maps);
    const second = translateSlackText('<@U024BE7LH> two', maps);
    expect(first).toBe('<@nc_alice> one');
    expect(second).toBe('<@nc_alice> two');
  });

  it('handles many entities in one body', () => {
    expect(
      translateSlackText(
        '<@U024BE7LH> <@U099> <#C024BE7LR|general> <!here> <https://a.test|a>',
        maps,
      ),
    ).toBe('<@nc_alice> <@nc_bob> <#nc_general|general> <!here> [a](https://a.test)');
  });
});
