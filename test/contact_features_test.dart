import 'dart:convert';

import 'package:app_contact/domain/models/contact_model.dart';
import 'package:app_contact/presentation/controllers/contact_controller.dart';
import 'package:app_contact/presentation/widgets/contact_entry.dart';
import 'package:app_contact/presentation/widgets/contact_sharing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final duc = AppContact(
  id: 'duc',
  displayName: 'Nguyễn Văn Đức',
  phones: ['0904191491', '0912345678'],
  email: 'duc@example.com',
  notes: 'private',
  department: 'Tư vấn; Kinh doanh, miền Bắc',
  sources: const [ContactSource.device],
  updatedAt: DateTime.utc(2026),
);
final quan = AppContact(
  id: 'quan',
  displayName: 'Nguyễn Minh Quân',
  phoneNumber: '0912351491',
  sources: const [ContactSource.device],
  updatedAt: DateTime.utc(2026),
);
void main() {
  test(
    'T9 honors accents, initials, VIP ties, international and extra numbers',
    () {
      List<Hit> hits(String q) =>
          dialMatches([duc, quan], q, (id) => id == 'quan');
      expect(hits('382').single.person, duc);
      expect(hits('667').single.person, quan);
      expect(hits('1491').first.person, quan);
      expect(hits('0904').single.person, duc);
      expect(hits('+84904191491').first.rank, 0);
      expect(hits('5678').single.phone, '0912345678');
      expect(hits('*123#'), isEmpty);
    },
  );
  test('vCard excludes private fields and folds UTF-8 safely', () {
    final fields = cardFields(duc);
    final card = vCard(fields.take(2).toList());
    expect(card, contains('FN:Nguyễn Văn Đức\r\n'));
    expect(card, isNot(contains('EMAIL')));
    expect(card, isNot(contains('ORG')));
    expect(card, isNot(contains('0912345678')));
    final all = vCard([
      ...fields,
      (key: 'TITLE', title: 'Title', value: 'Đức ' * 40 + '\r\nTEL:123'),
    ]);
    expect(all, isNot(contains('private')));
    expect(all, contains(r'Tư vấn\; Kinh doanh\, miền Bắc'));
    expect(all, isNot(contains('\r\nTEL:123')));
    expect(all.split('\r\n').every((s) => utf8.encode(s).length <= 75), isTrue);
  });
  testWidgets('Dial, find, prefill new contact and cancel', (t) async {
    t.view.physicalSize = const Size(360, 690);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final ctrl = ContactController()..setContactsForTest([duc, quan]);
    await t.pumpWidget(MaterialApp(home: DialPad(ctrl)));
    for (final ch in '382'.split('')) {
      await t.tap(find.text(ch));
      await t.pumpAndSettle();
    }
    expect(find.text(duc.displayName), findsOneWidget);
    await t.tap(find.text('＋ Thêm liên hệ'));
    await t.pumpAndSettle();
    expect(find.text('Liên hệ mới'), findsOneWidget);
    expect(find.text('382'), findsWidgets);
    await t.tap(find.text('Hủy'));
    await t.pumpAndSettle();
    expect(find.text('Liên hệ mới'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
    ctrl.dispose();
  });
  testWidgets('Share sheet defaults to name and one number only', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => shareContact(ctx, duc),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    final tiles = t
        .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
        .toList();
    expect(tiles.where((t) => t.value!).length, 2);
    await t.tap(find.text('Văn bản'));
    await t.pumpAndSettle();
    await t.tap(find.text('duc@example.com'));
    await t.pumpAndSettle();
    expect(find.textContaining('\nduc@example.com'), findsOneWidget);
  });
}
