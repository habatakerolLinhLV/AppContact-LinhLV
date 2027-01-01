import 'package:flutter_test/flutter_test.dart';
import 'package:app_contact/core/update/update_service.dart';
import 'package:app_contact/core/utils/ott_launcher.dart';
import 'package:app_contact/data/repositories/contact_repository.dart';
import 'package:app_contact/domain/models/contact_model.dart';

void main() {
  test('UpdateService compares semantic versions accurately', () {
    expect(UpdateService.isNewerVersion('4.2.0', 'v4.3.0'), isTrue);
    expect(UpdateService.isNewerVersion('4.2.0', 'v4.2.1'), isTrue);
    expect(UpdateService.isNewerVersion('4.2.0', 'v5.0.0'), isTrue);
    expect(UpdateService.isNewerVersion('4.2.0', 'v4.2.0'), isFalse);
    expect(UpdateService.isNewerVersion('4.2.0', 'v4.1.9'), isFalse);
  });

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

  test('OttLauncher normalizes Vietnamese numbers for Zalo and WhatsApp', () {
    expect(OttLauncher.toZaloPhone('+84 912 345 678'), '0912345678');
    expect(OttLauncher.toZaloPhone('0912 345 678'), '0912345678');
    expect(OttLauncher.toWhatsAppPhone('0912 345 678'), '84912345678');
    expect(OttLauncher.toWhatsAppPhone('+84 912 345 678'), '84912345678');
  });

  test('Isolate deduplication merges domain and device sources preferring domain info', () {
    final device = AppContact(
      id: 'd1',
      displayName: 'Nguyễn Minh Quân',
      phoneNumber: '0912345678',
      email: 'quan.nm@coquan.gov.vn',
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

    final mergedSame = ContactRepository.mergeAndSortContacts([device, domain]);
    expect(mergedSame.length, 1);
    expect(mergedSame.first.department, 'Ban Giám đốc');
    expect(
      mergedSame.first.sources,
      containsAll([ContactSource.googleWorkspace, ContactSource.device]),
    );
  });
}
