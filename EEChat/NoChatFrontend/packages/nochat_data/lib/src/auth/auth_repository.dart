/// Authentication.
///
/// Covers the four ways somebody signs in (email and password, Google,
/// Microsoft, and a second factor on top of any of them) behind one interface,
/// so the UI never touches `FirebaseAuth` directly and there is one place where
/// sign-in policy lives.
library;

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:nochat_core/nochat_core.dart';

import '../connections/connections.dart';
import '../constants/auth_values.dart';

/// Why a sign-in attempt did not complete.
///
/// Firebase reports failures as string codes. Mapping them to an enum here means
/// the UI switches over a closed set, and a code we have not handled cannot slip
/// through as an unexplained blank error.
enum AuthFailureKind {
  invalidCredentials,
  emailAlreadyInUse,
  weakPassword,
  userDisabled,
  tooManyAttempts,
  requiresRecentLogin,
  networkUnavailable,
  cancelled,
  multiFactorRequired,
  unknown,
}

@immutable
class AuthFailure implements Exception {
  const AuthFailure(this.kind, this.message, {this.resolver});

  final AuthFailureKind kind;

  /// Safe to show a user. Never contains a Firebase code or internal detail.
  final String message;

  /// Present only for [AuthFailureKind.multiFactorRequired]. Carries the state
  /// needed to complete the second step, and is deliberately not stored anywhere.
  final MultiFactorResolver? resolver;

  @override
  String toString() => 'AuthFailure(${kind.name}): $message';
}

/// Whether a signed-in account still has steps to complete before it can be used.
enum SessionRequirement {
  none,
  emailVerification,
  multiFactorEnrolment,
}

@immutable
class NoChatUser {
  const NoChatUser({
    required this.uid,
    required this.emailVerified,
    required this.hasSecondFactor,
    this.email,
    this.displayName,
    this.photoUrl,
    this.isPlatformStaff = false,
  });

  final String uid;
  final String? email;
  final String? displayName;
  final String? photoUrl;
  final bool emailVerified;

  /// Whether a second factor is enrolled. Read from the token's factor list
  /// rather than tracked separately, so it cannot drift out of step with reality.
  final bool hasSecondFactor;

  /// Set from the `superadmin` custom claim. Platform staff, not an organization
  /// role: it grants access to platform metadata and nothing inside a tenant.
  final bool isPlatformStaff;
}

/// Sign-in, sign-out and second-factor management.
class AuthRepository {
  AuthRepository({
    AppConnections? connections,
    FirebaseAuth? auth,
    GoogleSignIn? googleSignIn,
  }) : _auth = auth ?? connections?.auth ?? FirebaseAuth.instance,
       _googleSignIn = googleSignIn ??
           GoogleSignIn(
             scopes: AuthProviderValues.googleScopes,
             clientId: _optionalDefine(CredentialKeys.googleClientId),
           );

  final FirebaseAuth _auth;
  final GoogleSignIn _googleSignIn;

  /// Reads a dart-define and treats an empty value as "not configured".
  static String? _optionalDefine(String key) {
    final value = DatabaseConnections.define(key);
    return value.isEmpty ? null : value;
  }

  /// Emits on every sign-in, sign-out and token refresh.
  ///
  /// `idTokenChanges` rather than `authStateChanges`, because a custom claim
  /// change such as being granted platform staff arrives with a new token and no
  /// change of auth state. Listening to the narrower stream would leave the app
  /// showing stale authority until the next restart.
  Stream<NoChatUser?> get userChanges =>
      _auth.idTokenChanges().asyncMap(_toNoChatUser);

  Future<NoChatUser?> get currentUser => _toNoChatUser(_auth.currentUser);

  Future<NoChatUser?> _toNoChatUser(User? user) async {
    if (user == null) return null;

    // Not forced. A forced refresh on every emission would issue a network call
    // per token change, and the claim we care about arrives in the refreshed
    // token anyway.
    final token = await user.getIdTokenResult();

    // Enrolled factors come from a platform call that can fail while offline.
    // Treating that failure as "no second factor" would prompt an enrolled user
    // to enrol again, so an unknown answer is treated as "already enrolled" and
    // the real check is left to the server, which cannot be fooled either way.
    var hasSecondFactor = true;
    try {
      final factors = await user.multiFactor.getEnrolledFactors();
      hasSecondFactor = factors.isNotEmpty;
    } on FirebaseException catch (error) {
      debugPrint('Could not read enrolled factors: ${error.code}');
    }

    return NoChatUser(
      uid: user.uid,
      email: user.email,
      displayName: user.displayName,
      photoUrl: user.photoURL,
      emailVerified: user.emailVerified,
      hasSecondFactor: hasSecondFactor,
      isPlatformStaff: token.claims?[AuthClaimKeys.superadmin] == true,
    );
  }

