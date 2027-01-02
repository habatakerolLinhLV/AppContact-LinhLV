import 'package:dio/dio.dart';

import '../../core/cache/sync_cursor_store.dart';
import '../../core/network/resilient_http.dart';
import '../../domain/models/contact_model.dart';

/// Fetches all 3 Google People API sources in parallel (matching Microsoft 365):
/// 1. `people:listDirectoryPeople` (Google Workspace Domain Directory)
/// 2. `people/me/connections` (Saved Google Contacts — incremental `syncToken`)
/// 3. `otherContacts` (People emailed in Gmail / Workspace — incremental `syncToken`)
///
/// Uses `syncToken` so subsequent syncs only download changed/deleted contacts,
/// with automatic fallback to full sync on HTTP 410 (expired token) and
/// automatic timeout + exponential backoff retry on weak networks.
class GoogleContactsDataSource {
  GoogleContactsDataSource({
    Dio? dio,
    SyncCursorStore? cursorStore,
    this.retryDelay = const Duration(milliseconds: 400),
  })  : _dio = dio ?? ResilientHttp.createDio(),
        _cursors = cursorStore ?? SyncCursorStore.instance;

  final Dio _dio;
  final SyncCursorStore _cursors;
  final Duration retryDelay;

  static bool isConsumerGmail(String? email) {
    if (email == null) return false;
    final lower = email.trim().toLowerCase();
    return lower.endsWith('@gmail.com') || lower.endsWith('@googlemail.com');
  }

  Future<List<AppContact>> fetchAllGoogleContacts(
    String accessToken, {
    String? accountEmail,
    List<AppContact>? previousContacts,
  }) async {
    List<AppContact>? prevDir;
    List<AppContact>? prevPersonal;
    List<AppContact>? prevOther;
    if (previousContacts != null) {
      prevDir = [];
      prevPersonal = [];
      prevOther = [];
      for (final c in previousContacts) {
        if (c.id.startsWith('${ContactSource.googleWorkspace}_')) {
          prevDir.add(c);
        } else if (c.id.startsWith('${ContactSource.googlePersonal}_otherContacts/')) {
          prevOther.add(c);
        } else if (c.id.startsWith('${ContactSource.googlePersonal}_')) {
          prevPersonal.add(c);
        }
      }
    }

    final batches = await Future.wait([
      fetchDomainDirectory(
        accessToken,
        accountEmail: accountEmail,
        previousContacts: prevDir,
      ),
      fetchPersonalContacts(
        accessToken,
        accountEmail: accountEmail,
        previousContacts: prevPersonal,
      ),
      fetchOtherContacts(
        accessToken,
        accountEmail: accountEmail,
        previousContacts: prevOther,
      ),
    ]);
    return batches.expand((e) => e).toList();
  }

  Future<Map<String, String>> _fetchGroupNames(String accessToken) async {
    final map = <String, String>{};
    try {
      final resp = await ResilientHttp.withRetry(
        () => _dio.get(
          'https://people.googleapis.com/v1/contactGroups',
          queryParameters: const {'pageSize': 200},
          options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
        ),
        initialDelay: retryDelay,
      );
      final groups = (resp.data['contactGroups'] as List?) ?? [];
      for (final raw in groups) {
        final g = raw as Map;
        final resName = g['resourceName'] as String?;
        final groupType = g['groupType'] as String?;
        final name =
            (g['formattedName'] as String? ?? g['name'] as String?)?.trim();
        if (resName != null &&
            name != null &&
            name.isNotEmpty &&
            groupType != 'SYSTEM_CONTACT_GROUP') {
          map[resName] = name;
        }
      }
    } catch (_) {}
    return map;
  }

  Future<List<AppContact>> fetchPersonalContacts(
    String accessToken, {
    String? accountEmail,
    List<AppContact>? previousContacts,
  }) async {
    final hasBaseline = previousContacts != null;
    final savedToken = hasBaseline
        ? await _cursors.read('google', 'connections', accountEmail)
        : null;

    if (savedToken != null) {
      try {
        return await _fetchPersonalWithCursor(
          accessToken: accessToken,
          accountEmail: accountEmail,
          syncToken: savedToken,
          baseline: previousContacts,
        );
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        if (code == 410 || code == 400) {
          await _cursors.write('google', 'connections', accountEmail, null);
        } else {
          rethrow;
        }
      }
    }

    return _fetchPersonalWithCursor(
      accessToken: accessToken,
      accountEmail: accountEmail,
      syncToken: null,
      baseline: null,
    );
  }

