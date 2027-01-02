import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_oauth_defaults.dart';
import '../network/resilient_http.dart';

class DesktopAuthFailure implements Exception {
  final String message;
  const DesktopAuthFailure(this.message);
  @override
  String toString() => message;
}

String desktopAuthMessage(Object error) {
  if (error is DesktopAuthFailure) return error.message;
  if (error is TimeoutException)
    return 'Hết thời gian chờ trình duyệt. Hãy đăng nhập lại.';
  if (error is SocketException)
    return 'Không mở được kết nối cục bộ để nhận mã xác thực.';
  if (error is DioException) {
    if (error.response == null)
      return 'Không kết nối được dịch vụ. Kiểm tra mạng rồi thử lại.';
    final data = error.response?.data;
    final reason = data is Map ? data['error'] : null;
    if (reason == 'invalid_client' || reason == 'unauthorized_client') {
      return 'Ứng dụng chưa được chấp nhận. Kiểm tra Client ID, loại ứng dụng Desktop và cấu hình nhà cung cấp.';
    }
    if (error.response?.statusCode == 403)
      return 'Chưa được cấp quyền truy cập. Kiểm tra quyền tài khoản hoặc liên hệ quản trị viên.';
    if (error.requestOptions.uri.path.endsWith('/token'))
      return 'Không đổi được mã xác thực. Đăng nhập lại và kiểm tra cấu hình ứng dụng Windows.';
    return 'Không đọc được hồ sơ tài khoản. Hãy kiểm tra quyền truy cập.';
  }
  return 'Không hoàn tất được thao tác. Kiểm tra tài khoản và cấu hình rồi thử lại.';
}

/// Thrown when no OAuth Client ID is embedded for a cloud provider, so the
/// caller can fall back to the system-account (device sync) path.
class CloudAuthNotConfigured implements Exception {
  const CloudAuthNotConfigured(this.provider);
  final String provider;

  @override
  String toString() =>
      'Chưa cấu hình đăng nhập Cloud cho $provider — dùng tài khoản trên máy.';
}

class DomainSession {
  final String? googleEmail;
  final String? googleAccessToken;
  final bool googleDemoMode;

  final String? microsoftEmail;
  final String? microsoftAccessToken;
  final bool microsoftDemoMode;

  final String? customDomainEmail;
  final String? customDomainAccessToken;

  const DomainSession({
    this.googleEmail,
    this.googleAccessToken,
    this.googleDemoMode = false,
    this.microsoftEmail,
    this.microsoftAccessToken,
    this.microsoftDemoMode = false,
    this.customDomainEmail,
    this.customDomainAccessToken,
  });

  bool get isGoogleSignedIn => googleEmail != null;
  bool get isMicrosoftSignedIn => microsoftEmail != null;
  bool get isCustomDomainSignedIn => customDomainEmail != null;
  bool get hasAnyDomain =>
      isGoogleSignedIn || isMicrosoftSignedIn || isCustomDomainSignedIn;
}

class OAuthConfig {
  final String googleClientId;
  final String googleClientSecret;
  final String microsoftClientId;
  final String microsoftTenantId;
  final String workEmailHint;

  // Generic OIDC / Corporate SSO (Okta, Keycloak, Zoho, Internal Gateway, etc.)
  final String customAuthEndpoint;
  final String customTokenEndpoint;
  final String customContactsApiUrl;
  final String customClientId;
  final String customScopes;

  const OAuthConfig({
    this.googleClientId = '',
    this.googleClientSecret = '',
    this.microsoftClientId = '',
    this.microsoftTenantId = 'common',
    this.workEmailHint = '',
    this.customAuthEndpoint = '',
    this.customTokenEndpoint = '',
    this.customContactsApiUrl = '',
    this.customClientId = '',
    this.customScopes = 'openid profile email offline_access',
  });
}

/// Cross-platform OAuth 2.0 + PKCE service for Google Workspace/Gmail,
/// Microsoft 365/Entra ID, and any Custom OIDC Corporate Domain.
/// Opens the official browser sign-in supporting Password + 2FA/MFA
/// (Google Prompt, Microsoft Authenticator, Passkey, SMS OTP) and stores
/// refresh tokens securely so users only complete 2FA once.
class OAuthService {
  OAuthService._({Dio? dio}) : _dio = dio ?? ResilientHttp.createDio();
  OAuthService.forTesting(Dio dio, {Future<bool> Function(Uri)? openBrowser})
    : _dio = dio,
      _openBrowser = openBrowser;
  Future<bool> Function(Uri)? _openBrowser;
  static final OAuthService instance = OAuthService._();

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  final Dio _dio;

  static const _kGoogleEmail = 'google_email';
  static const _kGoogleToken = 'google_access_token';
  static const _kGoogleRefresh = 'google_refresh_token';
  static const _kGoogleDemo = 'google_demo_mode';

  static const _kMsEmail = 'ms_email';
  static const _kMsToken = 'ms_access_token';
  static const _kMsRefresh = 'ms_refresh_token';
  static const _kMsDemo = 'ms_demo_mode';

