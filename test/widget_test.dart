import 'package:flutter_test/flutter_test.dart';
import 'package:app_contact/domain/models/contact_model.dart';

void main() {
  test('Vietnamese diacritic removal normalizes names for search', () {
    expect(
      AppContact.removeVietnameseDiacritics('Nguyễn Minh Quân'),
      'nguyen minh quan',
    );
    expect(
      AppContact.removeVietnameseDiacritics('Đỗ Quốc Bảo'),
      'do quoc bao',
    );
  });

  test('AppContact computes initials and domain flag accurately', () {
    final c = AppContact(
      id: '1',
      displayName: 'Trần Thu Hà',
      sources: const [ContactSource.microsoft365],
      updatedAt: DateTime(2026),
    );
    expect(c.initials, 'TH');
    expect(c.isDomainContact, isTrue);
  });
}
