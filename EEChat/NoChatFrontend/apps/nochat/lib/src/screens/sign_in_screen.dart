import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:nochat_core/nochat_core.dart';
import 'package:nochat_data/nochat_data.dart';

import '../constants/constants.dart';

/// Sign-in and registration.
///
/// One screen for both, because a person arriving at a work tool usually does not
/// know whether their organization has already created their account, and making
/// them pick the wrong door first is a needless dead end.
class SignInScreen extends StatefulWidget {
  const SignInScreen({required this.auth, super.key});

  final AuthRepository auth;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

enum _Mode { signIn, register }

class _SignInScreenState extends State<SignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();

  _Mode _mode = _Mode.signIn;
  bool _busy = false;
  String? _error;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  /// Runs an authentication attempt, mapping the outcome onto screen state.
  ///
  /// Every entry point goes through here so that the busy flag, the error banner
  /// and the second-factor detour are handled identically. Wiring each button up
  /// separately is how one of them ends up able to be pressed twice.
  Future<void> _attempt(Future<NoChatUser> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      await action();
      // No navigation here. The app listens to the auth stream and swaps the
      // screen itself, so a successful sign-in has exactly one code path whether
      // it came from a form, a social provider or a restored session.
    } on AuthFailure catch (failure) {
      if (!mounted) return;
      if (failure.kind == AuthFailureKind.multiFactorRequired &&
          failure.resolver != null) {
        await _promptForSecondFactor(failure.resolver!);
        return;
      }
      setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _promptForSecondFactor(MultiFactorResolver resolver) async {
    final code = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const _SecondFactorDialog(),
    );
    if (code == null || !mounted) return;

    try {
      await widget.auth.completeTotpSignIn(
        resolver: resolver,
        oneTimeCode: code,
      );
    } on AuthFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isRegistering = _mode == _Mode.register;

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: WorkspaceLayout.formMaxWidth),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    AppConfig.productName,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    BrandStrings.tagline,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 32),

                  if (_error != null) ...[
                    _ErrorBanner(message: _error!),
                    const SizedBox(height: 16),
                  ],

                  if (isRegistering) ...[
                    TextFormField(
                      controller: _nameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: SignInStrings.nameLabel,
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) =>
                          (value == null ||
                              value.trim().length < OrganizationLimits.minNameLength)
                          ? SignInStrings.nameRequired
                          : null,
                    ),
                    const SizedBox(height: 16),
                  ],

                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(
                      labelText: SignInStrings.emailLabel,
                      border: OutlineInputBorder(),
                    ),
                    validator: _validateEmail,
                  ),
                  const SizedBox(height: 16),

                  TextFormField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    autofillHints: [
                      isRegistering
                          ? AutofillHints.newPassword
                          : AutofillHints.password,
                    ],
                    decoration: InputDecoration(
                      labelText: SignInStrings.passwordLabel,
                      border: const OutlineInputBorder(),
                      helperText: isRegistering
                          ? SignInStrings.passwordHelper
                          : null,
                      helperMaxLines: 2,
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                        tooltip: _obscurePassword
                            ? SignInStrings.showPassword
                            : SignInStrings.hidePassword,
                      ),
                    ),
                    onFieldSubmitted: (_) => _submit(),
                    validator: (value) => _validatePassword(value, isRegistering),
                  ),

                  if (!isRegistering)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _busy ? null : _sendPasswordReset,
                        child: const Text(SignInStrings.forgotPassword),
                      ),
                    ),

                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: _busy
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            isRegistering
                                ? SignInStrings.createAccount
                                : SignInStrings.signIn,
                          ),
                  ),

                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _mode = isRegistering ? _Mode.signIn : _Mode.register;
                            _error = null;
                          }),
                    child: Text(
                      isRegistering
                          ? SignInStrings.switchToSignIn
                          : SignInStrings.switchToRegister,
                    ),
                  ),

                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Expanded(child: Divider()),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          SignInStrings.orDivider,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      const Expanded(child: Divider()),
                    ],
                  ),
                  const SizedBox(height: 16),

                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _attempt(widget.auth.signInWithGoogle),
                    icon: const Icon(Icons.g_mobiledata, size: 28),
                    label: const Text(SignInStrings.continueWithGoogle),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _attempt(widget.auth.signInWithMicrosoft),
                    icon: const Icon(Icons.window_outlined, size: 20),
                    label: const Text(SignInStrings.continueWithMicrosoft),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_mode == _Mode.register) {
      _attempt(
        () => widget.auth.registerWithEmail(
          email: _emailController.text,
          password: _passwordController.text,
          displayName: _nameController.text,
        ),
      );
    } else {
      _attempt(
        () => widget.auth.signInWithEmail(
          email: _emailController.text,
          password: _passwordController.text,
        ),
      );
    }
  }

  Future<void> _sendPasswordReset() async {
    final email = _emailController.text.trim();
    if (_validateEmail(email) != null) {
      setState(() => _error = SignInStrings.resetNeedsEmail);
      return;
    }
    await widget.auth.sendPasswordReset(email);
    if (!mounted) return;
    // Confirmed unconditionally, matching the repository, which does not reveal
    // whether the address exists. Saying "no such account" here would turn this
    // form into a way to discover who has an account.
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          SignInStrings.resetSent,
        ),
      ),
    );
  }

  static String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return SignInStrings.emailRequired;
    if (!Patterns.email.hasMatch(email)) {
      return SignInStrings.emailInvalid;
    }
    return null;
  }

  static String? _validatePassword(String? value, bool isRegistering) {
    final password = value ?? '';
    if (password.isEmpty) return SignInStrings.passwordRequired;
    // Length is only enforced when creating an account. Applying it at sign-in
    // would lock out anybody whose existing password predates the rule.
    if (isRegistering && password.length < AuthLimits.minPasswordLength) {
      return SignInStrings.passwordTooShort;
    }
    return null;
  }
}

class _SecondFactorDialog extends StatefulWidget {
  const _SecondFactorDialog();

  @override
  State<_SecondFactorDialog> createState() => _SecondFactorDialogState();
}

class _SecondFactorDialogState extends State<_SecondFactorDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(SignInStrings.totpTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(SignInStrings.totpPrompt),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: AuthLimits.totpCodeLength,
            decoration: const InputDecoration(
              labelText: SignInStrings.totpCodeLabel,
              border: OutlineInputBorder(),
              counterText: '',
            ),
            onSubmitted: (value) => Navigator.of(context).pop(value),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(SignInStrings.totpCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text(SignInStrings.totpVerify),
        ),
      ],
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline,
            size: 20,
            color: theme.colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
