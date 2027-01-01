import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

class DomainSession {
  final String? googleEmail;
  final String? googleAccessToken;
  final bool googleDemoMode;
  final String? microsoftEmail;
  final String? microsoftAccessToken;
  final bool microsoftDemoMode;

  const DomainSession({
    this.googleEmail,
    this.googleAccessToken,
    this.googleDemoMode = false,
    this.microsoftEmail,
    this.microsoftAccessToken,
    this.microsoftDemoMode = false,
  });

  bool get isGoogleSignedIn => googleEmail != null;
  bool get isMicrosoftSignedIn => microsoftEmail != null;
  bool get hasAnyDomain => isGoogleSignedIn || isMicrosoftSignedIn;
}

class OAuthConfig {
  final String googleClientId;
  final String microsoftClientId;
  final String microsoftTenantId;

  const OAuthConfig({
    this.googleClientId = '',
    this.microsoftClientId = '',
    this.microsoftTenantId = 'common',
  });
}

/// Cross-platform OAuth 2.0 + PKCE service for Google Workspace & Microsoft 365.
/// Uses localhost loopback redirect on Desktop/Mobile when Client IDs are set,
/// and supports one-click Demo Domain Sign-In when no Client ID is configured yet.
class OAuthService {
  OAuthService._();
  static final OAuthService instance = OAuthService._();

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  final Dio _dio = Dio();

  static const _kGoogleEmail = 'google_email';
  static const _kGoogleToken = 'google_access_token';
  static const _kGoogleDemo = 'google_demo_mode';
  static const _kMsEmail = 'ms_email';
  static const _kMsToken = 'ms_access_token';
  static const _kMsDemo = 'ms_demo_mode';

  static const _kGoogleClientId = 'oauth_google_client_id';
  static const _kMsClientId = 'oauth_ms_client_id';
  static const _kMsTenantId = 'oauth_ms_tenant_id';

  static const List<String> googleScopes = [
    'openid',
    'email',
    'profile',
    'https://www.googleapis.com/auth/contacts.readonly',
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
  ];