  static const _kCustomEmail = 'custom_domain_email';
  static const _kCustomToken = 'custom_domain_access_token';
  static const _kCustomRefresh = 'custom_domain_refresh_token';

  static const _kGoogleClientId = 'oauth_google_client_id';
  static const _kGoogleClientSecret = 'oauth_google_client_secret';
  static const _kMsClientId = 'oauth_ms_client_id';
  static const _kMsTenantId = 'oauth_ms_tenant_id';
  static const _kWorkEmailHint = 'oauth_work_email_hint';

  static const _kCustomAuth = 'oauth_custom_auth_url';
  static const _kCustomTokenUrl = 'oauth_custom_token_url';
  static const _kCustomApiUrl = 'oauth_custom_contacts_api_url';
  static const _kCustomClientId = 'oauth_custom_client_id';
  static const _kCustomScopes = 'oauth_custom_scopes';

  static const List<String> googleScopes = [
    'openid',
    'email',
    'profile',
    'https://www.googleapis.com/auth/contacts',
    'https://www.googleapis.com/auth/contacts.other.readonly',
    'https://www.googleapis.com/auth/directory.readonly',
  ];

  static const List<String> microsoftScopes = [
    'openid',
    'profile',
    'email',
    'offline_access',
    'User.Read',
    'User.ReadBasic.All',
    'Contacts.Read',
    'People.Read',
  ];

  Future<OAuthConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    String googleSecret = '';
    try {
      googleSecret = await _readSecret(_kGoogleClientSecret) ?? '';
    } catch (_) {}

    final savedGoogleId = prefs.getString(_kGoogleClientId) ?? '';
    final savedMsId = prefs.getString(_kMsClientId) ?? '';
    final savedMsTenant = prefs.getString(_kMsTenantId) ?? '';

