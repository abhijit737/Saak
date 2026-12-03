/// Product-level configuration that is not a user-facing sentence.
///
/// Theme and window title only. Database URLs, credential key names and
/// third-party hosts live in `package:nochat_data` → connections.dart so the
/// Flutter shell and the repositories share one source.
library;

import 'package:flutter/material.dart';

/// Identity of the product as it appears to the operating system.
abstract final class AppConfig {
  /// Display name used as the window title and the brand word on the sign-in screen.
  static const String productName = 'nochat';

  /// Legal / company-facing name, used in TOTP issuer labels and about copy.
  static const String productIssuer = 'nochat';

  /// Seed for [ColorScheme.fromSeed]. Changing this rethemes the whole app.
  static const Color seedColor = Color(0xFF1B5E4A);

  /// Whether the Material 3 surface treatment is on.
  static const bool useMaterial3 = true;
}
