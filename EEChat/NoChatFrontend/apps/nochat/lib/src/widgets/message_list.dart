/// The message list.
///
/// Two behaviours here are specifically about making a migrated workspace usable.
/// History is paged backwards rather than loaded whole, because a migrated channel
/// routinely holds tens of thousands of messages. And imported messages are marked
/// so that somebody who has just migrated can tell at a glance what came across.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:nochat_core/nochat_core.dart';
import 'package:nochat_data/nochat_data.dart';

import '../constants/constants.dart';
import 'message_body_text.dart';

class MessageList extends StatefulWidget {
  const MessageList({
    required this.repository,
    required this.organizationId,
    required this.channel,
    required this.authority,
    required this.memberNames,
    required this.channelNames,
    this.onChannelTap,
    this.threadRootId,
    this.onOpenThread,
    this.onEdit,
    this.onDelete,
    this.onReact,
    this.onOpenAttachment,
    super.key,
  });

  final ChatRepository repository;
  final String organizationId;
  final Channel channel;
  final Authority authority;
  final Map<String, String> memberNames;
  final Map<String, String> channelNames;
  final void Function(String channelId)? onChannelTap;
  final String? threadRootId;
  final void Function(Message message)? onOpenThread;
  final void Function(Message message)? onEdit;
  final void Function(Message message)? onDelete;
  final void Function(Message message, String emoji)? onReact;
  final void Function(Attachment attachment)? onOpenAttachment;

  @override
  State<MessageList> createState() => _MessageListState();
}

class _MessageListState extends State<MessageList> {
  final ScrollController _scrollController = ScrollController();

  /// History loaded by scrolling back, oldest first. Held separately from the live
  /// tail so that a new message arriving does not discard pages already fetched.
  final List<Message> _olderMessages = [];

  bool _loadingOlder = false;
  bool _hasMoreOlder = true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(MessageList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.channel.id != widget.channel.id) {
      // Switching channels has to reset paging state. Carrying it over would show
      // one channel's history above another channel's messages.
      _olderMessages.clear();
      _hasMoreOlder = true;
      _loadingOlder = false;
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    // The list is reversed, so `maxScrollExtent` is the *oldest* end. Loading
    // starts 400 pixels early so history is usually already there by the time the
    // top of the viewport reaches it.
    final position = _scrollController.position;
    if (position.pixels >=
        position.maxScrollExtent - PagingLimits.loadMoreThresholdPixels) {
      _loadOlder();
    }
  }

