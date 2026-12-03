import 'package:flutter/material.dart';
import 'package:nochat_data/nochat_data.dart';

import '../constants/constants.dart';

/// Plans and runs a Slack export import so previous chats appear in the list.
Future<void> showSlackImportDialog({
  required BuildContext context,
  required FunctionsRepository functions,
  required String organizationId,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _SlackImportDialog(
      functions: functions,
      organizationId: organizationId,
    ),
  );
}

class _SlackImportDialog extends StatefulWidget {
  const _SlackImportDialog({
    required this.functions,
    required this.organizationId,
  });

  final FunctionsRepository functions;
  final String organizationId;

  @override
  State<_SlackImportDialog> createState() => _SlackImportDialogState();
}

class _SlackImportDialogState extends State<_SlackImportDialog> {
  late final TextEditingController _prefixController = TextEditingController(
    text: StoragePaths.slackImportArchive(widget.organizationId),
  );
  bool _busy = false;
  String? _error;
  SlackImportPreflight? _preflight;
  String? _importId;
  SlackImportProgress? _progress;

  @override
  void dispose() {
    _prefixController.dispose();
    super.dispose();
  }

  Future<void> _preview() async {
    if (_busy) return;
    final prefix = _prefixController.text.trim();
    if (prefix.isEmpty) {
      setState(() => _error = OrganizationStrings.slackPrefixRequired);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final started = await widget.functions.startSlackImport(
        organizationId: widget.organizationId,
        archivePrefix: prefix,
      );
      if (mounted) setState(() => _preflight = started.preflight);
    } on FunctionsFailure catch (failure) {
      if (mounted) setState(() => _error = _messageFor(failure));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() async {
    if (_busy) return;
    final prefix = _prefixController.text.trim();
    if (prefix.isEmpty) {
      setState(() => _error = OrganizationStrings.slackPrefixRequired);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final started = await widget.functions.startSlackImport(
        organizationId: widget.organizationId,
        archivePrefix: prefix,
        previewOnly: false,
      );
      final importId = started.importId;
      if (!mounted) return;
      setState(() {
        _preflight = started.preflight;
        _importId = importId;
      });
      if (importId != null) await _runUntilDone(importId);
    } on FunctionsFailure catch (failure) {
      if (mounted) setState(() => _error = _messageFor(failure));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _continue() async {
    final importId = _importId;
    if (_busy || importId == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _runUntilDone(importId);
    } on FunctionsFailure catch (failure) {
      if (mounted) setState(() => _error = _messageFor(failure));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Executes remaining channels, then polls until the job is terminal.
  ///
  /// A timeout is not a failure: the server persists progress and the next
  /// pass continues from the stored index. Polling is what surfaces that
  /// progress while a long pass is still running.
  Future<void> _runUntilDone(String importId) async {
    var pass = await widget.functions.executeSlackImport(
      organizationId: widget.organizationId,
      importId: importId,
    );
    if (mounted) setState(() => _progress = pass);

    while (!pass.isCompleted && !pass.isFailed) {
      await Future<void>.delayed(ImportUiTimings.pollInterval);
      if (!mounted) return;

      try {
        pass = await widget.functions.executeSlackImport(
          organizationId: widget.organizationId,
          importId: importId,
        );
      } on FunctionsFailure catch (failure) {
        if (failure.kind == FunctionsFailureKind.deadlineExceeded) {
          pass = await widget.functions.getSlackImportStatus(
            organizationId: widget.organizationId,
            importId: importId,
          );
        } else {
          rethrow;
        }
      }

      if (mounted) setState(() => _progress = pass);
      if (pass.isCompleted || pass.isFailed) break;
    }
  }

  String _messageFor(FunctionsFailure failure) {
    if (failure.kind == FunctionsFailureKind.failedPrecondition &&
        failure.message.contains('multi-factor')) {
      return OrganizationStrings.slackNeedMfa;
    }
    return failure.message;
  }

  @override
  Widget build(BuildContext context) {
    final preflight = _preflight;
    final progress = _progress;
    final canClose = !_busy;

    return AlertDialog(
      title: const Text(OrganizationStrings.slackTitle),
      content: SizedBox(
        width: WorkspaceLayout.emptyStateMaxWidth,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(OrganizationStrings.slackBody),
              const SizedBox(height: AppSpacing.xl),
              TextFormField(
                controller: _prefixController,
                enabled: !_busy && _importId == null,
                decoration: const InputDecoration(
                  labelText: OrganizationStrings.slackPrefixLabel,
                ),
              ),
              if (preflight != null) ...[
                const SizedBox(height: AppSpacing.xl),
                Text(
                  OrganizationStrings.slackScope(preflight.scope),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  OrganizationStrings.slackCounts(
                    channels: preflight.channelCount,
                    directMessages: preflight.directMessageCount,
                    matched: preflight.matchedUserCount,
                    unmatched: preflight.unmatchedUserCount,
                  ),
                ),
                for (final warning in preflight.warnings) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(warning),
                ],
              ],
              if (progress != null) ...[
                const SizedBox(height: AppSpacing.xl),
                LinearProgressIndicator(
                  value: progress.channelsTotal == 0
                      ? null
                      : progress.channelsDone / progress.channelsTotal,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  OrganizationStrings.slackProgress(
                    channelsDone: progress.channelsDone,
                    channelsTotal: progress.channelsTotal,
                    messagesImported: progress.messagesImported,
                  ),
                ),
                if (progress.error != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    progress.error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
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
          onPressed: canClose ? () => Navigator.of(context).pop() : null,
          child: const Text(OrganizationStrings.slackClose),
        ),
        if (_importId == null) ...[
          TextButton(
            onPressed: _busy ? null : _preview,
            child: const Text(OrganizationStrings.slackPreview),
          ),
          FilledButton(
            onPressed: _busy ? null : _start,
            child: _busy
                ? const SizedBox(
                    width: AppIconSizes.regular,
                    height: AppIconSizes.regular,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text(OrganizationStrings.slackStart),
          ),
        ] else if (progress != null &&
            !progress.isCompleted &&
            !_busy) ...[
          FilledButton(
            onPressed: _continue,
            child: const Text(OrganizationStrings.slackContinue),
          ),
        ],
      ],
    );
  }
}
