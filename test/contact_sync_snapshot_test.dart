import 'dart:io';

import 'package:app_contact/core/auth/oauth_service.dart';
import 'package:app_contact/core/cache/sync_cursor_store.dart';
import 'package:app_contact/presentation/controllers/contact_controller.dart';
import 'package:app_contact/data/datasources/device_contacts_ds.dart';
import 'package:app_contact/data/datasources/file_import_ds.dart';
import 'package:app_contact/data/datasources/google_contacts_ds.dart';
import 'package:app_contact/data/local/app_database.dart';
import 'package:app_contact/data/repositories/contact_repository.dart';
import 'package:app_contact/domain/models/contact_model.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart' show debugPrint;

AppContact person(String id, String source, {String? email, String? phone}) =>
    AppContact(
      id: id,
      displayName: id,
      email: email,
      phoneNumber: phone,
      sources: [source],
      updatedAt: DateTime.utc(2027),
    );

class FakeGoogle extends GoogleContactsDataSource {
  final cursors = SyncCursorStore.inMemory();
  String? nextToken;
  List<AppContact> rows = [];
  bool fails = false;

  @override
  Future<List<AppContact>> fetchAllGoogleContacts(
    String accessToken, {
    String? accountEmail,
    List<AppContact>? previousContacts,
  }) async {
    if (nextToken != null) {
      await cursors.write('google', 'connections', accountEmail, nextToken);
    }
    if (fails) throw StateError('Synthetic failed page');
    return rows;
  }
}

class FakeDevice extends DeviceContactsDataSource {
  List<AppContact> rows = [];

  @override
  Future<List<AppContact>> fetchDeviceContacts() async => rows;
}

