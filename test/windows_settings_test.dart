import 'package:app_contact/core/auth/oauth_service.dart';
import 'package:app_contact/presentation/controllers/contact_controller.dart';
import 'package:app_contact/presentation/widgets/account_signin_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dio/dio.dart';

class _Controller extends ContactController {
  @override
  Future<String> connectGoogle({String? emailHint}) async {
    throw const CloudAuthNotConfigured('Google');
  }

  @override
  Future<String> connectMicrosoft({String? emailHint}) async {
    session = const DomainSession(
      microsoftEmail: 'work@example.org',
      microsoftAccessToken: 'test',
    );
    syncWarning = 'Chưa tải được danh bạ';
    notifyListeners();
    return 'ok';
  }
}

void main() {
  test('Windows login errors never expose the authentication response', () {
    final request = RequestOptions(path: 'https://example.org/token');
    final error = DioException(
      requestOptions: request,
      response: Response(
        requestOptions: request,
        statusCode: 400,
        data: {'error': 'invalid_client', 'error_description': 'sensitive'},
      ),
    );
    expect(desktopAuthMessage(error), contains('Client ID'));
    expect(desktopAuthMessage(error), isNot(contains('sensitive')));
  });
  for (final size in [
    const Size(1366, 768),
    const Size(1024, 600),
    const Size(800, 600),
  ]) {
    testWidgets('Windows settings fit $size and separate sync from login', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final ctrl = _Controller();
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAccountSignInSheet(context, ctrl),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      void fits() {
        for (final scroll in tester.stateList<ScrollableState>(
          find.byType(Scrollable),
        )) {
          if (scroll.position.axis == Axis.vertical)
            expect(scroll.position.maxScrollExtent, 0);
        }
      }

      await tap(find.text('Open'));
      expect(find.text('Đăng nhập'), findsNWidgets(2));
      fits();
      await tap(find.text('Đăng nhập').first);
      expect(find.textContaining('Chưa có Client ID'), findsOneWidget);
      await tap(find.text('Đăng nhập').last);
      expect(find.text('work@example.org'), findsOneWidget);
      expect(find.text('Thử đồng bộ lại'), findsOneWidget);
      for (final name in ['Danh bạ', 'Đồng bộ', 'Cập nhật', 'Nhà phát triển']) {
        await tap(find.byTooltip(name).first);
        fits();
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }
}
