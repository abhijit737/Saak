import 'package:flutter/material.dart';
import 'package:nochat_core/nochat_core.dart';
import 'package:nochat_data/nochat_data.dart';

import '../constants/constants.dart';

/// Creates an organization with the signed-in user as its first admin.
Future<CreatedOrganization?> showCreateOrganizationDialog({
  required BuildContext context,
  required FunctionsRepository functions,
}) {
  return showDialog<CreatedOrganization>(
    context: context,
    builder: (context) => _CreateOrganizationDialog(functions: functions),
  );
}

class _CreateOrganizationDialog extends StatefulWidget {
  const _CreateOrganizationDialog({required this.functions});

  final FunctionsRepository functions;

  @override
  State<_CreateOrganizationDialog> createState() =>
      _CreateOrganizationDialogState();
}

class _CreateOrganizationDialogState extends State<_CreateOrganizationDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await widget.functions.createOrganization(
        name: _nameController.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(created);
    } on FunctionsFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(OrganizationStrings.createTitle),
      content: SizedBox(
        width: WorkspaceLayout.formMaxWidth,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(OrganizationStrings.createBody),
              const SizedBox(height: AppSpacing.xl),
              TextFormField(
                controller: _nameController,
                enabled: !_busy,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                maxLength: OrganizationLimits.maxNameLength,
                decoration: const InputDecoration(
                  labelText: OrganizationStrings.nameLabel,
                ),
                validator: (value) {
                  final name = value?.trim() ?? '';
                  if (name.isEmpty) return OrganizationStrings.nameRequired;
                  if (name.length < OrganizationLimits.minNameLength) {
                    return OrganizationStrings.nameTooShort;
                  }
                  return null;
                },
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
              : const Text(OrganizationStrings.createAction),
        ),
      ],
    );
  }
}
