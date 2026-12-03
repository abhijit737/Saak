import 'package:flutter/material.dart';
import 'package:nochat_core/nochat_core.dart';
import 'package:nochat_data/nochat_data.dart';

import '../constants/constants.dart';

Future<void> showEditMessageDialog({
  required BuildContext context,
  required ChatRepository chat,
  required Message message,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => _EditMessageDialog(chat: chat, message: message),
  );
}

class _EditMessageDialog extends StatefulWidget {
  const _EditMessageDialog({required this.chat, required this.message});

  final ChatRepository chat;
  final Message message;

  @override
  State<_EditMessageDialog> createState() => _EditMessageDialogState();
}

class _EditMessageDialogState extends State<_EditMessageDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.message.body,
  );
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.chat.editMessage(
        organizationId: widget.message.organizationId,
        channelId: widget.message.channelId,
        messageId: widget.message.id,
        body: _controller.text,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ArgumentError
              ? error.message?.toString() ?? FunctionsFailureMessages.unknown
              : FunctionsFailureMessages.unknown,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(ChatStrings.editMessage),
      content: SizedBox(
        width: WorkspaceLayout.formMaxWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              maxLines: 6,
              maxLength: MessageLimits.maxBodyLength,
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text(ChatStrings.cancelEdit),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text(ChatStrings.saveEdit),
        ),
      ],
    );
  }
}