  /// What the account still needs before it can be used.
  ///
  /// Platform staff are required to hold a second factor. Their access spans every
  /// tenant's metadata and includes the ability to suspend an organization, so a
  /// password alone is not an acceptable guard on that.
  SessionRequirement requirementFor(NoChatUser user) {
    if (!user.emailVerified && user.email != null) {
      return SessionRequirement.emailVerification;
    }
    if (user.isPlatformStaff && !user.hasSecondFactor) {
      return SessionRequirement.multiFactorEnrolment;
    }
    return SessionRequirement.none;
  }

  Future<NoChatUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = await _toNoChatUser(credential.user);
      if (user == null) {
        throw const AuthFailure(
          AuthFailureKind.unknown,
          AuthFailureMessages.signInDidNotComplete,
        );
      }
      return user;
    } on FirebaseAuthException catch (error) {
      throw _mapException(error);
    }
  }

  Future<NoChatUser> registerWithEmail({
    required String email,
    required String password,
    String? displayName,
  }) async {
    // Checked here as well as by Firebase so the message names the actual rule.
    // Firebase's own minimum is six characters, which is too short to be worth
    // enforcing as our policy.
    if (password.length < AuthLimits.minPasswordLength) {
      throw const AuthFailure(
        AuthFailureKind.weakPassword,
        AuthFailureMessages.weakPasswordOnRegister,
      );
    }

    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        throw const AuthFailure(
          AuthFailureKind.unknown,
          AuthFailureMessages.registrationDidNotComplete,
        );
      }
      if (displayName != null && displayName.trim().isNotEmpty) {
        await user.updateDisplayName(displayName.trim());
      }
      // Sent immediately rather than on demand. An unverified address cannot
      // accept an organization invitation, so deferring this just strands the
      // person at the next step.
      await user.sendEmailVerification();
      return (await _toNoChatUser(user))!;
    } on FirebaseAuthException catch (error) {
      throw _mapException(error);
    }
  }

  Future<NoChatUser> signInWithGoogle() async {
    try {
      final account = await _googleSignIn.signIn();
      if (account == null) {
        throw const AuthFailure(
          AuthFailureKind.cancelled,
          AuthFailureMessages.googleCancelled,
        );
      }
      final authentication = await account.authentication;
      final credential = GoogleAuthProvider.credential(
        idToken: authentication.idToken,
        accessToken: authentication.accessToken,
      );
      final result = await _auth.signInWithCredential(credential);
      return (await _toNoChatUser(result.user))!;
    } on FirebaseAuthException catch (error) {
      throw _mapException(error);
    }
  }

  /// Microsoft sign-in, for organizations on Entra ID.
  ///
  /// Uses the generic OAuth provider rather than a dedicated plugin, which is
  /// what Firebase supports for Microsoft. `prompt=select_account` is set because
  /// without it a user with both a work and a personal Microsoft account is
  /// silently signed in as whichever one the browser remembers.
  Future<NoChatUser> signInWithMicrosoft({String? tenantId}) async {
    try {
      final resolvedTenant =
          tenantId ?? _optionalDefine(CredentialKeys.microsoftTenantId);
      final provider = OAuthProvider(AuthProviderValues.microsoft)
        ..setCustomParameters({
          MicrosoftOAuthParams.prompt:
              AuthProviderValues.microsoftSelectAccountPrompt,
          if (resolvedTenant != null) MicrosoftOAuthParams.tenant: resolvedTenant,
        });
      for (final scope in AuthProviderValues.microsoftScopes) {
        provider.addScope(scope);
      }

      // Desktop and web use a redirect or popup flow; mobile uses the native
      // provider flow. `signInWithProvider` is unsupported on web, where
      // `signInWithPopup` is the working path.
      final result = kIsWeb
          ? await _auth.signInWithPopup(provider)
          : await _auth.signInWithProvider(provider);
      return (await _toNoChatUser(result.user))!;
    } on FirebaseAuthException catch (error) {
      throw _mapException(error);
    }
  }

  /// Completes a sign-in that stopped for a second factor.
  ///
  /// The resolver comes from the [AuthFailure] thrown by the first step. It is
  /// short-lived and single-use, so it is passed straight through rather than
  /// held in a field where a second attempt could pick up a stale one.
  Future<NoChatUser> completeTotpSignIn({
    required MultiFactorResolver resolver,
    required String oneTimeCode,
  }) async {
    final hint = resolver.hints.firstWhere(
      (hint) => hint.factorId == AuthProviderValues.totpFactorId,
      orElse: () => throw const AuthFailure(
        AuthFailureKind.unknown,
        AuthFailureMessages.noTotpEnrolled,
      ),
    );

    try {
      final assertion = await TotpMultiFactorGenerator.getAssertionForSignIn(
        hint.uid,
        oneTimeCode.trim(),
      );
      final credential = await resolver.resolveSignIn(assertion);
      return (await _toNoChatUser(credential.user))!;
    } on FirebaseAuthException catch (error) {
      throw _mapException(error);
    }
  }

  /// Begins TOTP enrolment, returning the secret to display as a QR code.
  ///
  /// Enrolment is two steps by design: generating the secret does not enrol
  /// anything. The user must prove they stored it by returning a valid code to
  /// [confirmTotpEnrolment], otherwise somebody who scanned a QR code into an app
  /// that then failed to save it would be locked out of their own account.
  Future<TotpSecret> beginTotpEnrolment() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthFailure(
        AuthFailureKind.invalidCredentials,
        AuthFailureMessages.signInBeforeTotp,
      );
    }
    try {
      final session = await user.multiFactor.getSession();
      return await TotpMultiFactorGenerator.generateSecret(session);
    } on FirebaseAuthException catch (error) {
      throw _mapException(error);
    }
  }

  Future<void> confirmTotpEnrolment({
    required TotpSecret secret,
    required String oneTimeCode,
    String displayName = AuthProviderValues.totpDisplayName,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthFailure(
        AuthFailureKind.invalidCredentials,
        AuthFailureMessages.signInBeforeTotp,
      );
    }
    try {
      final assertion = await TotpMultiFactorGenerator.getAssertionForEnrollment(
        secret,
        oneTimeCode.trim(),
      );
      await user.multiFactor.enroll(assertion, displayName: displayName);
    } on FirebaseAuthException catch (error) {
      throw _mapException(error);
    }
  }

  Future<void> sendPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (error) {
      // An unknown address is not reported as such. Doing so would turn the reset
      // form into a way to test whether a given person has an account here.
      if (error.code == FirebaseAuthErrorCodes.userNotFound) return;
      throw _mapException(error);
    }
  }

  Future<void> resendEmailVerification() async {
    final user = _auth.currentUser;
    if (user == null) return;
    await user.reload();
    if (user.emailVerified) return;
    await user.sendEmailVerification();
  }

  /// Re-reads the account from the server.
  ///
  /// Needed after email verification, because the local `User` keeps its stale
  /// `emailVerified` value until it is reloaded, so the app would otherwise still
  /// be asking the user to verify an address they just verified.
  Future<NoChatUser?> refresh() async {
    final user = _auth.currentUser;
    if (user == null) return null;
    await user.reload();
    await user.getIdToken(true);
    return _toNoChatUser(_auth.currentUser);
  }

  Future<void> signOut() async {
    // Google's own session is cleared too. Without this, signing out and back in
    // silently reuses the previous Google account with no chooser, which looks
    // like the sign-out did not work.
    await _googleSignIn.signOut();
    await _auth.signOut();
  }

  AuthFailure _mapException(FirebaseAuthException error) {
    // Checked by type before code, because the resolver needed to finish the
    // second step lives only on this subtype. Matching on the error code instead
    // would produce a failure with no way to continue from it.
    if (error is FirebaseAuthMultiFactorException) {
      return AuthFailure(
        AuthFailureKind.multiFactorRequired,
        AuthFailureMessages.multiFactorRequired,
        resolver: error.resolver,
      );
    }

    switch (error.code) {
      case FirebaseAuthErrorCodes.invalidCredential:
      case FirebaseAuthErrorCodes.invalidEmail:
      case FirebaseAuthErrorCodes.wrongPassword:
      case FirebaseAuthErrorCodes.userNotFound:
        // One message for all four. Distinguishing "no such user" from "wrong
        // password" tells an attacker which addresses are registered.
        return const AuthFailure(
          AuthFailureKind.invalidCredentials,
          AuthFailureMessages.invalidCredentials,
        );
      case FirebaseAuthErrorCodes.emailAlreadyInUse:
        return const AuthFailure(
          AuthFailureKind.emailAlreadyInUse,
          AuthFailureMessages.emailAlreadyInUse,
        );
      case FirebaseAuthErrorCodes.weakPassword:
        return const AuthFailure(
          AuthFailureKind.weakPassword,
          AuthFailureMessages.weakPassword,
        );
      case FirebaseAuthErrorCodes.userDisabled:
        return const AuthFailure(
          AuthFailureKind.userDisabled,
          AuthFailureMessages.userDisabled,
        );
      case FirebaseAuthErrorCodes.tooManyRequests:
        return const AuthFailure(
          AuthFailureKind.tooManyAttempts,
          AuthFailureMessages.tooManyAttempts,
        );
      case FirebaseAuthErrorCodes.requiresRecentLogin:
        return const AuthFailure(
          AuthFailureKind.requiresRecentLogin,
          AuthFailureMessages.requiresRecentLogin,
        );
      case FirebaseAuthErrorCodes.networkRequestFailed:
        return const AuthFailure(
          AuthFailureKind.networkUnavailable,
          AuthFailureMessages.networkUnavailable,
        );
      case FirebaseAuthErrorCodes.invalidVerificationCode:
        return const AuthFailure(
          AuthFailureKind.invalidCredentials,
          AuthFailureMessages.invalidTotpCode,
        );
      default:
        // The Firebase code is deliberately not surfaced: it means nothing to a
        // user and can hint at internal configuration.
        return const AuthFailure(
          AuthFailureKind.unknown,
          AuthFailureMessages.unknown,
        );
    }
  }
}
