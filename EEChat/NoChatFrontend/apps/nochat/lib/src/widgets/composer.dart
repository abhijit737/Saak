/// Message composer.
///
/// Disabled for a [Denied] reason rather than a bare boolean, so an archived
/// channel or a suspended organization explains itself instead of looking broken.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nochat_core/nochat_core.dart';

import '../constants/constants.dart';

/// Text field and send button at the bottom of a channel.
class Composer extends StatefulWidget {
  const Composer({
    required this.channel,
    required this.onSend,
    this.denial,
    this.onTyping,
    this.onAttach,
    this.attachmentName,
    super.key,
  });

  /// Channel being composed into. Used only for the placeholder, so the person
  /// can see which conversation they are about to write in.
  final Channel channel;

  /// Why posting is refused. Null means posting is allowed.
  final Denied? denial;

  /// Called with a trimmed body. The repository assigns the id and writes.
  final Future<void> Function(String body) onSend;
  final VoidCallback? onTyping;
  final VoidCallback? onAttach;
  final String? attachmentName;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  /// True while a send is in flight, so a slow write cannot be triggered twice.
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  /// Whether the send button should be enabled.
  bool get _canSend {
    if (widget.denial != null || _sending) return false;
    return _controller.text.trim().isNotEmpty || widget.attachmentName != null;
  }

  Future<void> _submit() async {
    if (!_canSend) return;
    final body = _controller.text.trim();
    if (body.length > MessageLimits.maxBodyLength) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ChatStrings.messageTooLong(MessageLimits.maxBodyLength),
          ),
        ),
      );
      return;
    }

    setState(() => _sending = true);
    try {
      await widget.onSend(body);
      if (!mounted) return;
      _controller.clear();
      _focusNode.requestFocus();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final denial = widget.denial;
    final enabled = denial == null;

    return Material(
      elevation: 2,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.md,
            AppSpacing.xl,
            AppSpacing.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (denial != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Text(
                    DenialStrings.forReason(denial.reason),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              if (widget.attachmentName != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Text(widget.attachmentName!),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (widget.onAttach != null)
                    IconButton(
                      onPressed: enabled ? widget.onAttach : null,
                      tooltip: ChatStrings.attachFile,
                      icon: const Icon(Icons.attach_file),
                    ),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      enabled: enabled,
                      minLines: 1,
                      maxLines: 6,
                      textInputAction: TextInputAction.newline,
                      onChanged: (_) {
                        setState(() {});
                        widget.onTyping?.call();
                      },
                      onSubmitted: (_) => _submit(),
                      inputFormatters: [
                        LengthLimitingTextInputFormatter(
                          MessageLimits.maxBodyLength,
                        ),
                      ],
                      decoration: InputDecoration(
                        hintText: ChatStrings.composerHintFor(widget.channel.name),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  IconButton.filled(
                    onPressed: _canSend ? _submit : null,
                    tooltip: ChatStrings.sendTooltip,
                    icon: _sending
                        ? SizedBox(
                            width: AppIconSizes.regular,
                            height: AppIconSizes.regular,
                            child: CircularProgressIndicator(
                              strokeWidth: AppIconSizes.progressStroke,
                              color: theme.colorScheme.onPrimary,
                            ),
                          )
                        : const Icon(Icons.send),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