  Future<void> _loadOlder({String? anchorId}) async {
    if (_loadingOlder || !_hasMoreOlder) return;
    final anchor = anchorId ?? _oldestLoadedId;
    if (anchor == null) return;

    setState(() => _loadingOlder = true);
    try {
      final page = await widget.repository.loadOlderMessages(
        widget.organizationId,
        widget.channel.id,
        beforeMessageId: anchor,
      );
      if (!mounted) return;
      setState(() {
        _olderMessages.insertAll(0, page.messages);
        _hasMoreOlder = page.hasMore;
      });
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  /// The oldest id currently rendered, used as the anchor for the next page back.
  String? get _oldestLoadedId =>
      _olderMessages.isNotEmpty ? _olderMessages.first.id : _liveOldestId;

  /// Tracks the oldest message in the live tail, so the first backward page has an
  /// anchor before any history has been fetched.
  String? _liveOldestId;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Message>>(
      stream: widget.repository.watchRecentMessages(
        widget.organizationId,
        widget.channel.id,
      ),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return _ErrorState(error: snapshot.error!);
        }

        final live = snapshot.data ?? const <Message>[];
        _liveOldestId = live.isNotEmpty ? live.first.id : null;

        return StreamBuilder<List<Message>>(
          stream: widget.repository.watchPendingMessages(
            widget.organizationId,
            widget.channel.id,
          ),
          builder: (context, pendingSnapshot) {
            final pending = pendingSnapshot.data ?? const <Message>[];

            // Older pages can overlap the live window, so dedupe by id. Two records
            // with the same id are the same message by definition. Pending rows
            // that have already landed in the live tail are dropped.
            final seen = <String>{};
            final combined = <Message>[];
            for (final message in [..._olderMessages, ...live, ...pending]) {
              if (seen.add(message.id)) combined.add(message);
            }

            final threadRootId = widget.threadRootId;
            if (threadRootId != null) {
              combined.removeWhere(
                (message) =>
                    message.id != threadRootId &&
                    message.threadRootId != threadRootId,
              );
            }
            final awaitingCloud = pending.any(
              (message) =>
                  message.deliveryState == DeliveryState.pending ||
                  message.deliveryState == DeliveryState.failed,
            );
            return _buildCombinedList(combined, awaitingCloud);
          },
        );
      },
    );
  }

  Widget _buildCombinedList(List<Message> combined, bool hasPending) {
    if (combined.isEmpty) {
      return _EmptyChannel(channel: widget.channel);
    }

    // Thread replies are shown inside their parent rather than inline, so a
    // busy thread does not bury the channel.
    final topLevel = widget.threadRootId == null
        ? combined.where((message) => !message.isThreadReply).toList(growable: false)
        : combined;
    final replyCountById = <String, int>{};
    for (final message in combined) {
      final rootId = message.threadRootId;
      if (rootId == null) continue;
      replyCountById[rootId] = (replyCountById[rootId] ?? 0) + 1;
    }

    final items = _buildItems(topLevel);

    return Column(
      children: [
        if (hasPending)
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.cloud_off_outlined, size: 16),
                  SizedBox(width: 8),
                  Expanded(child: Text(OfflineStrings.waitingToSend)),
                ],
              ),
            ),
          ),
        Expanded(
          child: ListView.builder(
            controller: _scrollController,
            // Reversed so the newest message sits at the bottom and the list stays
            // pinned there as messages arrive, which is what a chat log should do.
            reverse: true,
            padding: const EdgeInsets.symmetric(vertical: 12),
            itemCount: items.length + 1,
            itemBuilder: (context, index) {
              if (index == items.length) return _buildHistoryFooter();

              final item = items[items.length - 1 - index];
              return switch (item) {
                _DaySeparator(:final day) => _DayDivider(day: day),
                _MessageItem(:final message, :final showAuthor) => _MessageRow(
                  message: message,
                  showAuthor: showAuthor,
                  authorName:
                      widget.memberNames[message.authorId] ?? message.authorId,
                  memberNames: widget.memberNames,
                  channelNames: widget.channelNames,
                  replyCount: replyCountById[message.id] ?? message.replyCount,
                  onChannelTap: widget.onChannelTap,
                  authority: widget.authority,
                  hideThreadLink: widget.threadRootId != null,
                  onOpenThread: widget.onOpenThread,
                  onEdit: widget.onEdit,
                  onDelete: widget.onDelete,
                  onReact: widget.onReact,
                  onOpenAttachment: widget.onOpenAttachment,
                ),
              };
            },
          ),
        ),
      ],
    );
  }

  Widget _buildHistoryFooter() {
    if (_loadingOlder) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (_hasMoreOlder) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Center(
          child: TextButton.icon(
            onPressed: _loadOlder,
            icon: const Icon(Icons.history),
            label: const Text(ChatStrings.loadEarlier),
          ),
        ),
      );
    }
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 20, horizontal: 16),
      child: Center(
        child: Text(
          ChatStrings.beginningOfChannel,
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
      ),
    );
  }

  /// Interleaves day separators and decides which messages repeat their author.
  ///
  /// Consecutive messages from one person within five minutes are grouped under a
  /// single header, which is what stops a back-and-forth exchange from reading as
  /// a wall of repeated names.
  List<_ListItem> _buildItems(List<Message> messages) {
    const groupingWindow = MessageLimits.authorGroupingWindow;
    final items = <_ListItem>[];
    DateTime? lastDay;
    Message? previous;

    for (final message in messages) {
      final localTime = message.createdAt.toLocal();
      final day = DateTime(localTime.year, localTime.month, localTime.day);

      if (lastDay == null || day != lastDay) {
        items.add(_DaySeparator(day));
        lastDay = day;
        previous = null;
      }

      final samePerson = previous?.authorId == message.authorId;
      final closeInTime =
          previous != null &&
          message.createdAt.difference(previous.createdAt).abs() < groupingWindow;
      items.add(
        _MessageItem(message, showAuthor: !(samePerson && closeInTime)),
      );
      previous = message;
    }
    return items;
  }
}