    return OAuthConfig(
      googleClientId: savedGoogleId.isNotEmpty
          ? savedGoogleId
          : AppOAuthDefaults.googleClientId,
      googleClientSecret: googleSecret.isNotEmpty
          ? googleSecret
          : AppOAuthDefaults.googleClientSecret,
      microsoftClientId: savedMsId.isNotEmpty
          ? savedMsId
          : AppOAuthDefaults.microsoftClientId,
      microsoftTenantId: savedMsTenant.isNotEmpty
          ? savedMsTenant
          : AppOAuthDefaults.microsoftTenantId,
      workEmailHint: prefs.getString(_kWorkEmailHint) ?? '',
      customAuthEndpoint: prefs.getString(_kCustomAuth) ?? '',
      customTokenEndpoint: prefs.getString(_kCustomTokenUrl) ?? '',
      customContactsApiUrl: prefs.getString(_kCustomApiUrl) ?? '',
      customClientId: prefs.getString(_kCustomClientId) ?? '',
      customScopes:
          prefs.getString(_kCustomScopes) ??
          'openid profile email offline_access',
    );
  }

  Future<void> saveConfig(OAuthConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kGoogleClientId, config.googleClientId.trim());
    try {
      if (config.googleClientSecret.trim().isEmpty) {
        await _deleteSecret(_kGoogleClientSecret);
      } else {
        await _writeSecret(
          _kGoogleClientSecret,
          value: config.googleClientSecret.trim(),
        );
      }
    } catch (_) {}

    await prefs.setString(_kMsClientId, config.microsoftClientId.trim());
    await prefs.setString(
      _kMsTenantId,
      config.microsoftTenantId.trim().isEmpty
          ? 'common'
          : config.microsoftTenantId.trim(),
    );
    await prefs.setString(_kWorkEmailHint, config.workEmailHint.trim());

    await prefs.setString(_kCustomAuth, config.customAuthEndpoint.trim());
    await prefs.setString(_kCustomTokenUrl, config.customTokenEndpoint.trim());
    await prefs.setString(_kCustomApiUrl, config.customContactsApiUrl.trim());
    await prefs.setString(_kCustomClientId, config.customClientId.trim());
    await prefs.setString(
      _kCustomScopes,
      config.customScopes.trim().isEmpty
          ? 'openid profile email offline_access'
          : config.customScopes.trim(),
    );
  }

  Future<String?> _readSecret(String key) async {
    try {
      final v = await _secureStorage.read(key: key);
      if (v != null && v.isNotEmpty) return v;
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('fallback_$key');
  }

  Future<void> _writeSecret(String key, {required String value}) async {
    try {
      await _secureStorage.write(key: key, value: value);
      return;
    } catch (_) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('fallback_$key', value);
    }
  }

  Future<void> _deleteSecret(String key) async {
    try {
      await _secureStorage.delete(key: key);
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('fallback_$key');
  }

  Future<DomainSession> loadSession() async {
    final prefs = await SharedPreferences.getInstance();
    final googleToken = await _readSecret(_kGoogleToken);
    final msToken = await _readSecret(_kMsToken);
    final customToken = await _readSecret(_kCustomToken);

    return DomainSession(
      googleEmail: prefs.getString(_kGoogleEmail),
      googleAccessToken: googleToken,
      googleDemoMode: prefs.getBool(_kGoogleDemo) ?? false,
      microsoftEmail: prefs.getString(_kMsEmail),
      microsoftAccessToken: msToken,
      microsoftDemoMode: prefs.getBool(_kMsDemo) ?? false,
      customDomainEmail: prefs.getString(_kCustomEmail),
      customDomainAccessToken: customToken,
    );
  }

  bool _googleNativeInitialized = false;

  Future<void> _ensureGoogleNativeInitialized() async {
    if (_googleNativeInitialized) return;
    await GoogleSignIn.instance.initialize(
      serverClientId: AppOAuthDefaults.hasGoogleServerClientId
          ? AppOAuthDefaults.googleServerClientId
          : null,
    );
    _googleNativeInitialized = true;
  }

  /// Real Google Workspace / Gmail Sign-In:
  /// - On Android: uses Native Google Sign-In (Android system account picker — identical to Google Contacts,
  ///   no browser, no manual Client ID needed once SHA-1 is registered in Google Cloud Console).
  /// - On Desktop: uses OAuth 2.0 + PKCE with offline refresh_token.
  Future<DomainSession> signInGoogle({
    bool demo = false,
    String? emailHint,
  }) async {
    final config = await loadConfig();
    final prefs = await SharedPreferences.getInstance();

    if (demo) {
      await prefs.setString(_kGoogleEmail, emailHint ?? 'demo@coquan.gov.vn');
      await prefs.setBool(_kGoogleDemo, true);
      return loadSession();
    }

    // Native Android Account Picker flow (identical to Google Contacts!)
    // google_sign_in v7 REQUIRES a serverClientId (Web Client ID) on Android.
    if (!kIsWeb &&
        Platform.isAndroid &&
        AppOAuthDefaults.hasGoogleServerClientId) {
      try {
        await _ensureGoogleNativeInitialized();
        final account = await GoogleSignIn.instance.authenticate(
          scopeHint: googleScopes,
        );
        final auth = await account.authorizationClient.authorizeScopes(
          googleScopes,
        );
        final accessToken = auth.accessToken;
        await prefs.setString(_kGoogleEmail, account.email);
        await prefs.setBool(_kGoogleDemo, false);
        await _writeSecret(_kGoogleToken, value: accessToken);
        return await loadSession();
      } on GoogleSignInException catch (e) {
        if (e.code == GoogleSignInExceptionCode.canceled) {
          throw Exception('Bạn đã hủy đăng nhập Google.');
        }
        throw Exception('Google từ chối đăng nhập (${e.code.name}).');
      }
    }

    if (config.googleClientId.isEmpty || kIsWeb) {
      throw const CloudAuthNotConfigured('Google');
    }

    final tokenData = await _performLoopbackPkce(
      authorizationEndpoint: 'https://accounts.google.com/o/oauth2/v2/auth',
      tokenEndpoint: 'https://oauth2.googleapis.com/token',
      clientId: config.googleClientId,
      clientSecret: config.googleClientSecret,
      scopes: googleScopes,
      useLocalhostHost: false,
      loginHint: emailHint ?? config.workEmailHint,
      extraAuthParams: const {
        'access_type': 'offline',
        'prompt': 'consent select_account',
      },
    );

    final accessToken = tokenData['access_token'] as String;
    final refreshToken = tokenData['refresh_token'] as String?;

    final userInfoResp = await _dio.get(
      'https://www.googleapis.com/oauth2/v3/userinfo',
      options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
    );
    return _saveVerifiedSession(
      true,
      userInfoResp.data['email'] as String?,
      accessToken,
      refreshToken,
    );
  }

  /// Refreshes Google access token silently using Native GoogleSignIn on Android
  /// or stored refresh_token on Desktop.
  Future<String?> refreshGoogleTokenIfNeeded() async {
    if (!kIsWeb &&
        Platform.isAndroid &&
        AppOAuthDefaults.hasGoogleServerClientId) {
      try {
        await _ensureGoogleNativeInitialized();
        final auth = await GoogleSignIn.instance.authorizationClient
            .authorizationForScopes(googleScopes);
        if (auth != null && auth.accessToken.isNotEmpty) {
          await _writeSecret(_kGoogleToken, value: auth.accessToken);
          return auth.accessToken;
        }
      } catch (_) {}
    }

    final config = await loadConfig();
    if (config.googleClientId.isEmpty) return null;

    String? refreshToken;
    try {
      refreshToken = await _readSecret(_kGoogleRefresh);
    } catch (_) {}
    if (refreshToken == null || refreshToken.isEmpty) return null;

    try {
      final body = <String, dynamic>{
        'client_id': config.googleClientId,
        'grant_type': 'refresh_token',
        'refresh_token': refreshToken,
      };
      if (config.googleClientSecret.isNotEmpty) {
        body['client_secret'] = config.googleClientSecret;
      }
      final resp = await _dio.post(
        'https://oauth2.googleapis.com/token',
        data: body,
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      final newAccess = resp.data['access_token'] as String?;
      if (newAccess != null) {
        await _writeSecret(_kGoogleToken, value: newAccess);
      }
      return newAccess;
    } catch (_) {
      return null;
    }
  }

  /// Real Microsoft 365 / Entra ID OAuth 2.0 + PKCE Sign-In (Password + 2FA/MFA).
  Future<DomainSession> signInMicrosoft({
    bool demo = false,
    String? emailHint,
  }) async {
    final config = await loadConfig();
    final prefs = await SharedPreferences.getInstance();

    if (demo) {
      await prefs.setString(
        _kMsEmail,
        emailHint ?? 'demo@coquan.onmicrosoft.com',
      );
      await prefs.setBool(_kMsDemo, true);
      return loadSession();
    }

    if (config.microsoftClientId.isEmpty || kIsWeb) {
      throw const CloudAuthNotConfigured('Microsoft 365');
    }

    final effectiveHint = (emailHint ?? config.workEmailHint).trim();
    final tenant = config.microsoftTenantId.trim().isEmpty
        ? 'common'
        : config.microsoftTenantId.trim();

    final tokenData = await _performLoopbackPkce(
      authorizationEndpoint:
          'https://login.microsoftonline.com/$tenant/oauth2/v2.0/authorize',
      tokenEndpoint:
          'https://login.microsoftonline.com/$tenant/oauth2/v2.0/token',
      clientId: config.microsoftClientId,
      scopes: microsoftScopes,
      useLocalhostHost: true,
      loginHint: effectiveHint,
    );

    final accessToken = tokenData['access_token'] as String;
    final refreshToken = tokenData['refresh_token'] as String?;

    final meResp = await _dio.get(
      'https://graph.microsoft.com/v1.0/me',
      options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
    );
    final email =
        (meResp.data['mail'] as String?) ??
        (meResp.data['userPrincipalName'] as String?);
    return _saveVerifiedSession(false, email, accessToken, refreshToken);
  }

  Future<DomainSession> _saveVerifiedSession(
    bool google,
    String? address,
    String access,
    String? refresh,
  ) async {
    final email = address?.trim() ?? '';
    if (email.isEmpty) {
      throw const DesktopAuthFailure(
        'Chưa nhận được địa chỉ tài khoản từ nhà cung cấp.',
      );
    }
    final prefs = await SharedPreferences.getInstance();
    final emailKey = google ? _kGoogleEmail : _kMsEmail;
    final tokenKey = google ? _kGoogleToken : _kMsToken;
    final refreshKey = google ? _kGoogleRefresh : _kMsRefresh;
    final demoKey = google ? _kGoogleDemo : _kMsDemo;
    final oldEmail = prefs.getString(emailKey);
    final oldToken = await _readSecret(tokenKey);
    final oldRefresh = await _readSecret(refreshKey);
    final oldDemo = prefs.getBool(demoKey) ?? false;
    Future<void> store(String key, String? value) =>
        value == null ? _deleteSecret(key) : _writeSecret(key, value: value);
    final nextRefresh = refresh != null && refresh.isNotEmpty
        ? refresh
        : (oldEmail == email && !oldDemo ? oldRefresh : null);
    try {
      await store(tokenKey, access);
      await store(refreshKey, nextRefresh);
      if (await _readSecret(tokenKey) != access ||
          await _readSecret(refreshKey) != nextRefresh ||
          !await prefs.setBool(demoKey, false) ||
          !await prefs.setString(emailKey, email)) {
        throw StateError('session');
      }
      final result = await loadSession();
      if ((google ? result.googleAccessToken : result.microsoftAccessToken) !=
          access) {
        throw StateError('session');
      }
      return result;
    } catch (_) {
      await store(tokenKey, oldToken);
      await store(refreshKey, oldRefresh);
      await prefs.setBool(demoKey, oldDemo);
      if (oldEmail == null) {
        await prefs.remove(emailKey);
      } else {
        await prefs.setString(emailKey, oldEmail);
      }
      throw const DesktopAuthFailure(
        'Không lưu được phiên đăng nhập. Kiểm tra quyền lưu dữ liệu trên máy.',
      );
    }
  }

  /// Refreshes Microsoft access token silently using stored refresh_token.
  Future<String?> refreshMicrosoftTokenIfNeeded() async {
    final config = await loadConfig();
    if (config.microsoftClientId.isEmpty) return null;

    String? refreshToken;
    try {
      refreshToken = await _readSecret(_kMsRefresh);
    } catch (_) {}
    if (refreshToken == null || refreshToken.isEmpty) return null;

    final tenant = config.microsoftTenantId.trim().isEmpty
        ? 'common'
        : config.microsoftTenantId.trim();

    try {
      final resp = await _dio.post(
        'https://login.microsoftonline.com/$tenant/oauth2/v2.0/token',
        data: {
          'client_id': config.microsoftClientId,
          'grant_type': 'refresh_token',
          'refresh_token': refreshToken,
          'scope': microsoftScopes.join(' '),
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      final newAccess = resp.data['access_token'] as String?;
      final newRefresh = resp.data['refresh_token'] as String?;
      if (newAccess != null) {
        await _writeSecret(_kMsToken, value: newAccess);
      }
      if (newRefresh != null) {
        await _writeSecret(_kMsRefresh, value: newRefresh);
      }
      return newAccess;
    } catch (_) {
      return null;
    }
  }

  /// Generic OIDC / Corporate SSO Sign-In (Okta, Keycloak, Zoho, Internal API) with 2FA + PKCE.
  Future<DomainSession> signInCustomDomain({String? emailHint}) async {
    final config = await loadConfig();
    if (config.customAuthEndpoint.isEmpty ||
        config.customTokenEndpoint.isEmpty ||
        config.customClientId.isEmpty ||
        kIsWeb) {
      throw Exception(
        'Vui lòng nhập đầy đủ Auth URL, Token URL và Client ID trong mục Domain khác (OIDC).',
      );
    }

    final scopes = config.customScopes
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();

    final tokenData = await _performLoopbackPkce(
      authorizationEndpoint: config.customAuthEndpoint,
      tokenEndpoint: config.customTokenEndpoint,
      clientId: config.customClientId,
      scopes: scopes,
      useLocalhostHost: true,
      loginHint: emailHint ?? config.workEmailHint,
    );

    final accessToken = tokenData['access_token'] as String;
    final refreshToken = tokenData['refresh_token'] as String?;
    final email = (emailHint ?? config.workEmailHint).trim().isNotEmpty
        ? (emailHint ?? config.workEmailHint).trim()
        : Uri.parse(config.customAuthEndpoint).host;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kCustomEmail, email);
    await _writeSecret(_kCustomToken, value: accessToken);
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await _writeSecret(_kCustomRefresh, value: refreshToken);
    }
    return loadSession();
  }

  Future<String?> refreshCustomDomainTokenIfNeeded() async {
    final config = await loadConfig();
    if (config.customTokenEndpoint.isEmpty || config.customClientId.isEmpty) {
      return null;
    }

    String? refreshToken;
    try {
      refreshToken = await _readSecret(_kCustomRefresh);
    } catch (_) {}
    if (refreshToken == null || refreshToken.isEmpty) return null;

    try {
      final resp = await _dio.post(
        config.customTokenEndpoint,
        data: {
          'client_id': config.customClientId,
          'grant_type': 'refresh_token',
          'refresh_token': refreshToken,
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      final newAccess = resp.data['access_token'] as String?;
      final newRefresh = resp.data['refresh_token'] as String?;
      if (newAccess != null) {
        await _writeSecret(_kCustomToken, value: newAccess);
      }
      if (newRefresh != null) {
        await _writeSecret(_kCustomRefresh, value: newRefresh);
      }
      return newAccess;
    } catch (_) {
      return null;
    }
  }

  /// Request contact creation separately. Never replace the signed-in read
  /// session with credentials returned by an account picker.
  Future<String> createPersonalContact({
    required bool google,
    required String expected,
    required String name,
    required String phone,
    required String email,
  }) async {
    final config = await loadConfig();
    const scope = 'https://www.googleapis.com/auth/contacts';
    final tenant = config.microsoftTenantId.trim().isEmpty
        ? 'common'
        : config.microsoftTenantId.trim();
    final issuer = 'https://login.microsoftonline.com/$tenant/oauth2/v2.0';
    final String token;
    if (google &&
        Platform.isAndroid &&
        AppOAuthDefaults.hasGoogleServerClientId) {
      await _ensureGoogleNativeInitialized();
      final account = await GoogleSignIn.instance.authenticate(
        scopeHint: const [scope],
      );
      if (account.email.toLowerCase() != expected.toLowerCase()) {
        throw StateError('account');
      }
      token = (await account.authorizationClient.authorizeScopes(const [scope]))
          .accessToken;
    } else {
      final result = await _performLoopbackPkce(
        authorizationEndpoint: google
            ? 'https://accounts.google.com/o/oauth2/v2/auth'
            : '$issuer/authorize',
        tokenEndpoint: google
            ? 'https://oauth2.googleapis.com/token'
            : '$issuer/token',
        clientId: google ? config.googleClientId : config.microsoftClientId,
        clientSecret: google ? config.googleClientSecret : '',
        scopes: google
            ? const ['openid', 'email', scope]
            : const ['User.Read', 'Contacts.ReadWrite'],
        useLocalhostHost: !google,
        loginHint: expected,
      );
      token = result['access_token'] as String;
    }
    final options = Options(
      headers: {'Authorization': 'Bearer $token'},
      followRedirects: false,
    );
    final me = (await _dio.get(
      google
          ? 'https://www.googleapis.com/oauth2/v3/userinfo'
          : 'https://graph.microsoft.com/v1.0/me',
      options: options,
    )).data;
    final actual = google
        ? me['email']
        : (me['mail'] ?? me['userPrincipalName']);
    if (actual is! String || actual.toLowerCase() != expected.toLowerCase()) {
      throw StateError('account');
    }
    final response = await _dio.post(
      google
          ? 'https://people.googleapis.com/v1/people:createContact'
          : 'https://graph.microsoft.com/v1.0/me/contacts',
      options: options,
      data: google
          ? {
              'names': [
                {'givenName': name},
              ],
              'phoneNumbers': [
                {'value': phone, 'type': 'mobile'},
              ],
              if (email.isNotEmpty)
                'emailAddresses': [
                  {'value': email},
                ],
            }
          : {
              'givenName': name,
              'displayName': name,
              'mobilePhone': phone,
              if (email.isNotEmpty)
                'emailAddresses': [
                  {'address': email, 'name': name},
                ],
            },
    );
    return response.data[google ? 'resourceName' : 'id'] as String;
  }

  /// Strips synthesized metadata lines (`Biệt danh:`, `Ngày sinh:`, `Nhóm:`,
  /// `Nhãn:`, `Mã NV:`, auto-sync boilerplate, and existing `userDefined` keys)
  /// so writing `AppContact.notes` back to Google `biographies` never duplicates
  /// structured fields or pollutes real user notes.
  static String stripSynthesizedNoteMetadata(
    String? rawNotes, {
    Set<String> customKeys = const {},
  }) {
    if (rawNotes == null || rawNotes.trim().isEmpty) return '';
    final normalizedKeys = {
      'biệt danh',
      'ngày sinh',
      'sinh nhật',
      'nhóm',
      'nhãn',
      'mã nv',
      for (final k in customKeys)
        if (k.trim().isNotEmpty) k.trim().toLowerCase(),
    };
    final kept = <String>[];
    for (final line in rawNotes.split('\n')) {
      final t = line.trim();
      if (t.isEmpty) continue;
      if (t.startsWith('Tự động đồng bộ từ ') ||
          t.startsWith('Đồng bộ từ ') ||
          t.startsWith('Đọc từ danh bạ ') ||
          t.startsWith('Danh bạ toàn cơ quan ') ||
          t.startsWith('Đồng nghiệp liên hệ ') ||
          t.startsWith('Danh bạ Outlook ')) {
        continue;
      }
      final colonIdx = t.indexOf(':');
      if (colonIdx > 0) {
        final key = t.substring(0, colonIdx).trim().toLowerCase();
        if (normalizedKeys.contains(key)) continue;
      }
      kept.add(line);
    }
    return kept.join('\n').trim();
  }

  /// Creates a full-field contact on Google Contacts via People API.
  Future<String> createGoogleContactFull({
    required String accessToken,
    required String displayName,
    required List<String> phones,
    required List<String> emails,
    String? company,
    String? department,
    String? jobTitle,
    String? address,
    String? notes,
  }) async {
    final orgMap = <String, dynamic>{
      if (company != null && company.trim().isNotEmpty) 'name': company.trim(),
      if (department != null && department.trim().isNotEmpty)
        'department': department.trim(),
      if (jobTitle != null && jobTitle.trim().isNotEmpty)
        'title': jobTitle.trim(),
    };
    final cleanBio = stripSynthesizedNoteMetadata(notes);
    final response = await ResilientHttp.withRetry(
      () => _dio.post(
        'https://people.googleapis.com/v1/people:createContact',
        options: Options(
          headers: {'Authorization': 'Bearer $accessToken'},
          followRedirects: false,
        ),
        data: {
          'names': [
            {'displayName': displayName, 'givenName': displayName},
          ],
          if (phones.isNotEmpty)
            'phoneNumbers': [
              for (var i = 0; i < phones.length; i++)
                {'value': phones[i], 'type': i == 0 ? 'mobile' : 'work'},
            ],
          if (emails.isNotEmpty)
            'emailAddresses': [
              for (final e in emails) {'value': e},
            ],
          if (orgMap.isNotEmpty) 'organizations': [orgMap],
          if (address != null && address.trim().isNotEmpty)
            'addresses': [
              {'formattedValue': address.trim()},
            ],
          if (cleanBio.isNotEmpty)
            'biographies': [
              {'value': cleanBio, 'contentType': 'TEXT_PLAIN'},
            ],
        },
      ),
    );
    return (response.data['resourceName'] as String?) ?? '';
  }

  /// Safely updates an existing Google Contact without overwriting untouched
  /// fields (such as structured addresses, birthdays, labels, custom fields,
  /// or existing organizations/biographies when omitted).
  Future<void> updateGoogleContactFull({
    Set<String>? changedFields,
    required String accessToken,
    required String resourceName,
    required String displayName,
    required List<String> phones,
    required List<String> emails,
    String? company,
    String? department,
    String? jobTitle,
    String? address,
    String? notes,
    bool clearEmptyFields = false,
  }) async {
    final headers = {'Authorization': 'Bearer $accessToken'};
    final metaResp = await ResilientHttp.withRetry(
      () => _dio.get(
        'https://people.googleapis.com/v1/$resourceName',
        queryParameters: const {
          'personFields':
              'metadata,organizations,addresses,biographies,userDefined',
        },
        options: Options(headers: headers, followRedirects: false),
      ),
    );
    final personData = (metaResp.data as Map?) ?? const {};
    final etag = personData['etag'] as String?;
    final existingOrgs = (personData['organizations'] as List?) ?? const [];
    final existingBios = (personData['biographies'] as List?) ?? const [];
    final existingUserDefined =
        (personData['userDefined'] as List?) ?? const [];

    final customKeys = <String>{
      for (final item in existingUserDefined)
        if (item is Map && item['key'] is String)
          (item['key'] as String).trim(),
    };

    final existingLocation =
        existingOrgs.isNotEmpty && existingOrgs.first is Map
        ? ((existingOrgs.first as Map)['location'] as String?)?.trim()
        : null;

    final orgMap = <String, dynamic>{
      if (company != null && company.trim().isNotEmpty) 'name': company.trim(),
      if (department != null && department.trim().isNotEmpty)
        'department': department.trim(),
      if (jobTitle != null && jobTitle.trim().isNotEmpty)
        'title': jobTitle.trim(),
      if (existingLocation != null && existingLocation.isNotEmpty)
        'location': existingLocation,
    };

    final updateFields = <String>['names', 'phoneNumbers', 'emailAddresses'];
    final payload = <String, dynamic>{
      if (etag != null) 'etag': etag,
      'names': [
        {'displayName': displayName, 'givenName': displayName},
      ],
      'phoneNumbers': [
        for (var i = 0; i < phones.length; i++)
          {'value': phones[i], 'type': i == 0 ? 'mobile' : 'work'},
      ],
      'emailAddresses': [
        for (final e in emails) {'value': e},
      ],
    };

    final hasOrgValues =
        (company != null && company.trim().isNotEmpty) ||
        (department != null && department.trim().isNotEmpty) ||
        (jobTitle != null && jobTitle.trim().isNotEmpty);
    if (hasOrgValues) {
      updateFields.add('organizations');
      payload['organizations'] = [orgMap];
    } else if (clearEmptyFields && existingOrgs.isNotEmpty) {
      updateFields.add('organizations');
      payload['organizations'] = const [];
    }

    if (address != null && address.trim().isNotEmpty) {
      updateFields.add('addresses');
      payload['addresses'] = [
        {'formattedValue': address.trim()},
      ];
    }

    if (notes != null) {
      final cleanBio = stripSynthesizedNoteMetadata(
        notes,
        customKeys: customKeys,
      );
      if (cleanBio.isNotEmpty) {
        updateFields.add('biographies');
        payload['biographies'] = [
          {'value': cleanBio, 'contentType': 'TEXT_PLAIN'},
        ];
      } else if (clearEmptyFields && existingBios.isNotEmpty) {
        updateFields.add('biographies');
        payload['biographies'] = const [];
      }
    }

    if (changedFields != null) {
      updateFields.removeWhere((field) => !changedFields.contains(field));
      payload.removeWhere(
        (key, _) => key != 'etag' && !updateFields.contains(key),
      );
    }
    if (updateFields.isEmpty) return;
    await ResilientHttp.withRetry(
      () => _dio.patch(
        'https://people.googleapis.com/v1/$resourceName:updateContact',
        queryParameters: {'updatePersonFields': updateFields.join(',')},
        options: Options(headers: headers, followRedirects: false),
        data: payload,
      ),
    );
  }

  /// Updates only phoneNumbers on Google Contacts so labels, birthdays, notes,
  /// and custom fields remain untouched.
  Future<void> updateGoogleContactPhones({
    required String accessToken,
    required String resourceName,
    required List<String> phones,
  }) async {
    final headers = {'Authorization': 'Bearer $accessToken'};
    final metaResp = await ResilientHttp.withRetry(
      () => _dio.get(
        'https://people.googleapis.com/v1/$resourceName',
        queryParameters: const {'personFields': 'metadata'},
        options: Options(headers: headers, followRedirects: false),
      ),
    );
    final etag = metaResp.data['etag'] as String?;

    await ResilientHttp.withRetry(
      () => _dio.patch(
        'https://people.googleapis.com/v1/$resourceName:updateContact',
        queryParameters: const {'updatePersonFields': 'phoneNumbers'},
        options: Options(headers: headers, followRedirects: false),
        data: {
          if (etag != null) 'etag': etag,
          'phoneNumbers': [
            for (var i = 0; i < phones.length; i++)
              {'value': phones[i], 'type': i == 0 ? 'mobile' : 'work'},
          ],
        },
      ),
    );
  }

  /// Returns a fresh Google access token (refreshing silently if possible).
  Future<String?> getValidGoogleAccessToken() async {
    final refreshed = await refreshGoogleTokenIfNeeded();
    if (refreshed != null && refreshed.isNotEmpty) return refreshed;
    try {
      final stored = await _readSecret(_kGoogleToken);
      if (stored != null && stored.isNotEmpty) return stored;
    } catch (_) {}
    return null;
  }

  Future<DomainSession> signOutGoogle() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kGoogleEmail);
    await prefs.remove(_kGoogleDemo);
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _ensureGoogleNativeInitialized();
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
    try {
      await _deleteSecret(_kGoogleToken);
      await _deleteSecret(_kGoogleRefresh);
    } catch (_) {}
    return loadSession();
  }

  Future<DomainSession> signOutMicrosoft() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kMsEmail);
    await prefs.remove(_kMsDemo);
    try {
      await _deleteSecret(_kMsToken);
      await _deleteSecret(_kMsRefresh);
    } catch (_) {}
    return loadSession();
  }

  Future<DomainSession> signOutCustomDomain() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kCustomEmail);
    try {
      await _deleteSecret(_kCustomToken);
      await _deleteSecret(_kCustomRefresh);
    } catch (_) {}
    return loadSession();
  }

  /// Standard RFC 8252 Loopback OAuth 2.0 + PKCE flow for Mobile & Desktop.
  Future<Map<String, dynamic>> _performLoopbackPkce({
    required String authorizationEndpoint,
    required String tokenEndpoint,
    required String clientId,
    required List<String> scopes,
    required bool useLocalhostHost,
    String clientSecret = '',
    String? loginHint,
    Map<String, String> extraAuthParams = const {},
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = useLocalhostHost
        ? 'http://localhost:${server.port}'
        : 'http://127.0.0.1:${server.port}/callback';

    final authPath = useLocalhostHost ? '/' : '/callback';
    final state = _generateCodeVerifier();
    final verifier = _generateCodeVerifier();
    final challenge = base64UrlEncode(
      sha256.convert(utf8.encode(verifier)).bytes,
    ).replaceAll('=', '');

    final params = <String, String>{
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'response_type': 'code',
      'scope': scopes.join(' '),
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'prompt': 'select_account',
      ...extraAuthParams,
      'state': state,
    };
    if (loginHint != null && loginHint.trim().isNotEmpty) {
      params['login_hint'] = loginHint.trim();
    }

    final authUri = Uri.parse(authorizationEndpoint)
        .replace(queryParameters: params);

    final isMobile = !kIsWeb && (Platform.isAndroid || Platform.isIOS);
    final launchMode = isMobile
        ? LaunchMode.inAppBrowserView
        : LaunchMode.externalApplication;

    try {
      if (!await (_openBrowser?.call(authUri) ??
          launchUrl(authUri, mode: launchMode))) {
        throw const DesktopAuthFailure('Không mở được trình duyệt mặc định.');
      }
      final callbackReq = await server
          .firstWhere((req) {
            final q = req.uri.queryParameters;
            if (req.method == 'GET' &&
                req.uri.path == authPath &&
                q['state'] == state &&
                (q.containsKey('code') || q.containsKey('error'))) {
              return true;
            }
            req.response.statusCode = HttpStatus.noContent;
            req.response.close();
            return false;
          })
          .timeout(const Duration(minutes: 5));
      final query = callbackReq.uri.queryParameters;
      final code = query['code'];
      final denied = query.containsKey('error') || code == null || code.isEmpty;
      final message = denied
          ? 'Chưa được cấp quyền. Quay lại AppContact để thử lại.'
          : 'Đã nhận mã xác thực. Quay lại AppContact để xem kết quả kết nối.';
      callbackReq.response
        ..headers.contentType = ContentType.html
        ..headers.set('Cache-Control', 'no-store')
        ..write(
          '<!doctype html><html lang="vi"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>AppContact</title><body style="font:18px system-ui;text-align:center;padding:10vh 8%;background:#f2f2f7"><h2>AppContact</h2><p>$message</p></body></html>',
        );
      await callbackReq.response.close();
      if (isMobile) {
        try {
          await closeInAppWebView();
        } catch (_) {}
      }
      if (denied) {
        throw const DesktopAuthFailure(
          'Đăng nhập bị hủy hoặc chưa được cấp quyền. Với tài khoản cơ quan, hãy kiểm tra quyền với quản trị viên.',
        );
      }

      final tokenBody = <String, dynamic>{
        'client_id': clientId,
        'code': code,
        'code_verifier': verifier,
        'redirect_uri': redirectUri,
        'grant_type': 'authorization_code',
      };
      if (clientSecret.trim().isNotEmpty) {
        tokenBody['client_secret'] = clientSecret.trim();
      }

      final tokenResponse = await _dio.post(
        tokenEndpoint,
        data: tokenBody,
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      final data = tokenResponse.data;
      if (data is! Map ||
          data['access_token'] is! String ||
          (data['access_token'] as String).isEmpty) {
        throw const DesktopAuthFailure(
          'Nhà cung cấp chưa trả về phiên đăng nhập hợp lệ.',
        );
      }
      return Map<String, dynamic>.from(data);
    } finally {
      await server.close(force: true);
    }
  }

  String _generateCodeVerifier() {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final rand = Random.secure();
    return List.generate(64, (_) => chars[rand.nextInt(chars.length)]).join();
  }
}
