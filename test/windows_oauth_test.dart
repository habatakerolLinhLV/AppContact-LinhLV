import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:app_contact/core/auth/oauth_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final google in [true, false]) {
    test(
      'Desktop loopback rejects unrelated callbacks and persists verified ${google ? "Google" : "Microsoft"} identity',
      () async {
        SharedPreferences.setMockInitialValues({
          'oauth_google_client_id': 'google-test',
          'oauth_ms_client_id': 'ms-test',
        });
        final dio = Dio();
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final token = options.uri.path.endsWith('/token');
              if (token) {
                expect(options.data['code'], 'correct');
              }
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: token
                      ? {'access_token': 'sample', 'refresh_token': 'renew'}
                      : {
                          google ? 'email' : 'userPrincipalName':
                              'work@example.org',
                        },
                ),
              );
            },
          ),
        );
        final finished = Completer<void>();
        final auth = OAuthService.forTesting(
          dio,
          openBrowser: (uri) async {
            final q = uri.queryParameters;
            expect(q['state'], isNotEmpty);
            expect(q['code_challenge_method'], 'S256');
            final callback = Uri.parse(q['redirect_uri']!)
                .replace(host: '127.0.0.1');
            Future<void> visit() async {
              final client = HttpClient()..findProxy = (_) => 'DIRECT';
              try {
                for (final ok in [false, true]) {
                  final req = await client.getUrl(
                    callback.replace(
                      queryParameters: {
                        'state': ok ? q['state']! : 'bad',
                        'code': ok ? 'correct' : 'wrong',
                      },
                    ),
                  );
                  final response = await req.close();
                  expect(response.statusCode, ok ? 200 : 204);
                  final html = await utf8.decoder.bind(response).join();
                  if (ok) expect(html, contains('Đã nhận mã xác thực'));
                }
              } finally {
                client.close(force: true);
              }
            }

            finished.complete(visit());
            return true;
          },
        );
        final result =
            await (google ? auth.signInGoogle() : auth.signInMicrosoft())
                .timeout(const Duration(seconds: 12));
        await finished.future;
        expect(
          google ? result.googleEmail : result.microsoftEmail,
          'work@example.org',
        );
        final saved = await auth.loadSession();
        expect(
          google ? saved.googleAccessToken : saved.microsoftAccessToken,
          'sample',
        );
      },
    );
  }
}
