/// Centralized built-in OAuth Client IDs for zero-config 1-tap end-user sign-in.
///
/// Once the app publisher registers 1 Google Client ID and 1 Microsoft Multitenant
/// Client ID and embeds them here (or passes them via `--dart-define`), end users
/// never see or enter any Client ID — they just tap "Tiếp tục với Microsoft 365"
/// or "Tiếp tục với Google", enter their password + 2FA, and contacts load automatically.
class AppOAuthDefaults {
  static const String googleClientId = String.fromEnvironment(
    'GOOGLE_CLIENT_ID',
    defaultValue: '',
  );

  static const String googleClientSecret = String.fromEnvironment(
    'GOOGLE_CLIENT_SECRET',
    defaultValue: '',
  );

  static const String microsoftClientId = String.fromEnvironment(
    'MICROSOFT_CLIENT_ID',
    defaultValue: '',
  );

  static const String microsoftTenantId = String.fromEnvironment(
    'MICROSOFT_TENANT_ID',
    defaultValue: 'common',
  );

  /// Google "Web application" Client ID — required by google_sign_in v7 on
  /// Android as `serverClientId` (the Android Client ID with package name +
  /// SHA-1 must also exist in the same Google Cloud project).
  static const String googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue: '',
  );

  static bool get hasBuiltInGoogle => googleClientId.isNotEmpty;
  static bool get hasBuiltInMicrosoft => microsoftClientId.isNotEmpty;
  static bool get hasGoogleServerClientId => googleServerClientId.isNotEmpty;
}