  Future<List<AppContact>> _fetchPersonalWithCursor({
    required String accessToken,
    required String? accountEmail,
    required String? syncToken,
    required List<AppContact>? baseline,
  }) async {
    final byId = <String, AppContact>{
      if (baseline != null)
        for (final c in baseline) c.id: c,
    };
    String? pageToken;
    String? nextSyncToken;
    Future<Map<String, String>>? groupNamesFuture;
    Map<String, String>? groupNames;
    if (syncToken == null) {
      // Full sync: start loading contactGroups concurrently right away.
      groupNamesFuture = _fetchGroupNames(accessToken);
    }

    do {
      final response = await ResilientHttp.withRetry(
        () => _dio.get(
          'https://people.googleapis.com/v1/people/me/connections',
          queryParameters: {
            'personFields':
                'names,emailAddresses,phoneNumbers,organizations,addresses,biographies,birthdays,nicknames,userDefined,memberships,photos',
            'pageSize': 1000,
            'requestSyncToken': true,
            if (syncToken != null) 'syncToken': syncToken,
            'pageToken': ?pageToken,
          },
          options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
        ),
        initialDelay: retryDelay,
      );

      final connections = (response.data['connections'] as List?) ?? [];
      for (final raw in connections) {
        final map = Map<String, dynamic>.from(raw as Map);
        final resName = map['resourceName'] as String?;
        final deleted = (map['metadata'] as Map?)?['deleted'] == true;
        if (deleted) {
          if (resName != null) {
            byId.remove('${ContactSource.googlePersonal}_$resName');
          }
          continue;
        }
        groupNamesFuture ??= _fetchGroupNames(accessToken);
        groupNames ??= await groupNamesFuture;
        final person = _mapPerson(
          map,
          source: ContactSource.googlePersonal,
          groupNames: groupNames,
        );
        byId[person.id] = person;
      }
      pageToken = response.data['nextPageToken'] as String?;
      final tokenCandidate = response.data['nextSyncToken'] as String?;
      if (tokenCandidate != null && tokenCandidate.isNotEmpty) {
        nextSyncToken = tokenCandidate;
      }
    } while (pageToken != null);

    await _cursors.write('google', 'connections', accountEmail, nextSyncToken);
    return byId.values.toList();
  }

  Future<List<AppContact>> fetchDomainDirectory(
    String accessToken, {
    String? accountEmail,
    List<AppContact>? previousContacts,
  }) async {
    // Consumer @gmail.com accounts never have a Workspace Domain Directory.
    if (isConsumerGmail(accountEmail)) return const [];

    final hasBaseline = previousContacts != null;
    final savedToken = hasBaseline
        ? await _cursors.read('google', 'directory', accountEmail)
        : null;

    if (savedToken != null) {
      try {
        return await _fetchDirectoryWithCursor(
          accessToken: accessToken,
          accountEmail: accountEmail,
          syncToken: savedToken,
          baseline: previousContacts,
        );
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        if (code == 410 || code == 400) {
          await _cursors.write('google', 'directory', accountEmail, null);
        } else {
          rethrow;
        }
      }
    }

    return _fetchDirectoryWithCursor(
      accessToken: accessToken,
      accountEmail: accountEmail,
      syncToken: null,
      baseline: null,
    );
  }

