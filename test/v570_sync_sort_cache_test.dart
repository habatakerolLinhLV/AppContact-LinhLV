import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app_contact/core/auth/oauth_service.dart';
import 'package:app_contact/core/cache/avatar_cache_service.dart';
import 'package:app_contact/core/cache/sync_cursor_store.dart';
import 'package:app_contact/data/datasources/google_contacts_ds.dart';
import 'package:app_contact/data/datasources/microsoft_contacts_ds.dart';
import 'package:app_contact/domain/models/contact_model.dart';
import 'package:app_contact/presentation/controllers/contact_controller.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Object body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Editing a phone never submits untouched fields to Google', () async {
    final dio = Dio();
    var writes = 0;
    dio.httpClientAdapter = _MockAdapter((options) async {
      if (options.method == 'GET') {
        return _jsonResponse({
          'etag': 'v1',
          'organizations': [
            {'name': 'keep'},
          ],
          'biographies': [
            {'value': 'keep'},
          ],
        });
      }
      writes++;
      expect(options.queryParameters['updatePersonFields'], 'phoneNumbers');
      expect(
        (options.data as Map).keys,
        unorderedEquals(['etag', 'phoneNumbers']),
      );
      return _jsonResponse({});
    });
    await OAuthService.forTesting(dio).updateGoogleContactFull(
      accessToken: 'demo',
      resourceName: 'people/demo',
      displayName: 'Anh',
      phones: ['0900000000'],
      emails: [],
      clearEmptyFields: true,
      notes: '',
      changedFields: {'phoneNumbers'},
    );
    expect(writes, 1);
  });

  test('Valid empty Google baseline uses sync token, never reuses it for another account', () async {
    final cursors = SyncCursorStore.inMemory();
    await cursors.write(
      'google',
      'connections',
      'one@example.invalid',
      'saved',
    );
    final seen = <String?>[];
    final dio = Dio();
    dio.httpClientAdapter = _MockAdapter((o) async {
      if (o.path.contains('connections')) {
        seen.add(o.queryParameters['syncToken'] as String?);
      }
      return _jsonResponse({'connections': [], 'nextSyncToken': 'next'});
    });
    final ds = GoogleContactsDataSource(dio: dio, cursorStore: cursors);
    for (final email in ['one@example.invalid', 'two@example.invalid']) {
      await ds.fetchPersonalContacts(
        'token',
        accountEmail: email,
        previousContacts: [],
      );
    }
    expect(seen, ['saved', null]);
  });

  test('Step 1: OAuthService.updateGoogleContactFull strips synthesized metadata and never wipes omitted addresses', () async {
    String? capturedMask;
    Map<String, dynamic>? capturedPayload;

    final dio = Dio();
    dio.httpClientAdapter = _MockAdapter((options) async {
      if (options.method == 'GET') {
        return _jsonResponse({
          'etag': 'etag-123',
          'organizations': [
            {
              'name': 'SeABank',
              'department': 'KVH',
              'title': 'PGĐ',
              'location': '25 Trần Hưng Đạo',
            },
          ],
          'addresses': [
            {'formattedValue': 'Số 2 Nguyễn Khánh Toàn, Hà Nội'},
          ],
          'biographies': [
            {'value': 'Ghi chú cũ'},
          ],
          'userDefined': [
            {'key': 'SeABank', 'value': 'SB09907'},
          ],
        });
      }
      capturedMask = options.queryParameters['updatePersonFields'] as String?;
      capturedPayload = Map<String, dynamic>.from(options.data as Map);
      return _jsonResponse({'resourceName': 'people/c99'});
    });

    final auth = OAuthService.forTesting(dio);
    await auth.updateGoogleContactFull(
      accessToken: 'tok',
      resourceName: 'people/c99',
      displayName: 'Nguyễn Thị Trang',
      phones: const ['0902299789'],
      emails: const ['trang@seabank.com.vn'],
      company: 'SeABank',
      department: 'Khối Vận hành',
      jobTitle: 'Giám đốc Khối',
      address: null, // Edit form does not edit address -> must NOT wipe!
      notes: 'Biệt danh: trang.ntt23\nNgày sinh: 1979-04-20\nSeABank: SB09907\nNhóm: SeABank All\n17/6/2020 Bổ nhiệm GĐK',
      clearEmptyFields: true,
    );

    expect(capturedMask, isNotNull);
    expect(capturedMask!.split(','), isNot(contains('addresses')));
    expect(capturedMask!.split(','), contains('organizations'));
    expect(capturedMask!.split(','), contains('biographies'));

    final bios = capturedPayload!['biographies'] as List;
    expect(bios.single['value'], '17/6/2020 Bổ nhiệm GĐK');

    final orgs = capturedPayload!['organizations'] as List;
    expect(orgs.single['location'], '25 Trần Hưng Đạo');
  });

  test('Step 2: Vietnamese given-name sort groups Anh -> A, Bình -> B, # last, and toggles cleanly to Family Name', () async {
    SharedPreferences.setMockInitialValues({});
    final ctrl = ContactController();
    addTearDown(ctrl.dispose);

    final c1 = AppContact(
      id: '1',
      displayName: 'Nguyễn Văn Bình',
      phoneNumber: '0901111111',
      sources: const [ContactSource.device],
      updatedAt: DateTime(2027),
    );
    final c2 = AppContact(
      id: '2',
      displayName: 'Nguyễn Minh Anh',
      phoneNumber: '0902222222',
      sources: const [ContactSource.device],
      updatedAt: DateTime(2027),
    );
    final c3 = AppContact(
      id: '3',
      displayName: 'Trần Quốc Quân (CNTT)',
      phoneNumber: '0903333333',
      sources: const [ContactSource.device],
      updatedAt: DateTime(2027),
    );
    final c4 = AppContact(
      id: '4',
      displayName: '+84 946182760',
      phoneNumber: '+84 946182760',
      sources: const [ContactSource.device],
      updatedAt: DateTime(2027),
    );

    ctrl.setContactsForTest([c1, c2, c3, c4]);

    // Default: sortByFirstName == true
    expect(ctrl.sortByFirstName, isTrue);
    final byGiven = ctrl.flatView();
    expect(byGiven.letters, ['A', 'B', 'Q', '#']);
    expect(byGiven.contacts.map((c) => c.displayName).toList(), [
      'Nguyễn Minh Anh',
      'Nguyễn Văn Bình',
      'Trần Quốc Quân (CNTT)',
      '+84 946182760',
    ]);

    // Toggle to Family Name (Theo Họ)
    await ctrl.setSortByFirstName(false);
    expect(ctrl.sortByFirstName, isFalse);
    final byFamily = ctrl.flatView();
    expect(byFamily.letters, ['N', 'T', '#']);
    expect(byFamily.contacts.first.displayName, 'Nguyễn Minh Anh');
  });

  test('Step 3A: GoogleContactsDataSource uses incremental syncToken, handles deletions, retries 503, and recovers from 410', () async {
    final cursors = SyncCursorStore.inMemory();
    var phase = 1;
    var transientAttempts = 0;
    String? seenSyncToken;

    final dio = Dio();
    dio.httpClientAdapter = _MockAdapter((options) async {
      final path = options.uri.path;
      if (path.endsWith('/contactGroups')) {
        return _jsonResponse({'contactGroups': []});
      }
      if (path.endsWith('/otherContacts')) {
        return _jsonResponse({
          'otherContacts': [],
          'nextSyncToken': 'other-tok-1',
        });
      }
      if (path.endsWith('/people/me/connections')) {
        seenSyncToken = options.queryParameters['syncToken'] as String?;
        if (phase == 1) {
          transientAttempts++;
          if (transientAttempts == 1) {
            return _jsonResponse({'error': 'temporary'}, statusCode: 503);
          }
          return _jsonResponse({
            'connections': [
              {
                'resourceName': 'people/c1',
                'names': [
                  {'displayName': 'Nguyễn Minh Anh'},
                ],
                'phoneNumbers': [
                  {'value': '0901111111'},
                ],
              },
              {
                'resourceName': 'people/c2',
                'names': [
                  {'displayName': 'Lê Hoàng Bình'},
                ],
                'phoneNumbers': [
                  {'value': '0902222222'},
                ],
              },
            ],
            'nextSyncToken': 'sync-tok-v1',
          });
        }
        if (phase == 2) {
          // Incremental sync: c1 phone updated, c2 deleted
          expect(seenSyncToken, 'sync-tok-v1');
          return _jsonResponse({
            'connections': [
              {
                'resourceName': 'people/c1',
                'names': [
                  {'displayName': 'Nguyễn Minh Anh'},
                ],
                'phoneNumbers': [
                  {'value': '0988888888'},
                ],
              },
              {
                'resourceName': 'people/c2',
                'metadata': {'deleted': true},
              },
            ],
            'nextSyncToken': 'sync-tok-v2',
          });
        }
        if (phase == 3) {
          // Simulate 410 Gone when syncToken is expired, then succeed on full resync
          if (seenSyncToken != null) {
            return _jsonResponse({
              'error': 'EXPIRED_SYNC_TOKEN',
            }, statusCode: 410);
          }
          return _jsonResponse({
            'connections': [
              {
                'resourceName': 'people/c3',
                'names': [
                  {'displayName': 'Phạm Quốc Cường'},
                ],
              },
            ],
            'nextSyncToken': 'sync-tok-v3',
          });
        }
      }
      return _jsonResponse({});
    });

    final ds = GoogleContactsDataSource(
      dio: dio,
      cursorStore: cursors,
      retryDelay: Duration.zero,
    );

    // Phase 1: Full sync (with automatic retry after 503) + skips directory for @gmail.com
    final initial = await ds.fetchAllGoogleContacts(
      'tok',
      accountEmail: 'user@gmail.com',
    );
    expect(transientAttempts, 2);
    expect(initial.length, 2);
    expect(
      await cursors.read('google', 'connections', 'user@gmail.com'),
      'sync-tok-v1',
    );

    // Phase 2: Incremental delta sync
    phase = 2;
    final afterDelta = await ds.fetchAllGoogleContacts(
      'tok',
      accountEmail: 'user@gmail.com',
      previousContacts: initial,
    );
    expect(afterDelta.length, 1);
    expect(afterDelta.single.displayName, 'Nguyễn Minh Anh');
    expect(afterDelta.single.phoneNumber, '0988888888');

    // Phase 3: 410 expired syncToken recovery
    phase = 3;
    final after410 = await ds.fetchAllGoogleContacts(
      'tok',
      accountEmail: 'user@gmail.com',
      previousContacts: afterDelta,
    );
    expect(after410.length, 1);
    expect(after410.single.displayName, 'Phạm Quốc Cường');
    expect(
      await cursors.read('google', 'connections', 'user@gmail.com'),
      'sync-tok-v3',
    );
  });

  test('Step 3B: MicrosoftContactsDataSource uses incremental @odata.deltaLink and applies @removed tombstones', () async {
    final cursors = SyncCursorStore.inMemory();
    var phase = 1;

    final dio = Dio();
    dio.httpClientAdapter = _MockAdapter((options) async {
      final url = options.uri.toString();
      if (url.contains('/me/people')) {
        return _jsonResponse({'value': []});
      }
      if (url.contains('/users/delta')) {
        return _jsonResponse({
          'value': [],
          '@odata.deltaLink':
              'https://graph.microsoft.com/v1.0/users/delta?deltatoken=u1',
        });
      }
      if (phase == 1 && url.contains('/me/contacts/delta')) {
        return _jsonResponse({
          'value': [
            {
              'id': 'm1',
              'displayName': 'Trần Thu Hà',
              'mobilePhone': '0911111111',
              'emailAddresses': [
                {'address': 'ha.tt@seabank.com.vn'},
              ],
            },
            {
              'id': 'm2',
              'displayName': 'Đỗ Văn Nam',
              'mobilePhone': '0922222222',
            },
          ],
          '@odata.deltaLink': 'https://graph.microsoft.com/v1.0/me/contacts/delta?deltatoken=c1',
        });
      }
      if (phase == 2 && url.contains('deltatoken=c1')) {
        return _jsonResponse({
          'value': [
            {
              'id': 'm1',
              'displayName': 'Trần Thu Hà (GĐ)',
              'mobilePhone': '0911111111',
              'emailAddresses': [
                {'address': 'ha.tt@seabank.com.vn'},
              ],
            },
            {
              'id': 'm2',
              '@removed': {'reason': 'deleted'},
            },
          ],
          '@odata.deltaLink': 'https://graph.microsoft.com/v1.0/me/contacts/delta?deltatoken=c2',
        });
      }
      return _jsonResponse({'value': []});
    });

    final ds = MicrosoftContactsDataSource(
      dio: dio,
      cursorStore: cursors,
      retryDelay: Duration.zero,
    );

    final initial = await ds.fetchAllMicrosoftContacts(
      'ms-tok',
      accountEmail: 'linh.lv4@seabank.com.vn',
    );
    expect(initial.length, 2);

    phase = 2;
    final updated = await ds.fetchAllMicrosoftContacts(
      'ms-tok',
      accountEmail: 'linh.lv4@seabank.com.vn',
      previousContacts: initial,
    );
    expect(updated.length, 1);
    expect(updated.single.displayName, 'Trần Thu Hà (GĐ)');
  });

  test('Step 3C: AvatarCacheService caches avatar bytes to disk once and serves offline synchronously', () async {
    final tmpDir = await Directory.systemTemp.createTemp('avatar_cache_test_');
    addTearDown(() => tmpDir.delete(recursive: true));

    var downloads = 0;
    final fakePng = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);
    final dio = Dio();
    dio.httpClientAdapter = _MockAdapter((options) async {
      downloads++;
      return ResponseBody.fromBytes(fakePng, 200);
    });

    final cache = AvatarCacheService.forTesting(
      dio: dio,
      cacheDir: tmpDir.path,
    );
    const url = 'https://lh3.googleusercontent.com/a/avatar-123';
    expect(cache.getCachedFileSync(url), isNull);

    final file = await cache.fetchAndCache(url, retryDelay: Duration.zero);
    expect(file, isNotNull);
    expect(await file!.exists(), isTrue);
    expect(downloads, 1);

    // Subsequent lookup is O(1) synchronous & zero network calls
    final syncHit = cache.getCachedFileSync(url);
    expect(syncHit?.path, file.path);
    final secondFetch = await cache.fetchAndCache(
      url,
      retryDelay: Duration.zero,
    );
    expect(secondFetch?.path, file.path);
    expect(downloads, 1);
  });
}
