import 'package:flutter/material.dart';
import 'package:nochat_core/nochat_core.dart';
import 'package:nochat_data/nochat_data.dart';

import '../constants/constants.dart';

/// Creates a public or private channel in the selected organization.
Future<String?> showCreateChannelDialog({
  required BuildContext context,
  required ChatRepository chat,
  required String organizationId,
  required String creatorId,
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _CreateChannelDialog(
      chat: chat,
      organizationId: organizationId,
      creatorId: creatorId,
    ),
  );
}

class _CreateChannelDialog extends StatefulWidget {
  const _CreateChannelDialog({
    required this.chat,
    required this.organizationId,
    required this.creatorId,
  });

  final ChatRepository chat;
  final String organizationId;
  final String creatorId;

  @override
  State<_CreateChannelDialog> createState() => _CreateChannelDialogState();
}

class _CreateChannelDialogState extends State<_CreateChannelDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _topicController = TextEditingController();
  bool _private = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _topicController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final channelId = await widget.chat.createChannel(
        organizationId: widget.organizationId,
        creatorId: widget.creatorId,
        name: _nameController.text.trim(),
        kind: _private ? ChannelKind.private : ChannelKind.public,
        topic: _topicController.text.trim().isEmpty
            ? null
            : _topicController.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(channelId);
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
      title: const Text(OrganizationStrings.channelTitle),
      content: SizedBox(
        width: WorkspaceLayout.formMaxWidth,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _nameController,
                enabled: !_busy,
                autofocus: true,
                maxLength: ChannelLimits.maxNameLength,
                decoration: const InputDecoration(
                  labelText: OrganizationStrings.channelNameLabel,
                ),
                validator: (value) {
                  final name = value?.trim() ?? '';
                  if (name.isEmpty) {
                    return OrganizationStrings.channelNameRequired;
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.lg),
              TextFormField(
                controller: _topicController,
                enabled: !_busy,
                maxLength: ChannelLimits.maxTopicLength,
                decoration: const InputDecoration(
                  labelText: OrganizationStrings.channelTopicLabel,
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(OrganizationStrings.channelPrivate),
                subtitle: const Text(OrganizationStrings.channelPrivateHelp),
                value: _private,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _private = value),
              ),
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.lg),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text(OrganizationStrings.cancel),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: AppIconSizes.regular,
                  height: AppIconSizes.regular,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text(OrganizationStrings.channelCreateAction),
        ),
      ],
    );
  }
}
