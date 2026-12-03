import 'package:nochat_core/nochat_core.dart';
import 'package:test/test.dart';

void main() {
  const translator = SlackMrkdwnTranslator(
    userIdBySlackId: {'U024BE7LH': 'nc_alice', 'U099': 'nc_bob'},
    channelIdBySlackId: {'C024BE7LR': 'nc_general'},
  );

  group('mentions', () {
    test('rewrites a user mention to the mapped nochat id', () {
      expect(
        translator.translate('hey <@U024BE7LH> look at this'),
        'hey <@nc_alice> look at this',
      );
    });

    test('keeps the label when a user cannot be mapped', () {
      // People leave companies and their messages remain. The mention must
      // still read as a name rather than as a raw Slack id.
      expect(
        translator.translate('thanks <@U777|carol>'),
        'thanks @carol',
      );
    });

    test('falls back to the raw id when there is no label either', () {
      expect(translator.translate('ping <@U777>'), 'ping @U777');
    });

    test('rewrites a channel mention to the mapped channel', () {
      expect(
        translator.translate('see <#C024BE7LR|general>'),
        'see <#nc_general|general>',
      );
    });

    test('degrades an unmapped channel to plain text', () {
      expect(translator.translate('see <#C999|random>'), 'see #random');
    });

    test('preserves broadcast mentions', () {
      expect(translator.translate('<!here> standup'), '<!here> standup');
      expect(translator.translate('<!channel> ship it'), '<!channel> ship it');
    });

    test('renders a user group mention using its label', () {
      // nochat has no user-group concept, so the readable label is the best
      // available representation.
      expect(
        translator.translate('<!subteam^S0614TZR7|@design-team> review please'),
        '@design-team review please',
      );
    });
  });

  group('links', () {
    test('unwraps a bare link', () {
      expect(
        translator.translate('docs at <https://example.com/a>'),
        'docs at https://example.com/a',
      );
    });

    test('converts a labelled link to markdown', () {
      expect(
        translator.translate('<https://example.com|our site>'),
        '[our site](https://example.com)',
      );
    });

    test('collapses an email link to the bare address', () {
      expect(translator.translate('<mailto:a@b.com|a@b.com>'), 'a@b.com');
    });

    test('keeps a labelled email link as a link', () {
      expect(
        translator.translate('<mailto:a@b.com|email Alice>'),
        '[email Alice](mailto:a@b.com)',
      );
    });

    test('unescapes entities inside a url', () {
      expect(
        translator.translate('<https://example.com/s?a=1&amp;b=2>'),
        'https://example.com/s?a=1&b=2',
      );
    });
  });

  group('escaping', () {
    test('unescapes the entities Slack introduces', () {
      expect(
        translator.translate('if a &lt; b &amp;&amp; b &gt; c'),
        'if a < b && b > c',
      );
    });

    test('does not decode an escaped entity twice', () {
      // A user who literally typed "&lt;" is stored by Slack as "&amp;lt;".
      // Decoding that to "<" would turn their text into markup.
      expect(translator.translate('type &amp;lt; here'), 'type &lt; here');
    });

    test('leaves an empty body empty', () {
      expect(translator.translate(''), '');
    });

    test('handles text with no entities at all', () {
      expect(translator.translate('just plain words'), 'just plain words');
    });
  });

  group('body parsing for display', () {
    test('splits a body into text and mention spans', () {
      final spans = parseMessageBody('hey <@nc_alice> and <@nc_bob> ship it');
      expect(spans, [
        const TextSpanNode('hey '),
        const UserMentionSpan('nc_alice'),
        const TextSpanNode(' and '),
        const UserMentionSpan('nc_bob'),
        const TextSpanNode(' ship it'),
      ]);
    });

    test('merges adjacent text runs', () {
      final spans = parseMessageBody('all plain text here');
      expect(spans.length, 1);
      expect(spans.single, isA<TextSpanNode>());
    });

    test('recognises a channel mention with its display name', () {
      final spans = parseMessageBody('see <#nc_general|general>');
      final mention = spans.last as ChannelMentionSpan;
      expect(mention.channelId, 'nc_general');
      expect(mention.name, 'general');
    });

    test('collects mentioned user ids for notification fan-out', () {
      expect(
        mentionedUserIds('<@nc_alice> and <@nc_bob> and <@nc_alice> again'),
        {'nc_alice', 'nc_bob'},
      );
    });

    test('detects a broadcast mention', () {
      expect(hasBroadcastMention('<!channel> everyone read this'), isTrue);
      expect(hasBroadcastMention('just <@nc_alice>'), isFalse);
    });

    test('an empty body yields no spans', () {
      expect(parseMessageBody(''), isEmpty);
    });
  });

  group('translate then parse', () {
    test('a Slack mention survives the full round trip as a real mention', () {
      // The end-to-end property that matters for migration: history imported
      // from Slack renders as conversation, not as markup.
      final body = translator.translate(
        'morning <@U024BE7LH>, see <#C024BE7LR|general> and '
        '<https://example.com|the doc>',
      );
      final spans = parseMessageBody(body);
      expect(spans.whereType<UserMentionSpan>().single.userId, 'nc_alice');
      expect(
        spans.whereType<ChannelMentionSpan>().single.channelId,
        'nc_general',
      );
      expect(body, contains('[the doc](https://example.com)'));
    });
  });
}
