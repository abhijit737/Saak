import 'package:flutter/material.dart';
import 'package:nochat_core/nochat_core.dart';
import 'package:nochat_data/nochat_data.dart';

import '../constants/constants.dart';

Future<void> showSearchDialog({
  required BuildContext context,
  required ChatRepository chat,
  required FunctionsRepository functions,
  required String organizationId,
  required List<Channel> channels,
  required Map<String, String> memberNames,
  required void Function(String channelId) onOpenChannel,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => _SearchDialog(
      chat: chat,
      functions: functions,
      organizationId: organizationId,
      channels: channels,
      memberNames: memberNames,
      onOpenChannel: onOpenChannel,
    ),
  );
}

class _SearchDialog extends StatefulWidget {
  const _SearchDialog({
    required this.chat,
    required this.functions,
    required this.organizationId,
    required this.channels,
    required this.memberNames,
    required this.onOpenChannel,
  });

  final ChatRepository chat;
  final FunctionsRepository functions;
  final String organizationId;
  final List<Channel> channels;
  final Map<String, String> memberNames;
  final void Function(String channelId) onOpenChannel;

  @override
  State<_SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<_SearchDialog> {
  final _controller = TextEditingController();
  bool _busy = false;
  List<SearchHit> _hits = const [];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final query = _controller.text.trim();
    if (query.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      List<SearchHit> hits;
      try {
        hits = await widget.functions.searchMessages(
          organizationId: widget.organizationId,
          query: query,
        );
      } on FunctionsFailure {
        final messages = await widget.chat.searchMessages(
          organizationId: widget.organizationId,
          channelIds: [for (final channel in widget.channels) channel.id],
          query: query,
        );
        hits = [
          for (final message in messages)
            SearchHit(
              messageId: message.id,
              channelId: message.channelId,
              authorId: message.authorId,
              body: message.body,
              createdAt: message.createdAt.millisecondsSinceEpoch,
            ),
        ];
      }
      if (mounted) setState(() => _hits = hits);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(WorkspaceStrings.searchMessages),
      content: SizedBox(
        width: WorkspaceLayout.formMaxWidth,
        height: 420,
        child: Column(
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: ChatStrings.searchHint,
              ),
              onSubmitted: (_) => _run(),
            ),
            const SizedBox(height: AppSpacing.lg),
            Expanded(
              child: _busy
                  ? const Center(child: CircularProgressIndicator())
                  : _hits.isEmpty
                  ? const Center(child: Text(ChatStrings.searchEmpty))
                  : ListView.builder(
                      itemCount: _hits.length,
                      itemBuilder: (context, index) {
                        final message = _hits[_hits.length - 1 - index];
                        final matched = widget.channels.where(
                          (channel) => channel.id == message.channelId,
                        );
                        final channelName =
                            matched.isEmpty ? null : matched.first.name;
                        return ListTile(
                          title: Text(
                            message.body,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${widget.memberNames[message.authorId] ?? message.authorId}'
                            '${channelName == null ? '' : ' · #$channelName'}',
                          ),
                          onTap: () {
                            Navigator.of(context).pop();
                            widget.onOpenChannel(message.channelId);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(OrganizationStrings.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _run,
          child: const Text(ChatStrings.searchAction),
        ),
      ],
    );
  }
}