  Future<List<AppContact>> _fetchDirectoryWithCursor({
    required String accessToken,
    required String? accountEmail,
    required String? syncToken,
    required List<AppContact>? baseline,
  }) async {
    final byId = <String, AppContact>{
      if (baseline != null)
        for (final c in baseline) c.id: c,
    };
    String? pageToken;
    String? nextSyncToken;
    var pagesRead = 0;

    try {
      do {
        final response = await ResilientHttp.withRetry(
          () => _dio.get(
            'https://people.googleapis.com/v1/people:listDirectoryPeople',
            queryParameters: {
              'readMask':
                  'names,emailAddresses,phoneNumbers,organizations,addresses,biographies,photos',
              'sources': 'DIRECTORY_SOURCE_TYPE_DOMAIN_PROFILE',
              'pageSize': 500,
              'requestSyncToken': true,
              if (syncToken != null) 'syncToken': syncToken,
              'pageToken': ?pageToken,
            },
            options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
          ),
          initialDelay: retryDelay,
        );

        final people = (response.data['people'] as List?) ?? [];
        for (final raw in people) {
          final map = Map<String, dynamic>.from(raw as Map);
          final resName = map['resourceName'] as String?;
          final deleted = (map['metadata'] as Map?)?['deleted'] == true;
          if (deleted) {
            if (resName != null) {
              byId.remove('${ContactSource.googleWorkspace}_$resName');
            }
            continue;
          }
          final person = _mapPerson(map, source: ContactSource.googleWorkspace);
          byId[person.id] = person;
        }
        pagesRead++;
        pageToken = response.data['nextPageToken'] as String?;
        final tokenCandidate = response.data['nextSyncToken'] as String?;
        if (tokenCandidate != null && tokenCandidate.isNotEmpty) {
          nextSyncToken = tokenCandidate;
        }
      } while (pageToken != null);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (syncToken == null && pagesRead == 0 && (code == 400 || code == 403)) {
        await _cursors.write('google','directory',accountEmail,null);
        return [];
      }
      rethrow;
    }

    await _cursors.write('google', 'directory', accountEmail, nextSyncToken);
    return byId.values.toList();
  }

  Future<List<AppContact>> fetchOtherContacts(
    String accessToken, {
    String? accountEmail,
    List<AppContact>? previousContacts,
  }) async {
    final hasBaseline = previousContacts != null;
    final savedToken = hasBaseline
        ? await _cursors.read('google', 'other', accountEmail)
        : null;

    if (savedToken != null) {
      try {
        return await _fetchOtherWithCursor(
          accessToken: accessToken,
          accountEmail: accountEmail,
          syncToken: savedToken,
          baseline: previousContacts,
        );
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        if (code == 410 || code == 400) {
          await _cursors.write('google', 'other', accountEmail, null);
        } else {
          rethrow;
        }
      }
    }

    return _fetchOtherWithCursor(
      accessToken: accessToken,
      accountEmail: accountEmail,
      syncToken: null,
      baseline: null,
    );
  }

  Future<List<AppContact>> _fetchOtherWithCursor({
    required String accessToken,
    required String? accountEmail,
    required String? syncToken,
    required List<AppContact>? baseline,
  }) async {
    final byId = <String, AppContact>{
      if (baseline != null)
        for (final c in baseline) c.id: c,
    };
    String? pageToken;
    String? nextSyncToken;
    var pagesRead = 0;

    try {
      do {
        final response = await ResilientHttp.withRetry(
          () => _dio.get(
            'https://people.googleapis.com/v1/otherContacts',
            queryParameters: {
              'readMask': 'names,emailAddresses,phoneNumbers,photos',
              'pageSize': 1000,
              'requestSyncToken': true,
              if (syncToken != null) 'syncToken': syncToken,
              'pageToken': ?pageToken,
            },
            options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
          ),
          initialDelay: retryDelay,
        );

        final others = (response.data['otherContacts'] as List?) ?? [];
        for (final raw in others) {
          final map = Map<String, dynamic>.from(raw as Map);
          final resName = map['resourceName'] as String?;
          final deleted = (map['metadata'] as Map?)?['deleted'] == true;
          if (deleted) {
            if (resName != null) {
              byId.remove('${ContactSource.googlePersonal}_$resName');
            }
            continue;
          }
          final person = _mapPerson(map, source: ContactSource.googlePersonal);
          byId[person.id] = person;
        }
        pagesRead++;
        pageToken = response.data['nextPageToken'] as String?;
        final tokenCandidate = response.data['nextSyncToken'] as String?;
        if (tokenCandidate != null && tokenCandidate.isNotEmpty) {
          nextSyncToken = tokenCandidate;
        }
      } while (pageToken != null);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (syncToken == null && pagesRead == 0 && (code == 400 || code == 403)) {
        await _cursors.write('google','other',accountEmail,null);
        return [];
      }
      rethrow;
    }

    await _cursors.write('google', 'other', accountEmail, nextSyncToken);
    return byId.values.toList();
  }

