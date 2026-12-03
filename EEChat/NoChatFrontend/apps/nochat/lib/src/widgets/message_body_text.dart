/// Renders a stored message body.
///
/// This is what determines whether migrated Slack history reads as conversation
/// or as `<@U024BE7LH> can you look at <#C024BE7LR|general>`. The body format is
/// parsed by `nochat_core`, so notification previews and search snippets
/// interpret it identically.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:nochat_core/nochat_core.dart';

/// Markdown links and bare URLs come from [Patterns] so search snippets and the
/// message list interpret a body identically.

class MessageBodyText extends StatelessWidget {
  const MessageBodyText({
    required this.body,
    required this.memberNames,
    required this.channelNames,
    this.onUserTap,
    this.onChannelTap,
    this.onLinkTap,
    this.style,
    super.key,
  });

  final String body;

  /// User id to display name. Includes the deactivated placeholders created by a
  /// Slack import, which is what keeps a mention of a departed colleague readable
  /// instead of showing a raw id.
  final Map<String, String> memberNames;

  final Map<String, String> channelNames;

  final void Function(String userId)? onUserTap;
  final void Function(String channelId)? onChannelTap;
  final void Function(String url)? onLinkTap;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle = style ?? theme.textTheme.bodyMedium!;

    return SelectableText.rich(
      TextSpan(
        style: baseStyle,
        children: _buildSpans(context, baseStyle),
      ),
    );
  }

  List<InlineSpan> _buildSpans(BuildContext context, TextStyle baseStyle) {
    final theme = Theme.of(context);
    final mentionStyle = baseStyle.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.w600,
    );
    final linkStyle = baseStyle.copyWith(
      color: theme.colorScheme.primary,
      decoration: TextDecoration.underline,
      decorationColor: theme.colorScheme.primary,
    );
    final broadcastStyle = baseStyle.copyWith(
      color: theme.colorScheme.error,
      fontWeight: FontWeight.w700,
    );

    final spans = <InlineSpan>[];

    for (final span in parseMessageBody(body)) {
      switch (span) {
        case TextSpanNode(:final text):
          spans.addAll(_buildTextSpans(text, baseStyle, linkStyle));

        case UserMentionSpan(:final userId, :final label):
          // Prefer the current display name over whatever label was stored, so a
          // rename is reflected in old messages rather than freezing the name as
          // it was when the message was written.
          final name = memberNames[userId] ?? label ?? userId;
          spans.add(
            TextSpan(
              text: '@$name',
              style: mentionStyle,
              recognizer: onUserTap == null
                  ? null
                  : (TapGestureRecognizer()..onTap = () => onUserTap!(userId)),
            ),
          );

        case ChannelMentionSpan(:final channelId, :final name):
          final label = channelNames[channelId] ?? name ?? channelId;
          spans.add(
            TextSpan(
              text: '#$label',
              style: mentionStyle,
              recognizer: onChannelTap == null
                  ? null
                  : (TapGestureRecognizer()
                      ..onTap = () => onChannelTap!(channelId)),
            ),
          );

        case BroadcastMentionSpan(:final keyword):
          spans.add(TextSpan(text: '@$keyword', style: broadcastStyle));

        case LinkSpan(:final url, :final label):
          spans.add(
            TextSpan(
              text: label ?? url,
              style: linkStyle,
              recognizer: onLinkTap == null
                  ? null
                  : (TapGestureRecognizer()..onTap = () => onLinkTap!(url)),
            ),
          );
      }
    }

    return spans;
  }

  /// Turns plain text into spans, promoting links as it goes.
  ///
  /// Both markdown links (which the Slack importer produces for labelled links)
  /// and bare URLs are recognised, because a migrated workspace contains plenty
  /// of both.
  List<InlineSpan> _buildTextSpans(
    String text,
    TextStyle baseStyle,
    TextStyle linkStyle,
  ) {
    final spans = <InlineSpan>[];
    var cursor = 0;

    void addLink(String label, String url) {
      spans.add(
        TextSpan(
          text: label,
          style: linkStyle,
          recognizer: onLinkTap == null
              ? null
              : (TapGestureRecognizer()..onTap = () => onLinkTap!(url)),
        ),
      );
    }

    // Markdown links are matched first. A bare-URL pass over the same text would
    // otherwise match the URL inside `[label](url)` and split the markdown apart.
    for (final match in Patterns.markdownLink.allMatches(text)) {
      _addPlainWithBareUrls(
        spans,
        text.substring(cursor, match.start),
        baseStyle,
        linkStyle,
        addLink,
      );
      addLink(match.group(1)!, match.group(2)!);
      cursor = match.end;
    }
    _addPlainWithBareUrls(
      spans,
      text.substring(cursor),
      baseStyle,
      linkStyle,
      addLink,
    );

    return spans;
  }

  void _addPlainWithBareUrls(
    List<InlineSpan> spans,
    String text,
    TextStyle baseStyle,
    TextStyle linkStyle,
    void Function(String label, String url) addLink,
  ) {
    if (text.isEmpty) return;
    var cursor = 0;
    for (final match in Patterns.bareUrl.allMatches(text)) {
      final before = text.substring(cursor, match.start);
      if (before.isNotEmpty) spans.add(TextSpan(text: before, style: baseStyle));
      final url = match.group(0)!;
      addLink(url, url);
      cursor = match.end;
    }
    final remainder = text.substring(cursor);
    if (remainder.isNotEmpty) {
      spans.add(TextSpan(text: remainder, style: baseStyle));
    }
  }
}
