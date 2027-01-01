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
  final String workEmailHint;

  const OAuthConfig({
    this.googleClientId = '',
    this.microsoftClientId = '',
    this.microsoftTenantId = 'common',
    this.workEmailHint = '',
  });
}

/// Cross-platform OAuth 2.0 + PKCE service for Google Workspace & Microsoft 365.
/// Opens the official Microsoft / Google browser login supporting Password + 2FA/MFA
/// (Microsoft Authenticator, SMS OTP, Passkey) and stores refresh tokens securely
/// so users only complete 2FA once.
class OAuthService {
  OAuthService._();
  static final OAuthService instance = OAuthService._();

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  final Dio _dio = Dio();

  static const _kGoogleEmail = 'google_email';
  static const _kGoogleToken = 'google_access_token';
  static const _kGoogleRefresh = 'google_refresh_token';
  static const _kGoogleDemo = 'google_demo_mode';

  static const _kMsEmail = 'ms_email';
  static const _kMsToken = 'ms_access_token';
  static const _kMsRefresh = 'ms_refresh_token';
  static const _kMsDemo = 'ms_demo_mode';

  static const _kGoogleClientId = 'oauth_google_client_id';
  static const _kMsClientId = 'oauth_ms_client_id';
  static const _kMsTenantId = 'oauth_ms_tenant_id';
  static const _kWorkEmailHint = 'oauth_work_email_hint';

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
    'People.Read',
  ];

  Future<OAuthConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    return OAuthConfig(
      googleClientId: prefs.getString(_kGoogleClientId) ?? '',
      microsoftClientId: prefs.getString(_kMsClientId) ?? '',
      microsoftTenantId: prefs.getString(_kMsTenantId) ?? 'common',
      workEmailHint: prefs.getString(_kWorkEmailHint) ?? '',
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
    await prefs.setString(_kWorkEmailHint, config.workEmailHint.trim());
  }

  Future<DomainSession> loadSession() async {
    final prefs = await SharedPreferences.getInstance();
    String? googleToken;
    String? msToken;
    try {
      googleToken = await _secureStorage.read(key: _kGoogleToken);
      msToken = await _secureStorage.read(key: _kMsToken);
    } catch (_) {}

    return DomainSession(
      googleEmail: prefs.getString(_kGoogleEmail),
      googleAccessToken: googleToken,
      googleDemoMode: prefs.getBool(_kGoogleDemo) ?? false,
      microsoftEmail: prefs.getString(_kMsEmail),
      microsoftAccessToken: msToken,
      microsoftDemoMode: prefs.getBool(_kMsDemo) ?? false,
    );
  }

  /// Real Google OAuth 2.0 + PKCE Sign-In (supports Password + 2FA).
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

    if (config.googleClientId.isEmpty || kIsWeb) {
      throw Exception(
        'Chưa nhập Google OAuth Client ID. Vui lòng dán Client ID từ Google Cloud Console để đăng nhập thật.',
      );
    }

    final tokenData = await _performLoopbackPkce(
      authorizationEndpoint: 'https://accounts.google.com/o/oauth2/v2/auth',
      tokenEndpoint: 'https://oauth2.googleapis.com/token',
      clientId: config.googleClientId,
      scopes: googleScopes,
      useLocalhostHost: false,
      loginHint: emailHint ?? config.workEmailHint,
    );

    final accessToken = tokenData['access_token'] as String;
    final refreshToken = tokenData['refresh_token'] as String?;

    final userInfoResp = await _dio.get(
      'https://www.googleapis.com/oauth2/v3/userinfo',
      options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
    );
    final email = (userInfoResp.data['email'] as String?) ?? 'Google Workspace';

    await prefs.setString(_kGoogleEmail, email);
    await prefs.setBool(_kGoogleDemo, false);
    await _secureStorage.write(key: _kGoogleToken, value: accessToken);
    if (refreshToken != null) {
      await _secureStorage.write(key: _kGoogleRefresh, value: refreshToken);
    }
    return loadSession();
  }

  /// Real Microsoft 365 / Entra ID OAuth 2.0 + PKCE Sign-In.
  /// Opens official Microsoft login supporting Corporate Email + Password + 2FA/MFA.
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
      throw Exception(
        'Chưa nhập Microsoft Application (Client) ID. Vui lòng dán Client ID từ Microsoft Entra ID để mở trang đăng nhập Microsoft 365 + 2FA.',
      );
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
    final email = (meResp.data['mail'] as String?) ??
        (meResp.data['userPrincipalName'] as String?) ??
        (effectiveHint.isNotEmpty ? effectiveHint : 'Microsoft 365');

    await prefs.setString(_kMsEmail, email);
    await prefs.setBool(_kMsDemo, false);
    await _secureStorage.write(key: _kMsToken, value: accessToken);
    if (refreshToken != null) {
      await _secureStorage.write(key: _kMsRefresh, value: refreshToken);
    }
    return loadSession();
  }

  /// Refreshes Microsoft access token silently using stored refresh_token
  /// so user does NOT need to re-enter password or 2FA.
  Future<String?> refreshMicrosoftTokenIfNeeded() async {
    final config = await loadConfig();
    if (config.microsoftClientId.isEmpty) return null;

    String? refreshToken;
    try {
      refreshToken = await _secureStorage.read(key: _kMsRefresh);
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
        await _secureStorage.write(key: _kMsToken, value: newAccess);
      }
      if (newRefresh != null) {
        await _secureStorage.write(key: _kMsRefresh, value: newRefresh);
      }
      return newAccess;
    } catch (_) {
      return null;
    }
  }

  Future<DomainSession> signOutGoogle() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kGoogleEmail);
    await prefs.remove(_kGoogleDemo);
    try {
      await _secureStorage.delete(key: _kGoogleToken);
      await _secureStorage.delete(key: _kGoogleRefresh);
    } catch (_) {}
    return loadSession();
  }

  Future<DomainSession> signOutMicrosoft() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kMsEmail);
    await prefs.remove(_kMsDemo);
    try {
      await _secureStorage.delete(key: _kMsToken);
      await _secureStorage.delete(key: _kMsRefresh);
    } catch (_) {}
    return loadSession();
  }

  /// Standard RFC 8252 Loopback OAuth 2.0 + PKCE flow for Mobile & Desktop.
  /// Uses `http://localhost:<port>` for Microsoft Entra ID and `http://127.0.0.1:<port>/callback` for Google.
  Future<Map<String, dynamic>> _performLoopbackPkce({
    required String authorizationEndpoint,
    required String tokenEndpoint,
    required String clientId,
    required List<String> scopes,
    required bool useLocalhostHost,
    String? loginHint,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = useLocalhostHost
        ? 'http://localhost:${server.port}'
        : 'http://127.0.0.1:${server.port}/callback';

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
    };
    if (loginHint != null && loginHint.trim().isNotEmpty) {
      params['login_hint'] = loginHint.trim();
    }

    final authUri = Uri.parse(authorizationEndpoint).replace(
      queryParameters: params,
    );

    if (!await launchUrl(authUri, mode: LaunchMode.externalApplication)) {
      await server.close(force: true);
      throw Exception('Không thể mở trình duyệt đăng nhập.');
    }

    try {
      final request = await server.first.timeout(const Duration(minutes: 5));
      final code = request.uri.queryParameters['code'];
      final error = request.uri.queryParameters['error'];
      final errorDesc = request.uri.queryParameters['error_description'];

      request.response
        ..statusCode = 200
        ..headers.contentType = ContentType.html
        ..write(
          '<!DOCTYPE html><html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
          '<body style="font-family:-apple-system,sans-serif;text-align:center;padding:48px 20px;background:#F2F2F7;color:#1C1C1E;">'
          '<div style="max-width:420px;margin:auto;background:#fff;padding:28px;border-radius:18px;">'
          '<h2 style="margin-top:0;color:${error == null ? "#34C759" : "#FF3B30"}">'
          '${error == null ? "Đăng nhập AppContact thành công!" : "Đăng nhập chưa hoàn tất"}</h2>'
          '<p style="color:#6C6C70;font-size:14px;">'
          '${error == null ? "Bạn hãy quay lại ứng dụng AppContact — danh bạ cơ quan đang tự động tải về." : (errorDesc ?? error)}'
          '</p></div></body></html>',
        );
      await request.response.close();

      if (error != null || code == null) {
        throw Exception(errorDesc ?? error ?? 'Không nhận được mã xác thực');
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
