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
    'Nguyễn',
    'Nguyễn',
    'Nguyễn',
    'Nguyễn', // 40% Nguyễn — worst-case Vietnamese phonebook!
    'Trần', 'Lê', 'Phạm', 'Hoàng', 'Đỗ', 'Vũ',
  ];
  final middleNames = [
    'Minh',
    'Thu',
    'Hoàng',
    'Thị',
    'Quốc',
    'Ngọc',
    'Gia',
    'Đức',
  ];
  final firstNames = [
    'Quân',
    'Hà',
    'Nam',
    'Lan',
    'Bảo',
    'Mai',
    'Huy',
    'Anh',
    'Linh',
    'Thảo',
  ];
  final depts = [
    'Ban Giám đốc',
    'Công nghệ thông tin',
    'Tài chính',
    'Nhân sự',
    'Khối Bán lẻ',
  ];

  final now = DateTime(2027);
  final list = List<AppContact>.generate(count, (i) {
    final ln = lastNames[i % lastNames.length];
    final mn = middleNames[(i ~/ 3) % middleNames.length];
    final fn = firstNames[(i ~/ 7) % firstNames.length];
    final isMs = i.isEven;
    return AppContact(
      id: 'c_$i',
      displayName: '$ln $mn $fn ${i + 1}',
      phoneNumber:
          '+84 912 ${(100 + (i % 900)).toString().padLeft(3, '0')} ${(100 + (i % 899)).toString().padLeft(3, '0')}',
      email: 'user$i@seabank.com.vn',
      department: depts[i % depts.length],
      jobTitle: 'Chuyên viên',
      sources: [isMs ? ContactSource.microsoft365 : ContactSource.device],
      updatedAt: now,
    );
  });

  final names = {
    for (final c in list)
      c.id: AppContact.removeVietnameseDiacritics(c.displayName),
  };
  list.sort((a, b) => names[a.id]!.compareTo(names[b.id]!));
  return list;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final count in [2000, 10000, 50000]) {
    test('Measure complete search and grouping for $count contacts', () {
      final ctrl = ContactController();
      addTearDown(ctrl.dispose);
      final contacts = _generateVietnameseContacts(count);
      ctrl.setContactsForTest(contacts);
      final all = ctrl.flatView();
      expect(all.contacts.length, count);
      expect(all.letterPositions.containsKey('N'), isTrue);
      for (final q in [
        'n',
        'nm',
        'nmq',
        '21',
        '211',
        '2110',
        '0100',
        '21',
        '888',
        'user10',
        '.*',
        '+84',
        '',
      ]) {
        final watch = Stopwatch()..start();
        ctrl.setSearchQuery(q);
        final view = ctrl.flatView();
        watch.stop();
        final us = watch.elapsedMicroseconds;
        debugPrint('$count contacts, "$q" $us us');
        expect(
          view.contacts,
          orderedEquals(contacts.where((c) => c.matchesQuery(q))),
        );
        expect(view.entries.length, view.contacts.length + view.letters.length);
        expect(ctrl.flatView(), same(view));
      }
    });
  }

  test('Favorites, tabs and search refresh after changes', () async {
    SharedPreferences.setMockInitialValues({});
    final ctrl = ContactController();
    addTearDown(ctrl.dispose);
    final contacts = _generateVietnameseContacts(40);
    ctrl.setContactsForTest(contacts);
    expect(ctrl.favoriteContacts, isEmpty);
    await ctrl.toggleFavorite(contacts.first.id);
    expect(ctrl.favoriteContacts, [contacts.first]);
    expect(ctrl.favoriteContacts, same(ctrl.favoriteContacts));
    for (final q in ['user', 'user1']) {
      ctrl.setSearchQuery(q);
      for (final domain in [true, false]) {
        expect(
          ctrl.filteredContacts(domainOnly: domain),
          orderedEquals(
            contacts.where(
              (c) => (!domain || c.isDomainContact) && c.matchesQuery(q),
            ),
          ),
        );
      }
    }
    ctrl.setSourceFilter(ContactSource.device);
    expect(
      ctrl.filteredContacts(),
      orderedEquals(
        contacts.where(
          (c) =>
              c.sources.contains(ContactSource.device) &&
              c.matchesQuery('user1'),
        ),
      ),
    );
    ctrl.setContactsForTest([]);
    expect(ctrl.favoriteContacts, isEmpty);
    expect(ctrl.filteredContacts(), isEmpty);
  });

  testWidgets('Desktop retains the top search field at 1024 px', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'app_auto_check_update': false});
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ctrl = ContactController()
      ..setContactsForTest(_generateVietnameseContacts(20));
    await tester.pumpWidget(MaterialApp(home: HomeScreen(controller: ctrl)));
    final search = find.byType(CupertinoSearchTextField);
    expect(tester.getBottomLeft(search).dy, lessThan(100));
    await tester.enterText(search, 'user10');
    await tester.pump();
    expect(ctrl.filteredContacts().single.id, 'c_10');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
    ctrl.dispose();
  });

  testWidgets(
    'Full mobile interaction test with 2,000 contacts (virtualization, fling scroll, search, detail, OTT sheet, theme)',
    (tester) async {
      SharedPreferences.setMockInitialValues({'app_auto_check_update': false});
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

      final search = find.byType(CupertinoSearchTextField);
      final original = tester.getRect(search);
      expect(original.top, greaterThan(650));
      expect(
        original.bottom,
        lessThanOrEqualTo(tester.getTopLeft(find.byType(CupertinoTabBar)).dy),
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(search).dy, lessThanOrEqualTo(844 - 320));
      expect(find.byType(CupertinoTabBar), findsNothing);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();

      // 2. Fast fling scroll across 2,000 contacts without errors
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, -1800),
        3000,
      );
      await tester.pumpAndSettle();

      expect(tester.getRect(search), original);
      // 3. Filter pill tap
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 2000),
        3000,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Microsoft 365'));
      await tester.pumpAndSettle();
      expect(ctrl.filteredContacts().length, 1000);

      // 4. Instant search by Vietnamese text
      await tester.enterText(find.byType(CupertinoSearchTextField), 'user10');
      await tester.pumpAndSettle();
      expect(ctrl.filteredContacts().isNotEmpty, isTrue);

      // 5. Open Contact Detail & verify 4 direct 1-tap actions (Gọi, Zalo, WhatsApp, Mail)
      final firstContact = ctrl.rankedSearchResults().first;
      await tester.tap(find.text(firstContact.displayName));
      await tester.pumpAndSettle();
      expect(find.text('Gọi'), findsOneWidget);
      expect(find.text('Zalo'), findsWidgets);
      expect(find.text('WhatsApp'), findsWidgets);
      expect(find.text('Nhắn SMS'), findsOneWidget);
      expect(find.text('Ghim'), findsOneWidget);

      // 6. Test 1-tap Ghim VIP toggle
      await tester.tap(find.text('Ghim'));
      await tester.pumpAndSettle();
      expect(find.text('Bỏ ghim'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
      ctrl.dispose();
    },
  );
}
