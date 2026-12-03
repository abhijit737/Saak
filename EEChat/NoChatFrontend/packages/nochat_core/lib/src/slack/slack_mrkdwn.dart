/// Translation between Slack's `mrkdwn` and nochat's message body format.
///
/// Getting this wrong is the difference between imported history reading like
/// conversation and reading like `<@U024BE7LH> look at <#C024BE7LR|general>`.
///
/// The translating half is here for reference and for tests, but only the server
/// runs it during an import. What the client genuinely needs is
/// [parseMessageBody], which turns a stored body into spans for display.
library;

import 'package:meta/meta.dart';

import '../constants/patterns.dart';
import '../constants/wire_values.dart';

/// A run of rendered content within a message body.
///
/// A sealed hierarchy rather than a tagged class, so that a `switch` over spans is
/// checked for exhaustiveness. Adding a span kind then becomes a compile error at
/// every renderer instead of a silently unhandled case.
@immutable
sealed class BodySpan {
  /// Const constructor for subclasses.
  const BodySpan();
}

/// Literal text.
@immutable
final class TextSpanNode extends BodySpan {
  /// Creates a text span.
  const TextSpanNode(this.text);

  /// The text to render.
  final String text;

  @override
  bool operator ==(Object other) => other is TextSpanNode && other.text == text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => 'Text(${text.replaceAll('\n', r'\n')})';
}

/// A mention of a specific person.
@immutable
final class UserMentionSpan extends BodySpan {
  /// Creates a user mention.
  const UserMentionSpan(this.userId, {this.label});

  /// The mentioned user's id.
  final String userId;

  /// Name captured when the message was written.
  ///
  /// A fallback only. A renderer should prefer the member's current name, so that a
  /// rename is reflected in old messages instead of being frozen as it was.
  final String? label;

  @override
  bool operator ==(Object other) =>
      other is UserMentionSpan && other.userId == userId && other.label == label;

  @override
  int get hashCode => Object.hash(userId, label);

  @override
  String toString() => 'User($userId)';
}

/// A mention of a channel.
@immutable
final class ChannelMentionSpan extends BodySpan {
  /// Creates a channel mention.
  const ChannelMentionSpan(this.channelId, {this.name});

  /// The mentioned channel's id.
  final String channelId;

  /// Channel name captured when the message was written.
  final String? name;

  @override
  bool operator ==(Object other) =>
      other is ChannelMentionSpan &&
      other.channelId == channelId &&
      other.name == name;

  @override
  int get hashCode => Object.hash(channelId, name);

  @override
  String toString() => 'Channel($channelId)';
}

/// A mention addressing everybody, as in `@here` or `@channel`.
@immutable
final class BroadcastMentionSpan extends BodySpan {
  /// Creates a broadcast mention.
  const BroadcastMentionSpan(this.keyword);

  /// One of [BroadcastKeywords].
  final String keyword;

  /// Whether the keyword is one nochat recognises.
  ///
  /// A body could contain an unrecognised keyword from a future release or a
  /// malformed import, and a renderer should show it as plain text rather than as
  /// something that appears to notify people.
  bool get isRecognised => BroadcastKeywords.all.contains(keyword);

  @override
  bool operator ==(Object other) =>
      other is BroadcastMentionSpan && other.keyword == keyword;

  @override
  int get hashCode => keyword.hashCode;

  @override
  String toString() => 'Broadcast($keyword)';
}

/// A hyperlink.
@immutable
final class LinkSpan extends BodySpan {
  /// Creates a link span.
  const LinkSpan(this.url, {this.label});

  /// The target URL.
  final String url;

  /// Text to display in place of the URL.
  final String? label;

  @override
  bool operator ==(Object other) =>
      other is LinkSpan && other.url == url && other.label == label;

  @override
  int get hashCode => Object.hash(url, label);

  @override
  String toString() => 'Link($url)';
}

/// Converts Slack `mrkdwn` into a nochat message body.
///
/// The output keeps a token syntax rather than being flattened to plain text, so a
/// migrated mention remains a real, clickable mention of a real person.
@immutable
class SlackMrkdwnTranslator {
  /// Creates a translator over the given identifier maps.
  const SlackMrkdwnTranslator({
    required this.userIdBySlackId,
    required this.channelIdBySlackId,
  });

  /// Slack user id to nochat user id.
  ///
  /// A missing entry is expected and handled: people leave companies, and their
  /// messages remain.
  final Map<String, String> userIdBySlackId;

  /// Slack channel id to nochat channel id.
  final Map<String, String> channelIdBySlackId;

  /// Label used when a user group mention has no usable label of its own.
  static const String _unnamedGroupLabel = '@group';

  /// The scheme Slack uses for email links.
  static const String _mailtoScheme = 'mailto:';

  /// Translates [slackText] into a nochat body.
  String translate(String slackText) {
    if (slackText.isEmpty) return '';

    final output = StringBuffer();
    var cursor = 0;

    for (final match in Patterns.slackEntity.allMatches(slackText)) {
      // Text between entities is user-typed and still HTML-escaped by Slack.
      output.write(unescapeSlackText(slackText.substring(cursor, match.start)));
      output.write(_translateEntity(match.group(1) ?? ''));
      cursor = match.end;
    }
    output.write(unescapeSlackText(slackText.substring(cursor)));
    return output.toString();
  }

