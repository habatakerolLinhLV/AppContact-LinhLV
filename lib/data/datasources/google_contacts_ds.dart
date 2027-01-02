import 'package:dio/dio.dart';

import '../../domain/models/contact_model.dart';

/// Fetches all 3 Google People API sources in parallel (matching Microsoft 365):
/// 1. `people:listDirectoryPeople` (Google Workspace Domain Directory)
/// 2. `people/me/connections` (Saved Google Contacts)
/// 3. `otherContacts` (People you've emailed in Gmail / Workspace)
///
/// Each endpoint degrades gracefully on 400/403 (e.g. personal @gmail.com has no domain directory)
/// while rethrowing 401 so OAuthService can auto-refresh the access token.
class GoogleContactsDataSource {
  GoogleContactsDataSource({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;

  Future<List<AppContact>> fetchAllGoogleContacts(String accessToken) async {
    final batches = await Future.wait([
      fetchDomainDirectory(accessToken),
      fetchPersonalContacts(accessToken),
      fetchOtherContacts(accessToken),
    ]);
    return batches.expand((e) => e).toList();
  }

  Future<Map<String, String>> _fetchGroupNames(String accessToken) async {
    final map = <String, String>{};
    try {
      final resp = await _dio.get(
        'https://people.googleapis.com/v1/contactGroups',
        queryParameters: const {'pageSize': 200},
        options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
      );
      final groups = (resp.data['contactGroups'] as List?) ?? [];
      for (final raw in groups) {
        final g = raw as Map;
        final resName = g['resourceName'] as String?;
        final groupType = g['groupType'] as String?;
        final name = (g['formattedName'] as String? ?? g['name'] as String?)?.trim();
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

  Future<List<AppContact>> fetchPersonalContacts(String accessToken) async {
    final results = <AppContact>[];
    String? pageToken;

    final groupNamesFuture = _fetchGroupNames(accessToken);
    Map<String, String>? groupNames;

    try {
      do {
        final response = await _dio.get(
          'https://people.googleapis.com/v1/people/me/connections',
          queryParameters: {
            'personFields':
                'names,emailAddresses,phoneNumbers,organizations,addresses,biographies,birthdays,nicknames,userDefined,memberships,photos',
            'pageSize': 1000,
            'pageToken': ?pageToken,
          },
          options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
        );

        groupNames ??= await groupNamesFuture;
        final connections = (response.data['connections'] as List?) ?? [];
        for (final raw in connections) {
          results.add(
            _mapPerson(
              Map<String, dynamic>.from(raw as Map),
              source: ContactSource.googlePersonal,
              groupNames: groupNames,
            ),
          );
        }
        pageToken = response.data['nextPageToken'] as String?;
      } while (pageToken != null);
    } on DioException {
      rethrow;
    }

    return results;
  }

  Future<List<AppContact>> fetchDomainDirectory(String accessToken) async {
    final results = <AppContact>[];
    String? pageToken;

    try {
      do {
        final response = await _dio.get(
          'https://people.googleapis.com/v1/people:listDirectoryPeople',
          queryParameters: {
            'readMask':
                'names,emailAddresses,phoneNumbers,organizations,addresses,biographies,photos',
            'sources': 'DIRECTORY_SOURCE_TYPE_DOMAIN_PROFILE',
            'pageSize': 500,
            'pageToken': ?pageToken,
          },
          options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
        );

        final people = (response.data['people'] as List?) ?? [];
        for (final raw in people) {
          results.add(
            _mapPerson(
              Map<String, dynamic>.from(raw as Map),
              source: ContactSource.googleWorkspace,
            ),
          );
        }
        pageToken = response.data['nextPageToken'] as String?;
      } while (pageToken != null);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      // A missing optional endpoint is expected only before any page.
      if (pageToken == null && results.isEmpty && (code == 400 || code == 403)) return [];
      rethrow;
    }

    return results;
  }

  Future<List<AppContact>> fetchOtherContacts(String accessToken) async {
    final results = <AppContact>[];
    String? pageToken;

    try {
      do {
        final response = await _dio.get(
          'https://people.googleapis.com/v1/otherContacts',
          queryParameters: {
            'readMask': 'names,emailAddresses,phoneNumbers,photos',
            'pageSize': 1000,
            'pageToken': ?pageToken,
          },
          options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
        );

        final others = (response.data['otherContacts'] as List?) ?? [];
        for (final raw in others) {
          results.add(
            _mapPerson(
              Map<String, dynamic>.from(raw as Map),
              source: ContactSource.googlePersonal,
            ),
          );
        }
        pageToken = response.data['nextPageToken'] as String?;
      } while (pageToken != null);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      // A missing optional endpoint is expected only before any page.
      if (pageToken == null && results.isEmpty && (code == 400 || code == 403)) return [];
      rethrow;
    }

    return results;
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
        : (orgs.isNotEmpty ? (orgs.first['location'] as String?)?.trim() : null);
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
