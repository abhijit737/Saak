/// Authentication identifiers that are not product copy.
///
/// Provider ids, OAuth scopes and Firebase error codes. The sentences shown on a
/// failed sign-in live in the Flutter app's `AppStrings`, because they are UI.
library;

/// OAuth and multi-factor identifiers used with Firebase Auth.
abstract final class AuthProviderValues {
  /// Microsoft / Entra ID provider id registered in Firebase.
  static const String microsoft = 'microsoft.com';

  /// Forces the Microsoft account chooser.
  ///
  /// Without this, a person with both a work and a personal account is signed in
  /// as whichever one the browser remembers.
  static const String microsoftSelectAccountPrompt = 'select_account';

  /// Scopes requested from Microsoft.
  static const List<String> microsoftScopes = ['email', 'openid', 'profile'];

  /// Scopes requested from Google. Email is enough to match an imported Slack account.
  static const List<String> googleScopes = ['email'];

  /// Display name stored on the TOTP factor.
  static const String totpDisplayName = 'Authenticator app';

  /// Factor id Firebase uses for authenticator-app codes.
  static const String totpFactorId = 'totp';
}

/// Firebase Auth error codes we handle explicitly.
///
/// Mapped in [AuthRepository] to a closed [AuthFailureKind]. An unlisted code
/// becomes `unknown` rather than leaking a Firebase identifier to the interface.
abstract final class FirebaseAuthErrorCodes {
  static const String invalidCredential = 'invalid-credential';
  static const String invalidEmail = 'invalid-email';
  static const String wrongPassword = 'wrong-password';
  static const String userNotFound = 'user-not-found';
  static const String emailAlreadyInUse = 'email-already-in-use';
  static const String weakPassword = 'weak-password';
  static const String userDisabled = 'user-disabled';
  static const String tooManyRequests = 'too-many-requests';
  static const String requiresRecentLogin = 'requires-recent-login';
  static const String networkRequestFailed = 'network-request-failed';
  static const String invalidVerificationCode = 'invalid-verification-code';
}

/// Custom claim names written onto the ID token by Cloud Functions.
abstract final class AuthClaimKeys {
  /// Platform-staff claim. Grants metadata access, never message content.
  static const String superadmin = 'superadmin';
}

/// Microsoft OAuth custom-parameter keys.
abstract final class MicrosoftOAuthParams {
  static const String prompt = 'prompt';
  static const String tenant = 'tenant';
}

/// Sentences thrown as [AuthFailure.message].
///
/// Kept next to the mapping rather than in the Flutter app, because the
/// repository is what the UI displays and must stay consistent across platforms.
abstract final class AuthFailureMessages {
  static const String unknown = 'Something went wrong signing in. Please try again.';
  static const String signInDidNotComplete = 'Sign-in did not complete. Please try again.';
  static const String registrationDidNotComplete =
      'Registration did not complete. Please try again.';
  static const String googleCancelled = 'Google sign-in was cancelled.';
  static const String noTotpEnrolled = 'This account has no authenticator app enrolled.';
  static const String signInBeforeTotp = 'Sign in before setting up an authenticator app.';
  static const String invalidCredentials =
      'That email address and password do not match an account.';
  static const String emailAlreadyInUse =
      'An account already exists for that email address. Try signing in.';
  static const String weakPassword =
      'That password is too easy to guess. Use at least 12 characters.';
  static const String weakPasswordOnRegister =
      'Use at least 12 characters. A short passphrase of real words is both '
      'stronger and easier to remember than a short complicated password.';
  static const String userDisabled =
      'This account has been disabled. Contact your organization admin.';
  static const String tooManyAttempts = 'Too many attempts. Wait a few minutes and try again.';
  static const String requiresRecentLogin = 'Sign in again to confirm this change.';
  static const String networkUnavailable = 'No connection. Check your network and try again.';
  static const String invalidTotpCode =
      'That code is not right. Codes change every 30 seconds, so check your '
      'authenticator app for the current one.';
  static const String multiFactorRequired = 'Enter the code from your authenticator app.';
}