  AppContact _mapPerson(
    Map<String, dynamic> p, {
    required String source,
    Map<String, String> groupNames = const {},
  }) {
    final resourceName = (p['resourceName'] as String?) ?? '${p.hashCode}';
    final names = (p['names'] as List?) ?? [];
    final emails = (p['emailAddresses'] as List?) ?? [];
    final phones = (p['phoneNumbers'] as List?) ?? [];
    final orgs = (p['organizations'] as List?) ?? [];
    final addresses = (p['addresses'] as List?) ?? [];
    final bios = (p['biographies'] as List?) ?? [];
    final birthdays = (p['birthdays'] as List?) ?? [];
    final nicknames = (p['nicknames'] as List?) ?? [];
    final userDefined = (p['userDefined'] as List?) ?? [];
    final memberships = (p['memberships'] as List?) ?? [];
    final photos = (p['photos'] as List?) ?? [];

    List<String> values(List list) =>
        list.map((e) => e['value']).whereType<String>().toList();
    final emailList = AppContact.uniqueEmails(values(emails));
    final phoneList = AppContact.sortPhones(values(phones));
    final photoUrl = photos.isNotEmpty ? photos.first['url'] as String? : null;
    final displayName = names.isNotEmpty
        ? (names.first['displayName'] as String? ?? 'Không tên')
        : (emailList.firstOrNull ?? phoneList.firstOrNull ?? 'Không tên');

    final orgCompany =
        orgs.isNotEmpty ? (orgs.first['name'] as String?)?.trim() : null;
    final orgDept =
        orgs.isNotEmpty ? (orgs.first['department'] as String?)?.trim() : null;
    final combinedDept = [
      if (orgCompany != null && orgCompany.isNotEmpty) orgCompany,
      if (orgDept != null && orgDept.isNotEmpty && orgDept != orgCompany)
        orgDept,
    ].join(' · ');

    final addressVal = addresses.isNotEmpty
        ? (addresses.first['formattedValue'] as String?)?.trim()
        : (orgs.isNotEmpty
            ? (orgs.first['location'] as String?)?.trim()
            : null);
    final bioVal =
        bios.isNotEmpty ? (bios.first['value'] as String?)?.trim() : null;

    final noteLines = <String>[];
    if (nicknames.isNotEmpty) {
      final nick = (nicknames.first['value'] as String?)?.trim();
      if (nick != null && nick.isNotEmpty) noteLines.add('Biệt danh: $nick');
    }
    if (birthdays.isNotEmpty) {
      final d = birthdays.first['date'];
      if (d is Map) {
        final y = d['year'];
        final m = d['month'];
        final day = d['day'];
        if (m != null && day != null) {
          final mm = m.toString().padLeft(2, '0');
          final dd = day.toString().padLeft(2, '0');
          noteLines.add('Ngày sinh: ${y != null ? '$y-$mm-$dd' : '$dd/$mm'}');
        }
      }
    }
    for (final rawCustom in userDefined) {
      if (rawCustom is Map) {
        final k = (rawCustom['key'] as String?)?.trim();
        final v = (rawCustom['value'] as String?)?.trim();
        if (v != null && v.isNotEmpty) {
          noteLines.add('${(k != null && k.isNotEmpty) ? k : 'Mã NV'}: $v');
        }
      }
    }
    if (memberships.isNotEmpty && groupNames.isNotEmpty) {
      final labels = <String>[];
      for (final rawMem in memberships) {
        if (rawMem is Map) {
          final cg = rawMem['contactGroupMembership'];
          if (cg is Map) {
            final res = cg['contactGroupResourceName'] as String?;
            final label = res != null ? groupNames[res] : null;
            if (label != null && !labels.contains(label)) labels.add(label);
          }
        }
      }
      if (labels.isNotEmpty) {
        noteLines.add('Nhóm: ${labels.join(', ')}');
      }
    }
    if (bioVal != null && bioVal.isNotEmpty) {
      noteLines.add(bioVal);
    }

    return AppContact(
      id: '${source}_$resourceName',
      displayName: displayName,
      emails: emailList,
      phones: phoneList,
      department: combinedDept.isNotEmpty ? combinedDept : null,
      jobTitle: orgs.isNotEmpty ? orgs.first['title'] as String? : null,
      officeLocation:
          (addressVal != null && addressVal.isNotEmpty) ? addressVal : null,
      photoUrl: photoUrl,
      sources: [source],
      notes: noteLines.isNotEmpty
          ? noteLines.join('\n')
          : (source == ContactSource.googleWorkspace
                ? 'Tự động đồng bộ từ Google Workspace Directory.'
                : 'Đồng bộ từ danh bạ Google / Gmail.'),
      updatedAt: DateTime.now(),
    );
  }
}
