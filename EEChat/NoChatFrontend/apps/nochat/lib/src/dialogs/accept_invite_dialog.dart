import 'package:flutter/material.dart';
import 'package:nochat_data/nochat_data.dart';

import '../constants/constants.dart';

/// Redeems an invitation for the signed-in, verified address.
Future<AcceptedInvite?> showAcceptInviteDialog({
  required BuildContext context,
  required FunctionsRepository functions,
}) {
  return showDialog<AcceptedInvite>(
    context: context,
    builder: (context) => _AcceptInviteDialog(functions: functions),
  );
}

class _AcceptInviteDialog extends StatefulWidget {
  const _AcceptInviteDialog({required this.functions});

  final FunctionsRepository functions;

  @override
  State<_AcceptInviteDialog> createState() => _AcceptInviteDialogState();
}

class _AcceptInviteDialogState extends State<_AcceptInviteDialog> {
  final _formKey = GlobalKey<FormState>();
  final _organizationId = TextEditingController();
  final _inviteId = TextEditingController();
  final _token = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _organizationId.dispose();
    _inviteId.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final accepted = await widget.functions.acceptInvite(
        organizationId: _organizationId.text.trim(),
        inviteId: _inviteId.text.trim(),
        token: _token.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(accepted);
    } on FunctionsFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(OrganizationStrings.acceptTitle),
      content: SizedBox(
        width: WorkspaceLayout.formMaxWidth,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(OrganizationStrings.acceptBody),
              const SizedBox(height: AppSpacing.xl),
              TextFormField(
                controller: _organizationId,
                enabled: !_busy,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: OrganizationStrings.organizationIdLabel,
                ),
                validator: (value) =>
                    (value == null || value.trim().isEmpty)
                        ? OrganizationStrings.fieldRequired
                        : null,
              ),
              const SizedBox(height: AppSpacing.lg),
              TextFormField(
                controller: _inviteId,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: OrganizationStrings.inviteIdLabel,
                ),
                validator: (value) =>
                    (value == null || value.trim().isEmpty)
                        ? OrganizationStrings.fieldRequired
                        : null,
              ),
              const SizedBox(height: AppSpacing.lg),
              TextFormField(
                controller: _token,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: OrganizationStrings.tokenLabel,
                ),
                validator: (value) =>
                    (value == null || value.trim().isEmpty)
                        ? OrganizationStrings.fieldRequired
                        : null,
                onFieldSubmitted: (_) => _submit(),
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
              : const Text(OrganizationStrings.acceptAction),
        ),
      ],
    );
  }
}
