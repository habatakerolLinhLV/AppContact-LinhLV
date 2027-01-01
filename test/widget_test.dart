import 'package:flutter_test/flutter_test.dart';
import 'package:app_contact/data/repositories/contact_repository.dart';
import 'package:app_contact/domain/models/contact_model.dart';

void main() {
  test('Vietnamese diacritic removal, acronym, and 4-digit phone search', () {
    final c = AppContact(
      id: '1',
      displayName: 'Nguyễn Minh Quân',
      phoneNumber: '+84 912 345 678',
      email: 'quan.nm@coquan.gov.vn',
      department: 'Ban Giám đốc',
      sources: const [ContactSource.googleWorkspace],
      updatedAt: DateTime(2026),
    );

    expect(AppContact.removeVietnameseDiacritics(c.displayName), 'nguyen minh quan');
    expect(c.acronym, 'nmq');
    expect(c.matchesQuery('nmq'), isTrue);
    expect(c.matchesQuery('5678'), isTrue);
    expect(c.matchesQuery('minh quan'), isTrue);
    expect(c.matchesQuery('xyz999'), isFalse);
  });

  test('Isolate deduplication merges domain and device sources preferring domain info', () {
    final device = AppContact(
      id: 'd1',
      displayName: 'Nguyễn Minh Quân',
      phoneNumber: '0912345678',
      sources: const [ContactSource.device],
      updatedAt: DateTime(2026),
    );
    final domain = AppContact(
      id: 'g1',
      displayName: 'Nguyễn Minh Quân',
      phoneNumber: '+84 912 345 678',
      email: 'quan.nm@coquan.gov.vn',
      department: 'Ban Giám đốc',
      jobTitle: 'Phó Giám đốc',
      sources: const [ContactSource.googleWorkspace],
      updatedAt: DateTime(2026),
    );

    final merged = ContactRepository.mergeAndSortContacts([device, domain]);
    expect(merged.length, 2); // different dedupe key (email vs phone) unless same email/phone

    final deviceWithEmail = device.copyWith(email: 'quan.nm@coquan.gov.vn');
    final mergedSame = ContactRepository.mergeAndSortContacts([deviceWithEmail, domain]);
    expect(mergedSame.length, 1);
    expect(mergedSame.first.department, 'Ban Giám đốc');
    expect(mergedSame.first.sources, containsAll([ContactSource.googleWorkspace, ContactSource.device]));
  });
}
