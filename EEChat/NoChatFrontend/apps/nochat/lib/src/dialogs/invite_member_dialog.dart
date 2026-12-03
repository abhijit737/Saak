import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nochat_core/nochat_core.dart';
import 'package:nochat_data/nochat_data.dart';

import '../constants/constants.dart';

/// Mints an invitation and shows the token once so it can be delivered.
Future<void> showInviteMemberDialog({
  required BuildContext context,
  required FunctionsRepository functions,
  required String organizationId,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => _InviteMemberDialog(
      functions: functions,
      organizationId: organizationId,
    ),
  );
}

class _InviteMemberDialog extends StatefulWidget {
  const _InviteMemberDialog({
    required this.functions,
    required this.organizationId,
  });

  final FunctionsRepository functions;
  final String organizationId;

  @override
  State<_InviteMemberDialog> createState() => _InviteMemberDialogState();
}

class _InviteMemberDialogState extends State<_InviteMemberDialog> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  String _role = RoleValues.member;
  bool _busy = false;
  String? _error;
  IssuedInvite? _issued;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final issued = await widget.functions.inviteMember(
        organizationId: widget.organizationId,
        email: _emailController.text.trim(),
        role: _role,
      );
      if (mounted) setState(() => _issued = issued);
    } on FunctionsFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy() async {
    final issued = _issued;
    if (issued == null) return;
    final text = OrganizationStrings.inviteShareText(
      organizationId: widget.organizationId,
      inviteId: issued.inviteId,
      token: issued.token,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(OrganizationStrings.copied)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final issued = _issued;
    if (issued != null) {
      return AlertDialog(
        title: const Text(OrganizationStrings.inviteCreatedTitle),
        content: SizedBox(
          width: WorkspaceLayout.formMaxWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                issued.emailed
                    ? OrganizationStrings.inviteEmailedBody
                    : OrganizationStrings.inviteCreatedBody,
              ),
              const SizedBox(height: AppSpacing.xl),
              SelectableText(
                OrganizationStrings.inviteShareText(
                  organizationId: widget.organizationId,
                  inviteId: issued.inviteId,
                  token: issued.token,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _copy,
            child: const Text(OrganizationStrings.copyInvite),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text(OrganizationStrings.done),
          ),
        ],
      );
    }

    return AlertDialog(
      title: const Text(OrganizationStrings.inviteTitle),
      content: SizedBox(
        width: WorkspaceLayout.formMaxWidth,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _emailController,
                enabled: !_busy,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: OrganizationStrings.inviteEmailLabel,
                ),
                validator: (value) {
                  final email = value?.trim() ?? '';
                  if (email.isEmpty) {
                    return OrganizationStrings.inviteEmailRequired;
                  }
                  if (!Patterns.email.hasMatch(email)) {
                    return OrganizationStrings.inviteEmailInvalid;
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.lg),
              DropdownButtonFormField<String>(
                initialValue: _role,
                decoration: const InputDecoration(
                  labelText: OrganizationStrings.inviteRoleLabel,
                ),
                items: const [
                  DropdownMenuItem(
                    value: RoleValues.member,
                    child: Text(OrganizationStrings.inviteRoleMember),
                  ),
                  DropdownMenuItem(
                    value: RoleValues.admin,
                    child: Text(OrganizationStrings.inviteRoleAdmin),
                  ),
                ],
                onChanged: _busy
                    ? null
                    : (value) {
                        if (value != null) setState(() => _role = value);
                      },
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
              : const Text(OrganizationStrings.inviteAction),
        ),
      ],
    );
  }
}
