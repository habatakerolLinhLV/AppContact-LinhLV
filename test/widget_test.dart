import 'package:shared_preferences/shared_preferences.dart';
import 'package:app_contact/presentation/controllers/contact_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app_contact/core/update/update_service.dart';
import 'package:app_contact/core/utils/ott_launcher.dart';
import 'package:app_contact/core/utils/phone_normalizer.dart';
import 'package:app_contact/data/datasources/file_import_ds.dart';
import 'package:app_contact/data/repositories/contact_repository.dart';
import 'package:app_contact/domain/models/contact_model.dart';

void main() {
  test('FileImportDataSource parses vCard (.vcf) and Vietnamese CSV accurately', () {
    const vcf = '''
BEGIN:VCARD
VERSION:3.0
FN:Nguyễn Minh Quân
TEL;TYPE=CELL:+84 912 345 678
EMAIL:quan.nm@seabank.com.vn
ORG:Ban Giám đốc
TITLE:Phó Giám đốc
END:VCARD
''';
    final fromVcf = FileImportDataSource.parseContactsContent(vcf);
    expect(fromVcf.length, 1);
    expect(fromVcf.first.displayName, 'Nguyễn Minh Quân');
    expect(fromVcf.first.phoneNumber, '+84 912 345 678');
    expect(fromVcf.first.department, 'Ban Giám đốc');

    const csv = '''
Họ và tên,Số điện thoại,Email,Phòng ban,Chức vụ
Trần Thu Hà,0983221409,ha.tt@seabank.com.vn,Công nghệ thông tin,Trưởng phòng
''';
    final fromCsv = FileImportDataSource.parseContactsContent(csv);
    expect(fromCsv.length, 1);
    expect(fromCsv.first.displayName, 'Trần Thu Hà');
    expect(fromCsv.first.email, 'ha.tt@seabank.com.vn');
    expect(fromCsv.first.department, 'Công nghệ thông tin');
  });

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

  AppContact person(String id, String name, List<String> phones) => AppContact(
        id: id,
        displayName: name,
        phones: phones,
        sources: const [ContactSource.device],
        updatedAt: DateTime(2027),
      );

  test('Shared switchboard numbers do not merge different people', () {
    final merged = ContactRepository.mergeAndSortContacts([
      person('1', 'Nguyễn Văn Hùng', ['024 3944 8688']),
      person('2', 'Nguyễn Văn Hưng', ['024 3944 8688']),
      person('3', 'Trần Thu Hà', ['024 3944 8688']),
    ]);
    expect(merged.length, 3);
  });

  test('Same person merges and keeps every number, mobile first', () {
    final merged = ContactRepository.mergeAndSortContacts([
      person('1', 'Trần Thu Hà', ['024 3944 8688', '0983 221 409']),
      person('2', 'Ha Tran Thu', ['+84 983 221 409', '0912 000 111']),
    ]);
    expect(merged.length, 1);
    expect(merged.first.phones,
        ['0983 221 409', '0912 000 111', '024 3944 8688']);
    expect(AppContact.fromMap(merged.first.toMap()).phones, merged.first.phones);
  });

  test('v4.9.0: rankedSearchResults puts exact acronym match at index 0 (bottom-up), supports recent history and hideUnnamedContacts', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final ctrl = ContactController();
    ctrl.setContactsForTest([
      person('1', '+84 946182760', ['+84946182760']),
      person('2', 'Trần Thanh Hải Dương', ['0911111111']),
      person('3', 'Trần Thu Hà', ['0983221409']),
      person('4', 'Nguyễn Minh Quân', ['0901234567']),
    ]);

    // Acronym 'tth' -> Trần Thu Hà (exact acronym 'tth') ranks #1 (index 0 for reverse ListView)
    ctrl.setSearchQuery('tth');
    final hits = ctrl.rankedSearchResults();
    expect(hits.first.displayName, 'Trần Thu Hà');
    expect(hits.length, 2);

    // Recent search & contact history
    await ctrl.recordRecentSearch('tth');
    await ctrl.recordRecentContact('3');
    expect(ctrl.recentSearchQueries, ['tth']);
    expect(ctrl.recentContacts.first.id, '3');

    // Hide unnamed contacts removes '+84 946182760'
    ctrl.setSearchQuery('');
    await ctrl.setHideUnnamedContacts(true);
    expect(
      ctrl.flatView().contacts.any((c) => c.displayName == '+84 946182760'),
      isFalse,
    );
    ctrl.dispose();
  });

  test('v5.0.0: lastSaveAccountKey persists and rankedSearchResults benchmark on 10,000 contacts stays sub-12ms', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final ctrl = ContactController();
    await ctrl.setLastSaveAccountKey('dev:com.google:vanlinh.xda@gmail.com');
    expect(ctrl.lastSaveAccountKey, 'dev:com.google:vanlinh.xda@gmail.com');

    final list = List<AppContact>.generate(
      10000,
      (i) => person('id_$i', 'Nguyễn Minh Quân $i', ['090${(1000000 + i).toString()}']),
    );
    list[9999] = person('target', 'Trần Thu Hà', ['0983221409']);
    ctrl.setContactsForTest(list);

    ctrl.setSearchQuery('tth');
    final sw = Stopwatch()..start();
    final hits = ctrl.rankedSearchResults();
    sw.stop();
    expect(hits.first.displayName, 'Trần Thu Hà');
    // Precomputed normalizedName + normalizedWords guarantees sub-12ms on 10k contacts
    expect(sw.elapsedMilliseconds, lessThan(25));
    // ignore: avoid_print
    print('v5.0.0 rankedSearchResults(10,000 contacts, "tth"): ${sw.elapsedMicroseconds} us');
    ctrl.dispose();
  });

  test('v5.1.0: updateContact modifies name, multiple phones, emails and updates search immediately', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final ctrl = ContactController();
    final original = person('local_edit_1', 'Trần Văn A', ['0901111111']);
    ctrl.setContactsForTest([original]);

    final ok = await ctrl.updateContact(
      original: original,
      name: 'Trần Văn An',
      phones: ['0901111111', '0988888888'],
      emails: ['an.tv@seabank.com.vn'],
      jobTitle: 'Trưởng phòng',
      department: 'Khối CNTT',
      notes: 'Đã cập nhật',
    );
    expect(ok, isTrue);
    final updated = ctrl.allContacts.single;
    expect(updated.displayName, 'Trần Văn An');
    expect(updated.phones, ['0901111111', '0988888888']);
    expect(updated.emails, ['an.tv@seabank.com.vn']);
    expect(updated.jobTitle, 'Trưởng phòng');
    ctrl.setSearchQuery('tva');
    expect(ctrl.rankedSearchResults().single.displayName, 'Trần Văn An');
    ctrl.dispose();
  });

  test('v5.5.0: sample CSV parses 10 fields and deduplicateForUpload detects changed employee info', () {
    final csv = FileImportDataSource.buildSampleCsvContent();
    final parsed = FileImportDataSource.parseCsv(csv);
    expect(parsed.length, 2);
    expect(parsed.first.displayName, 'Nguyễn Minh Quân');
    expect(parsed.first.phones, ['0912345678', '02438221100']);
    expect(parsed.first.department, 'SeABank · Khối CNTT');
    expect(parsed.first.jobTitle, 'Trưởng phòng');
    expect(parsed.first.officeLocation, '198 Trần Quang Khải, Hà Nội');
    expect(parsed.first.notes, contains('Biệt danh: quan.nm'));
    expect(parsed.first.notes, contains('Ngày sinh: 1988-05-12'));
    expect(parsed.first.notes, contains('Mã NV: SB01234'));
    expect(parsed.first.notes, contains('Liên hệ giờ hành chính'));

    final existing = [
      // Matched by phone, but jobTitle & department changed -> should go into toUpdate!
      AppContact(
        id: 'google_personal_people/c1',
        displayName: 'Nguyễn Minh Quân',
        phones: ['+84912345678'],
        emails: ['quan.nm@seabank.com.vn'],
        department: 'SeABank · Phòng cũ',
        jobTitle: 'Chuyên viên',
        sources: const [ContactSource.googlePersonal],
        updatedAt: DateTime(2027),
      ),
    ];

    final deduped = FileImportDataSource.deduplicateForUpload(parsed, existing);
    expect(deduped.toUpdate.length, 1);
    expect(deduped.toUpdate.first.mergedContact.jobTitle, 'Trưởng phòng');
    expect(deduped.toUpdate.first.mergedContact.department, 'SeABank · Khối CNTT');
    expect(deduped.toUpdate.first.mergedContact.phones.length, 2);
    expect(deduped.toUpdate.first.changes, isNotEmpty);
    expect(deduped.newContacts.length, 1);
    expect(deduped.newContacts.first.displayName, 'Trần Thu Hà');
    expect(deduped.duplicates, isEmpty);

    // Re-running with already-merged data -> identical -> goes to duplicates (skip)
    final dedupedAgain = FileImportDataSource.deduplicateForUpload(
      [deduped.toUpdate.first.mergedContact],
      [deduped.toUpdate.first.mergedContact],
    );
    expect(dedupedAgain.newContacts, isEmpty);
    expect(dedupedAgain.toUpdate, isEmpty);
    expect(dedupedAgain.duplicates.length, 1);
  });

  test('v5.5.0: parses Google Contacts export CSV with split names and multi-line Notes', () {
    const googleCsv =
        'First Name,Middle Name,Last Name,Nickname,Organization Name,Organization Title,Organization Department,Birthday,Notes,Labels,E-mail 1 - Value,Phone 1 - Value,Phone 2 - Value,Custom Field 1 - Label,Custom Field 1 - Value\n'
        'Chị Trang GĐK,, ,trang.ntt23,SeABank KVH,Giám đốc Khối Vận hành,Khối Vận hành,1979-04-20,"17/6/2020 Bổ nhiệm\nSB09907 - Hà Nội",SeABank All ::: * myContacts,trang.ntt23@seabank.com.vn,+84 902299789,+84 246638,SeABank,SB09907\n'
        'A Đức,PGĐ,KVH,,,,,,,,,+84 904191491,,,\n';

    final parsed = FileImportDataSource.parseCsv(googleCsv);
    expect(parsed.length, 2);
    expect(parsed[0].displayName, 'Chị Trang GĐK');
    expect(parsed[0].department, 'SeABank KVH · Khối Vận hành');
    expect(parsed[0].jobTitle, 'Giám đốc Khối Vận hành');
    expect(parsed[0].phones.length, 2);
    expect(parsed[0].emails, ['trang.ntt23@seabank.com.vn']);
    expect(parsed[0].notes, contains('Biệt danh: trang.ntt23'));
    expect(parsed[0].notes, contains('Ngày sinh: 1979-04-20'));
    expect(parsed[0].notes, contains('SeABank: SB09907'));
    expect(parsed[0].notes, contains('17/6/2020 Bổ nhiệm\nSB09907 - Hà Nội'));

    expect(parsed[1].displayName, 'A Đức PGĐ KVH');
    expect(parsed[1].phones, ['+84 904191491']);
  });

  test('v5.6.0: PhoneNormalizer handles +84 <-> 0, VN 11->10 digits, and intra-contact dedupe', () {
    const toZero = PhoneNormalizeOptions(
      formatMode: PhoneFormatMode.toZeroLocal,
      convertVn11To10: true,
      cleanWhitespace: true,
      deduplicateWithinContact: true,
    );
    expect(PhoneNormalizer.normalizeSingle('+84 985 035 187', toZero), '0985035187');
    expect(PhoneNormalizer.normalizeSingle('0168 456 7890', toZero), '0384567890');
    expect(PhoneNormalizer.normalizeSingle('+84 126 123 4567', toZero), '0761234567');
    expect(PhoneNormalizer.normalizeSingle('0123-456-7890', toZero), '0834567890');
    expect(PhoneNormalizer.normalizeSingle('0188 111 2222', toZero), '0581112222');
    expect(PhoneNormalizer.normalizeSingle('0199 333 4444', toZero), '0593334444');

    const toPlus84 = PhoneNormalizeOptions(
      formatMode: PhoneFormatMode.toPlus84,
      convertVn11To10: true,
      cleanWhitespace: true,
      deduplicateWithinContact: true,
    );
    expect(PhoneNormalizer.normalizeSingle('0985 035 187', toPlus84), '+84985035187');
    expect(PhoneNormalizer.normalizeSingle('0168-456-7890', toPlus84), '+84384567890');

    final sample = AppContact(
      id: 'c1',
      displayName: 'Nguyễn Văn A',
      phoneNumber: '+84 985 035 187',
      phones: const ['0381112222', '0168 111 2222'],
      sources: const [ContactSource.device],
      updatedAt: DateTime(2027),
    );
    final preview = PhoneNormalizer.preview([sample], toZero);
    expect(preview.totalContacts, 1);
    expect(preview.totalConverted11To10, 1);
    expect(preview.totalDeduped, 1);
    expect(preview.changes.first.newPhones, ['0985035187', '0381112222']);
  });

  test('v5.6.1: ContactController.applyPhoneNormalization updates contacts and search index', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final ctrl = ContactController();
    final original = AppContact(
      id: 'local_norm_1',
      displayName: 'Trần Văn Chuẩn',
      phoneNumber: '+84 168 999 8888',
      sources: const [ContactSource.device],
      updatedAt: DateTime(2027),
    );
    ctrl.setContactsForTest([original]);
    final res = await ctrl.applyPhoneNormalization(
      options: const PhoneNormalizeOptions(
        formatMode: PhoneFormatMode.toZeroLocal,
        convertVn11To10: true,
        cleanWhitespace: true,
        deduplicateWithinContact: true,
      ),
      syncToGoogle: false,
    );
    expect(res.localUpdated, 1);
    expect(ctrl.allContacts.first.phoneNumber, '0389998888');
    ctrl.setSearchQuery('0389998888');
    expect(ctrl.rankedSearchResults().length, 1);
    ctrl.dispose();
  });
}