sealed class _ListItem {
  const _ListItem();
}

final class _DaySeparator extends _ListItem {
  const _DaySeparator(this.day);
  final DateTime day;
}

final class _MessageItem extends _ListItem {
  const _MessageItem(this.message, {required this.showAuthor});
  final Message message;
  final bool showAuthor;
}

class _DayDivider extends StatelessWidget {
  const _DayDivider({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final difference = today.difference(day).inDays;
    final label = switch (difference) {
      0 => ChatStrings.today,
      DateLabelStrings.yesterdayOffset => ChatStrings.yesterday,
      // A year is included beyond that, because migrated history spans years and
      // "12 March" alone is ambiguous once it does.
      _ when difference < DateLabelStrings.includeYearAfterDays =>
        DateFormat('EEEE, d MMMM').format(day),
      _ => DateFormat('d MMMM y').format(day),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
      child: Row(
        children: [
          const Expanded(child: Divider()),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Expanded(child: Divider()),
        ],
      ),
    );
  }
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({
    required this.message,
    required this.showAuthor,
    required this.authorName,
    required this.memberNames,
    required this.channelNames,
    required this.replyCount,
    required this.authority,
    this.onChannelTap,
    this.hideThreadLink = false,
    this.onOpenThread,
    this.onEdit,
    this.onDelete,
    this.onReact,
    this.onOpenAttachment,
  });

  final Message message;
  final bool showAuthor;
  final String authorName;
  final Map<String, String> memberNames;
  final Map<String, String> channelNames;
  final int replyCount;
  final Authority authority;
  final void Function(String channelId)? onChannelTap;
  final bool hideThreadLink;
  final void Function(Message message)? onOpenThread;
  final void Function(Message message)? onEdit;
  final void Function(Message message)? onDelete;
  final void Function(Message message, String emoji)? onReact;
  final void Function(Attachment attachment)? onOpenAttachment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (message.isDeleted) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Text(
          ChatStrings.messageDeleted,
          style: theme.textTheme.bodySmall?.copyWith(
            fontStyle: FontStyle.italic,
            color: theme.disabledColor,
          ),
        ),
      );
    }

    // Imported join and leave events are rendered small and grey. They are kept
    // rather than dropped, so a migrated channel's history is complete, but they
    // must not compete with the conversation.
    if (message.isSystem) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        child: Text(
          _systemEventLabel(message, authorName),
          style: theme.textTheme.bodySmall?.copyWith(color: theme.disabledColor),
        ),
      );
    }

    return InkWell(
      onLongPress: () => _showActions(context),
      child: Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: showAuthor ? 10 : 1,
        bottom: 1,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 40,
            child: showAuthor
                ? CircleAvatar(
                    radius: 18,
                    child: Text(
                      _initials(authorName),
                      style: const TextStyle(fontSize: 13),
                    ),
                  )
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showAuthor)
                  Row(
                    children: [
                      Text(
                        authorName,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        DateFormat.jm().format(message.createdAt.toLocal()),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.disabledColor,
                        ),
                      ),
                      if (message.importedFrom != null) ...[
                        const SizedBox(width: 8),
                        _ImportedBadge(source: message.importedFrom!),
                      ],
                      if (message.deliveryState == DeliveryState.pending) ...[
                        const SizedBox(width: 8),
                        Icon(
                          Icons.schedule,
                          size: 14,
                          color: theme.disabledColor,
                        ),
                      ],
                      if (message.deliveryState == DeliveryState.inFlight) ...[
                        const SizedBox(width: 8),
                        Tooltip(
                          message: OfflineStrings.sentNearby,
                          child: Icon(
                            Icons.bluetooth_searching,
                            size: 14,
                            color: theme.disabledColor,
                          ),
                        ),
                      ],
                      if (message.deliveryState == DeliveryState.failed) ...[
                        const SizedBox(width: 8),
                        Tooltip(
                          message: OfflineStrings.sendFailed,
                          child: Icon(
                            Icons.error_outline,
                            size: 14,
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                if (message.body.isNotEmpty)
                  MessageBodyText(
                    body: message.body,
                    memberNames: memberNames,
                    channelNames: channelNames,
                    onChannelTap: onChannelTap,
                  ),
                if (message.attachments.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final attachment in message.attachments)
                        TextButton.icon(
                          onPressed: onOpenAttachment == null
                              ? null
                              : () => onOpenAttachment!(attachment),
                          icon: const Icon(Icons.attach_file, size: 16),
                          label: Text(attachment.name),
                        ),
                    ],
                  ),
                if (message.editedAt != null)
                  Text(
                    ChatStrings.editedMarker,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.disabledColor,
                    ),
                  ),
                if (message.reactions.isNotEmpty)
                  _Reactions(reactions: message.reactions),
                if (!hideThreadLink && replyCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: TextButton(
                      onPressed: onOpenThread == null
                          ? null
                          : () => onOpenThread!(message),
                      child: Text(ChatStrings.replyCount(replyCount)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }

  Future<void> _showActions(BuildContext context) async {
    const reactions = ['+1', 'heart', 'tada', 'eyes', 'laugh'];
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final emoji in reactions)
                      ActionChip(
                        label: Text(emoji),
                        onPressed: () {
                          Navigator.of(context).pop();
                          onReact?.call(message, emoji);
                        },
                      ),
                  ],
                ),
              ),
              if (!hideThreadLink)
                ListTile(
                  leading: const Icon(Icons.forum_outlined),
                  title: const Text(ChatStrings.replyInThread),
                  onTap: () {
                    Navigator.of(context).pop();
                    onOpenThread?.call(message);
                  },
                ),
              if (onEdit != null)
                ListTile(
                  leading: const Icon(Icons.edit_outlined),
                  title: const Text(ChatStrings.editMessage),
                  onTap: () {
                    Navigator.of(context).pop();
                    onEdit!(message);
                  },
                ),
              if (onDelete != null)
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text(ChatStrings.deleteMessage),
                  onTap: () {
                    Navigator.of(context).pop();
                    onDelete!(message);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  static String _initials(String name) {
    final parts = name.trim().split(Patterns.whitespaceRun).where((p) => p.isNotEmpty);
    if (parts.isEmpty) return ChatStrings.unknownAuthor;
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }

  static String _systemEventLabel(Message message, String authorName) {
    return SystemEventStrings.label(
      message.systemEvent,
      authorName,
      message.body,
    );
  }
}

class _ImportedBadge extends StatelessWidget {
  const _ImportedBadge({required this.source});

  final String source;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: ChatStrings.importedTooltip(source),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          WorkspaceStrings.importedBadge,
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: 10,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _Reactions extends StatelessWidget {
  const _Reactions({required this.reactions});

  final Map<String, Set<String>> reactions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final entry in reactions.entries)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                ':${entry.key}: ${entry.value.length}',
                style: theme.textTheme.labelSmall,
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyChannel extends StatelessWidget {
  const _EmptyChannel({required this.channel});

  final Channel channel;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.forum_outlined, size: 48, color: Colors.grey),
            const SizedBox(height: 12),
            Text(
              ChatStrings.emptyChannelTitle(channel.name),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text(
              ChatStrings.emptyChannelHint,
              style: TextStyle(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    // The underlying error is not shown. A rules rejection reads as an
    // unhelpful permission-denied string, and the actionable version is the
    // sentence below.
    debugPrint('Message stream failed: $error');
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.lock_outline, size: 40, color: Colors.grey),
            const SizedBox(height: 12),
            Text(
              ChatStrings.loadFailedTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text(
              ChatStrings.loadFailedBody,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}
