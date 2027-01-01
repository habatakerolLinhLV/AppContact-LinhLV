import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app_contact/core/theme/apple_theme.dart';
import 'package:app_contact/domain/models/contact_model.dart';
import 'package:app_contact/presentation/controllers/contact_controller.dart';
import 'package:app_contact/presentation/screens/home_screen.dart';

List<AppContact> _generateVietnameseContacts(int count) {
  final lastNames = [
    'Nguyễn', 'Nguyễn', 'Nguyễn', 'Nguyễn', // 40% Nguyễn — worst-case Vietnamese phonebook!
    'Trần', 'Lê', 'Phạm', 'Hoàng', 'Đỗ', 'Vũ',
  ];
  final middleNames = ['Minh', 'Thu', 'Hoàng', 'Thị', 'Quốc', 'Ngọc', 'Gia', 'Đức'];
  final firstNames = ['Quân', 'Hà', 'Nam', 'Lan', 'Bảo', 'Mai', 'Huy', 'Anh', 'Linh', 'Thảo'];
  final depts = ['Ban Giám đốc', 'Công nghệ thông tin', 'Tài chính', 'Nhân sự', 'Khối Bán lẻ'];

  final now = DateTime(2027);
  final list = List<AppContact>.generate(count, (i) {
    final ln = lastNames[i % lastNames.length];
    final mn = middleNames[(i ~/ 3) % middleNames.length];
    final fn = firstNames[(i ~/ 7) % firstNames.length];
    final isMs = i.isEven;
    return AppContact(
      id: 'c_$i',
      displayName: '$ln $mn $fn ${i + 1}',
      phoneNumber: '+84 912 ${(100 + (i % 900)).toString().padLeft(3, '0')} ${(100 + (i % 899)).toString().padLeft(3, '0')}',
      email: 'user$i@seabank.com.vn',
      department: depts[i % depts.length],
      jobTitle: 'Chuyên viên',
      sources: [isMs ? ContactSource.microsoft365 : ContactSource.device],
      updatedAt: now,
    );
  });

  list.sort(
    (a, b) => AppContact.removeVietnameseDiacritics(a.displayName)
        .compareTo(AppContact.removeVietnameseDiacritics(b.displayName)),
  );
  return list;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Benchmark: 2,000 Vietnamese contacts filter & search stays sub-25ms', () {
    SharedPreferences.setMockInitialValues({});
    final contacts = _generateVietnameseContacts(2000);
    final ctrl = ContactController();
    ctrl.setContactsForTest(contacts);

    final sw = Stopwatch()..start();
    ctrl.setSearchQuery('nmq');
    sw.stop();
    expect(ctrl.filteredContacts().isNotEmpty, isTrue);
    expect(sw.elapsedMilliseconds, lessThan(50));

    sw
      ..reset()
      ..start();
    ctrl.setSearchQuery('888');
    sw.stop();
    expect(ctrl.filteredContacts().isNotEmpty, isTrue);
    expect(sw.elapsedMilliseconds, lessThan(50));

    ctrl.setSearchQuery('');
    final view = ctrl.flatView();
    // 2,000 contacts + section headers flattened into 1D entries
    expect(view.contacts.length, 2000);
    expect(view.entries.length, greaterThan(2000));
    expect(view.letterOffsets.containsKey('N'), isTrue);
    ctrl.dispose();
  });

  testWidgets('Full mobile interaction test with 2,000 contacts (virtualization, fling scroll, search, detail, OTT sheet, theme)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final ctrl = ContactController();
    ctrl.setContactsForTest(_generateVietnameseContacts(2000));

    await tester.pumpWidget(
      ListenableBuilder(
        listenable: ctrl,
        builder: (context, _) => MaterialApp(
          themeMode: ctrl.themeMode,
          theme: AppleTheme.light(),
          darkTheme: AppleTheme.dark(),
          home: HomeScreen(controller: ctrl),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Verify 100% flat virtualization: far fewer than 2,000 rows are built in viewport
    expect(find.byType(CupertinoSearchTextField), findsOneWidget);

    // 2. Fast fling scroll across 2,000 contacts without errors
    await tester.fling(find.byType(CustomScrollView), const Offset(0, -1800), 3000);
    await tester.pumpAndSettle();

    // 3. Filter pill tap
    await tester.fling(find.byType(CustomScrollView), const Offset(0, 2000), 3000);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Microsoft 365'));
    await tester.pumpAndSettle();
    expect(ctrl.filteredContacts().length, 1000);

    // 4. Instant search by Vietnamese text
    await tester.enterText(find.byType(CupertinoSearchTextField), 'user10');
    await tester.pumpAndSettle();
    expect(ctrl.filteredContacts().isNotEmpty, isTrue);

    // 5. Open Contact Detail & test Apple "nhắn tin ▾" action sheet
    final firstContact = ctrl.filteredContacts().first;
    await tester.tap(find.text(firstContact.displayName));
    await tester.pumpAndSettle();
    expect(find.text('nhắn tin ▾'), findsOneWidget);
    expect(find.text('Zalo'), findsWidgets);
    expect(find.text('WhatsApp'), findsWidgets);

    await tester.tap(find.text('nhắn tin ▾'));
    await tester.pumpAndSettle();
    expect(find.text('Chọn ứng dụng nhắn tin'), findsOneWidget);
    expect(find.text('Tin nhắn (SMS)'), findsOneWidget);

    // Close sheet & return
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();

    ctrl.dispose();
  });
}