class NoFiles extends FileImportDataSource {
  @override
  Future<List<AppContact>> loadImportedContacts() async => [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const signedIn = DomainSession(
    googleEmail: 'one@example.invalid',
    googleAccessToken: 'test-only',
  );
  late Directory temp;
  late AppDatabase db;
  late FakeGoogle google;
  late FakeDevice device;

  ContactRepository repo() => ContactRepository(
    db: db,
    googleDs: google,
    deviceDs: device,
    fileImportDs: NoFiles(),
  );

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('appcontact-test-');
    db = AppDatabase.forTesting('${temp.path}/snapshot.db');
    google = FakeGoogle();
    device = FakeDevice();
  });

  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });

  test(
    'Failed channel and aborted SQLite commit cannot advance a cursor',
    () async {
      google.rows = [person('g1', ContactSource.googlePersonal)];
      google.nextToken = 'first';
      Future<String?> token() =>
          google.cursors.read('google', 'connections', signedIn.googleEmail);
      await repo().syncAll(signedIn);
      expect(await token(), 'first');
      google.nextToken = 'second';
      google.fails = true;
      await repo().syncAll(signedIn);
      expect(await token(), 'first');
      google.fails = false;
      final sql = await db.database;
      await sql.execute(
        "CREATE TRIGGER abort_save BEFORE INSERT ON contacts BEGIN SELECT RAISE(ABORT,'test'); END",
      );
      await expectLater(repo().syncAll(signedIn), throwsA(anything));
      expect(await token(), 'first');
      await sql.execute('DROP TRIGGER abort_save');
      await repo().syncAll(signedIn);
      expect(await token(), 'second');
    },
  );

  test(
    'Startup filters a previous Google account before returning rows',
    () async {
      google.rows = [person('private', ContactSource.googlePersonal)];
      device.rows = [person('device', ContactSource.device)];
      await repo().syncAll(signedIn);
      expect(await repo().startupContacts(signedIn), hasLength(2));
      final changed = await repo().startupContacts(
        const DomainSession(googleEmail: 'two@example.invalid'),
      );
      expect(changed.single.id, 'device');
    },
  );

  test(
    'UI detects source, profile and department changes, ignores fetch time',
    () {
      final c = person('shared', ContactSource.device);
      for (final updated in [
        c.copyWith(sources: [ContactSource.microsoft365]),
        c.copyWith(profiles: ['https://m.me/test']),
        c.copyWith(department: 'HR'),
      ]) {
        expect(ContactController.sameContactList([c], [updated]), isFalse);
      }
      expect(
        ContactController.sameContactList(
          [c],
          [c.copyWith(updatedAt: DateTime.utc(2030))],
        ),
        isTrue,
      );
    },
  );

  test('Compare cached startup work with same 2000 SQLite rows', () async {
    device.rows = List.generate(
      2000,
      (i) => person('Nguyễn Văn Anh $i', ContactSource.device),
    );
    final r = repo();
    await r.syncAll(signedIn);
    Future<int> measure(bool old) async {
      final watch = Stopwatch()..start();
      final first = ContactRepository.sortContacts(
        old ? await r.getCachedContacts() : await r.startupContacts(signedIn),
      );
      if (old) {
        final after = ContactRepository.sortContacts(
          await r.pruneInactive(signedIn),
        );
        expect(ContactController.sameContactList(first, after), isTrue);
      }
      watch.stop();
      expect(first.length, 2000);
      return watch.elapsedMicroseconds;
    }

    await measure(true);
    await measure(false);
    final before = <int>[], after = <int>[];
    for (var i = 0; i < 5; i++) {
      if (i.isEven) before.add(await measure(true));
      after.add(await measure(false));
      if (i.isOdd) before.add(await measure(true));
    }
    before.sort();
    after.sort();
    debugPrint(
      'SQLite warm startup work, 2000 rows, median of 5 (us) old=${before[2]} new=${after[2]}',
    );
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('upgrade from v4 retains contacts and supports profile links', () async {
    final row = person('existing', ContactSource.device, phone: '0901111222');
    await db.replaceAllContacts([row]);
    final old = await db.database;
    await old.execute('ALTER TABLE contacts DROP COLUMN profiles_json');
    await old.execute('PRAGMA user_version = 4');
    await db.close();
    expect((await db.getAllContacts()).single.id, 'existing');
    final links = AppContact.knownProfiles([
      'https://m.me/demo',
      'https://line.me/ti/p/~abc',
      'https://m.me.evil.example/demo',
    ]);
    expect(links, hasLength(2));
    await db.replaceAllContacts([row.copyWith(profiles: links)]);
    expect((await db.getAllContacts()).single.profiles, links);
  });

  test('local creations survive cold start, full refresh and logout', () async {
    final local = person('local_1', ContactSource.device, phone: '0900000100');
    await repo().rememberCreated(signedIn, 'local', local);
    await repo().syncAll(signedIn);
    final second = person('local_2', ContactSource.device, phone: '0900000101');
    await repo().rememberCreated(signedIn, 'local', second);
    await db.close();
    db = AppDatabase.forTesting('${temp.path}/snapshot.db');
    await repo().pruneInactive(const DomainSession(), previous: signedIn);
    final rows = (await repo().syncAll(const DomainSession())).contacts;
    expect(rows.map((c) => c.id), unorderedEquals(['local_1', 'local_2']));
  });

  test('failed source keeps all old rows after reopening; logout purges only Google', () async {
    google.rows = List.generate(
      100,
      (i) => person('google-$i', ContactSource.googlePersonal),
    );
    device.rows = List.generate(
      20,
      (i) => person('device-$i', ContactSource.device),
    );
    expect((await repo().syncAll(signedIn)).contacts, hasLength(120));

    google.fails = true;
    device.rows.add(person('device-new', ContactSource.device));
    final result = await repo().syncAll(signedIn);
    expect(result.failedSources, ['Google']);

    await db.close();
    db = AppDatabase.forTesting('${temp.path}/snapshot.db');
    final afterReopen = await repo().pruneInactive(signedIn);
    expect(afterReopen, hasLength(121));
    expect(
      afterReopen.where((c) => c.id.startsWith('google-')),
      hasLength(100),
    );

    final afterLogout = await repo().pruneInactive(
      const DomainSession(),
      previous: signedIn,
    );
    expect(afterLogout, hasLength(21));
    expect(afterLogout.every((c) => c.id.startsWith('device-')), isTrue);
    expect(
      (await db.readSourceSnapshots())!.keys.any(
        (k) => k.startsWith('google:'),
      ),
      isFalse,
    );
  });

  test(
    'unlink removes old merged fields but keeps overlapping device contact',
    () async {
      const email = 'person@example.invalid';
      google.rows = [
        person(
          'cloud',
          ContactSource.googleWorkspace,
          email: email,
          phone: '0912345678',
        ),
      ];
      device.rows = [
        person(
          'local',
          ContactSource.device,
          email: email,
          phone: '0987654321',
        ),
      ];
      expect(
        (await repo().syncAll(signedIn)).contacts.single.phones,
        hasLength(2),
      );
      final kept = await repo().pruneInactive(
        const DomainSession(),
        previous: signedIn,
      );
      expect(kept.single.id, 'local');
      expect(kept.single.phones, ['0987654321']);
    },
  );

  test('first failure after upgrade preserves the legacy view', () async {
    await db.replaceAllContacts([
      person('legacy', ContactSource.googlePersonal),
    ]);
    google.fails = true;
    final failed = await repo().syncAll(signedIn);
    expect(failed.contacts.single.id, 'legacy');
    expect(await db.readSourceSnapshots(), isNull);
  });

  test('valid empty response replaces old cloud rows', () async {
    google.rows = [person('old', ContactSource.googlePersonal)];
    await repo().syncAll(signedIn);
    google.rows = [];
    final result = await repo().syncAll(signedIn);
    expect(result.failedSources, isEmpty);
    expect(result.contacts, isEmpty);
  });

  test(
    'switching account cannot reuse the previous account snapshot',
    () async {
      google.rows = [person('first-account', ContactSource.googlePersonal)];
      await repo().syncAll(signedIn);
      const nextAccount = DomainSession(
        googleEmail: 'two@example.invalid',
        googleAccessToken: 'test-only',
      );
      await repo().pruneInactive(nextAccount, previous: signedIn);
      google.fails = true;
      expect((await repo().syncAll(nextAccount)).contacts, isEmpty);
    },
  );

  test(
    'real Google pagination discards a partial response when page two fails',
    () async {
      final dio = Dio();
      addTearDown(() => dio.close(force: true));
      var failSecondPage = false;
      var sawSecondPage = false;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (!options.path.endsWith('/connections')) {
              handler.resolve(
                Response(requestOptions: options, data: <String, dynamic>{}),
              );
              return;
            }
            if (options.queryParameters['pageToken'] == 'next') {
              sawSecondPage = true;
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.badResponse,
                  response: Response(requestOptions: options, statusCode: 429),
                ),
              );
              return;
            }
            handler.resolve(
              Response(
                requestOptions: options,
                data: {
                  'connections': [
                    {
                      'resourceName': failSecondPage
                          ? 'people/partial'
                          : 'people/complete',
                      'names': [
                        {
                          'displayName': failSecondPage
                              ? 'Partial'
                              : 'Complete',
                        },
                      ],
                    },
                  ],
                  if (failSecondPage) 'nextPageToken': 'next',
                },
              ),
            );
          },
        ),
      );
      final repository = ContactRepository(
        db: db,
        googleDs: GoogleContactsDataSource(dio: dio),
        deviceDs: device,
        fileImportDs: NoFiles(),
      );
      expect(
        (await repository.syncAll(signedIn)).contacts.single.displayName,
        'Complete',
      );

      failSecondPage = true;
      final result = await repository.syncAll(signedIn);
      expect(sawSecondPage, isTrue);
      expect(result.failedSources, ['Google']);
      expect(result.contacts.single.displayName, 'Complete');
    },
  );
}