  /// Translates the inside of one `<...>` control sequence.
  String _translateEntity(String inner) {
    final separator = inner.indexOf('|');
    final target = separator >= 0 ? inner.substring(0, separator) : inner;
    final label = separator >= 0 ? inner.substring(separator + 1) : null;
    final hasLabel = label != null && label.isNotEmpty;

    if (target.startsWith(BodyMarkup.userSigil)) {
      final slackId = target.substring(1);
      final mapped = userIdBySlackId[slackId];
      if (mapped != null) return BodyMarkup.userMention(mapped);
      // An unmatched author falls back to a readable name so the sentence still
      // makes sense, rather than showing a raw Slack id.
      return '${BodyMarkup.userSigil}${hasLabel ? label : slackId}';
    }

    if (target.startsWith(BodyMarkup.channelSigil)) {
      final slackId = target.substring(1);
      final mapped = channelIdBySlackId[slackId];
      final name = hasLabel ? label : slackId;
      if (mapped != null) return BodyMarkup.channelMention(mapped, name);
      return '${BodyMarkup.channelSigil}$name';
    }

    if (target.startsWith(BodyMarkup.broadcastSigil)) {
      return _translateBroadcast(target.substring(1), label);
    }

    return _translateLink(target, label);
  }

  /// Translates `<!here>`, `<!subteam^S123|@team>` and similar.
  String _translateBroadcast(String keyword, String? label) {
    final hasLabel = label != null && label.isNotEmpty;

    // User group mentions arrive as `!subteam^S012345`. nochat has no user group
    // concept, so the label Slack supplied is the best available rendering.
    if (keyword.startsWith('subteam')) {
      return hasLabel ? label : _unnamedGroupLabel;
    }
    if (BroadcastKeywords.all.contains(keyword)) {
      return BodyMarkup.broadcastMention(keyword);
    }
    return label ?? '${BodyMarkup.userSigil}$keyword';
  }

  /// Translates a link entity into either a bare URL or markdown.
  String _translateLink(String target, String? label) {
    final url = unescapeSlackText(target);
    if (label == null || label.isEmpty || label == target) return url;

    // Slack writes email links as `<mailto:a@b.com|a@b.com>`, where the label is
    // the address and the target differs only by the scheme. A markdown link there
    // would show the reader "[a@b.com](mailto:a@b.com)".
    if (url.startsWith(_mailtoScheme) &&
        url.substring(_mailtoScheme.length) == label) {
      return label;
    }
    return '[${unescapeSlackText(label)}]($url)';
  }

  /// Reverses Slack's HTML escaping.
  ///
  /// Order matters. `&amp;` must be replaced last: otherwise `&amp;lt;`, which is a
  /// literal "&lt;" that somebody typed, would decode all the way to `<` and could
  /// then be mistaken for markup.
  static String unescapeSlackText(String input) => input
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&');
}

/// Parses a stored nochat body into spans for rendering.
///
/// Kept in the domain package rather than in the interface so that notification
/// previews, search snippets and the message list all interpret a body identically.
List<BodySpan> parseMessageBody(String body) {
  if (body.isEmpty) return const [];

  final spans = <BodySpan>[];
  var cursor = 0;

  /// Appends text, merging with a preceding text span.
  ///
  /// Without merging, a body with several mentions produces a long run of
  /// one-character spans, each of which becomes a separate object in the rendered
  /// tree.
  void addText(String text) {
    if (text.isEmpty) return;
    if (spans.isNotEmpty && spans.last is TextSpanNode) {
      final previous = spans.removeLast() as TextSpanNode;
      spans.add(TextSpanNode('${previous.text}$text'));
    } else {
      spans.add(TextSpanNode(text));
    }
  }

  for (final match in Patterns.nochatEntity.allMatches(body)) {
    addText(body.substring(cursor, match.start));

    final sigil = match.group(1)!;
    final target = match.group(2)!;
    final label = match.group(3);

    switch (sigil) {
      case BodyMarkup.userSigil:
        spans.add(UserMentionSpan(target, label: label));
      case BodyMarkup.channelSigil:
        spans.add(ChannelMentionSpan(target, name: label));
      case BodyMarkup.broadcastSigil:
        spans.add(BroadcastMentionSpan(target));
      default:
        // Unreachable while the pattern only captures the three sigils above, but
        // present so that widening the pattern cannot silently drop content.
        addText(match.group(0)!);
    }
    cursor = match.end;
  }
  addText(body.substring(cursor));
  return spans;
}

/// Extracts the user ids mentioned in [body], for notification fan-out.
///
/// Run server-side before sending, so that muted and unsubscribed recipients are
/// filtered before delivery rather than after: a push that the device then discards
/// is paid for either way.
Set<String> mentionedUserIds(String body) => parseMessageBody(body)
    .whereType<UserMentionSpan>()
    .map((span) => span.userId)
    .toSet();

/// Whether [body] addresses the whole channel.
///
/// Needs different treatment from a direct mention: `@channel` in a busy channel is
/// the fastest way to make people turn notifications off altogether.
bool hasBroadcastMention(String body) =>
    parseMessageBody(body).any((span) => span is BroadcastMentionSpan);