  Future<OAuthConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    return OAuthConfig(
      googleClientId: prefs.getString(_kGoogleClientId) ?? '',
      microsoftClientId: prefs.getString(_kMsClientId) ?? '',
      microsoftTenantId: prefs.getString(_kMsTenantId) ?? 'common',
    );
  }

  Future<void> saveConfig(OAuthConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kGoogleClientId, config.googleClientId.trim());
    await prefs.setString(_kMsClientId, config.microsoftClientId.trim());
    await prefs.setString(
      _kMsTenantId,
      config.microsoftTenantId.trim().isEmpty
          ? 'common'
          : config.microsoftTenantId.trim(),
    );
  }

  Future<DomainSession> loadSession() async {
    final prefs = await SharedPreferences.getInstance();
    String? googleToken;
    String? msToken;
    try {
      googleToken = await _secureStorage.read(key: _kGoogleToken);
      msToken = await _secureStorage.read(key: _kMsToken);
    } catch (_) {
      // Fallback safely if platform keyring is unavailable
    }

    return DomainSession(
      googleEmail: prefs.getString(_kGoogleEmail),
      googleAccessToken: googleToken,
      googleDemoMode: prefs.getBool(_kGoogleDemo) ?? false,
      microsoftEmail: prefs.getString(_kMsEmail),
      microsoftAccessToken: msToken,
      microsoftDemoMode: prefs.getBool(_kMsDemo) ?? false,
    );
  }

  /// One-click Google Workspace / Personal Sign-In.
  /// If a Google OAuth Client ID is configured, launches real Google OAuth 2.0 + PKCE.
  /// Otherwise activates seamless Demo Domain mode with the chosen demo email.
  Future<DomainSession> signInGoogle({String? demoEmail}) async {
    final config = await loadConfig();
    final prefs = await SharedPreferences.getInstance();

    if (config.googleClientId.isEmpty || kIsWeb) {
      final email = demoEmail ?? 'linh.lv@coquan.gov.vn';
      await prefs.setString(_kGoogleEmail, email);
      await prefs.setBool(_kGoogleDemo, true);
      return loadSession();
    }

    final tokenData = await _performLoopbackPkce(
      authorizationEndpoint: 'https://accounts.google.com/o/oauth2/v2/auth',
      tokenEndpoint: 'https://oauth2.googleapis.com/token',
      clientId: config.googleClientId,
      scopes: googleScopes,
    );

    final accessToken = tokenData['access_token'] as String;
    final userInfoResp = await _dio.get(
      'https://www.googleapis.com/oauth2/v3/userinfo',
      options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
    );
    final email = (userInfoResp.data['email'] as String?) ?? 'Google Workspace';

    await prefs.setString(_kGoogleEmail, email);
    await prefs.setBool(_kGoogleDemo, false);
    await _secureStorage.write(key: _kGoogleToken, value: accessToken);
    return loadSession();
  }

  /// One-click Microsoft 365 / Entra ID Sign-In.
  Future<DomainSession> signInMicrosoft({String? demoEmail}) async {
    final config = await loadConfig();
    final prefs = await SharedPreferences.getInstance();

    if (config.microsoftClientId.isEmpty || kIsWeb) {
      final email = demoEmail ?? 'linh.lv@coquan.onmicrosoft.com';
      await prefs.setString(_kMsEmail, email);
      await prefs.setBool(_kMsDemo, true);
      return loadSession();
    }

    final tenant = config.microsoftTenantId;
    final tokenData = await _performLoopbackPkce(
      authorizationEndpoint:
          'https://login.microsoftonline.com/$tenant/oauth2/v2.0/authorize',
      tokenEndpoint:
          'https://login.microsoftonline.com/$tenant/oauth2/v2.0/token',
      clientId: config.microsoftClientId,
      scopes: microsoftScopes,
    );

    final accessToken = tokenData['access_token'] as String;
    final meResp = await _dio.get(
      'https://graph.microsoft.com/v1.0/me',
      options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
    );
    final email = (meResp.data['mail'] as String?) ??
        (meResp.data['userPrincipalName'] as String?) ??
        'Microsoft 365';

    await prefs.setString(_kMsEmail, email);
    await prefs.setBool(_kMsDemo, false);
    await _secureStorage.write(key: _kMsToken, value: accessToken);
    return loadSession();
  }

  Future<DomainSession> signOutGoogle() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kGoogleEmail);
    await prefs.remove(_kGoogleDemo);
    try {
      await _secureStorage.delete(key: _kGoogleToken);
    } catch (_) {}
    return loadSession();
  }

  Future<DomainSession> signOutMicrosoft() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kMsEmail);
    await prefs.remove(_kMsDemo);
    try {
      await _secureStorage.delete(key: _kMsToken);
    } catch (_) {}
    return loadSession();
  }

  /// Standard RFC 8252 Loopback OAuth 2.0 + PKCE flow for native apps.
  Future<Map<String, dynamic>> _performLoopbackPkce({
    required String authorizationEndpoint,
    required String tokenEndpoint,
    required String clientId,
    required List<String> scopes,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = 'http://127.0.0.1:${server.port}/callback';

    final verifier = _generateCodeVerifier();
    final challenge = base64UrlEncode(
      sha256.convert(utf8.encode(verifier)).bytes,
    ).replaceAll('=', '');

    final authUri = Uri.parse(authorizationEndpoint).replace(
      queryParameters: {
        'client_id': clientId,
        'redirect_uri': redirectUri,
        'response_type': 'code',
        'scope': scopes.join(' '),
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        'prompt': 'select_account',
      },
    );

    if (!await launchUrl(authUri, mode: LaunchMode.externalApplication)) {
      await server.close(force: true);
      throw Exception('Không thể mở trình duyệt đăng nhập.');
    }

    try {
      final request = await server.first.timeout(const Duration(minutes: 3));
      final code = request.uri.queryParameters['code'];
      final error = request.uri.queryParameters['error'];

      request.response
        ..statusCode = 200
        ..headers.contentType = ContentType.html
        ..write(
          '<html><body style="font-family:-apple-system,sans-serif;text-align:center;padding:48px;">'
          '<h2>${error == null ? "Đăng nhập AppContact thành công!" : "Đăng nhập bị hủy"}</h2>'
          '<p>Bạn có thể đóng tab này và quay lại ứng dụng AppContact.</p>'
          '</body></html>',
        );
      await request.response.close();

      if (error != null || code == null) {
        throw Exception('Xác thực OAuth thất bại: ${error ?? "không có mã"}');
      }

      final tokenResponse = await _dio.post(
        tokenEndpoint,
        data: {
          'client_id': clientId,
          'code': code,
          'code_verifier': verifier,
          'redirect_uri': redirectUri,
          'grant_type': 'authorization_code',
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      return Map<String, dynamic>.from(tokenResponse.data as Map);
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
