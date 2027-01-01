import 'package:dio/dio.dart';

import '../../domain/models/contact_model.dart';

/// Fetches both Personal Google Contacts and Google Workspace Domain Directory via Google People API.
class GoogleContactsDataSource {
  final Dio _dio = Dio();

  Future<List<AppContact>> fetchPersonalContacts(String accessToken) async {
    final results = <AppContact>[];
    String? pageToken;

    do {
      final response = await _dio.get(
        'https://people.googleapis.com/v1/people/me/connections',
        queryParameters: {
          'personFields': 'names,emailAddresses,phoneNumbers,organizations,photos',
          'pageSize': 1000,
          'pageToken': ?pageToken,
        },
        options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
      );

      final connections = (response.data['connections'] as List?) ?? [];
      for (final raw in connections) {
        results.add(
          _mapPerson(
            Map<String, dynamic>.from(raw as Map),
            source: ContactSource.googlePersonal,
          ),
        );
      }
      pageToken = response.data['nextPageToken'] as String?;
    } while (pageToken != null);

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
            'readMask': 'names,emailAddresses,phoneNumbers,organizations,photos',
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
      // Personal @gmail.com accounts return 400/403 for directory endpoint; ignore gracefully.
      if (e.response?.statusCode != 400 && e.response?.statusCode != 403) {
        rethrow;
      }
    }

    return results;
  }

  AppContact _mapPerson(
    Map<String, dynamic> p, {
    required String source,
  }) {
    final resourceName = (p['resourceName'] as String?) ?? '${p.hashCode}';
    final names = (p['names'] as List?) ?? [];
    final emails = (p['emailAddresses'] as List?) ?? [];
    final phones = (p['phoneNumbers'] as List?) ?? [];
    final orgs = (p['organizations'] as List?) ?? [];
    final photos = (p['photos'] as List?) ?? [];

    final email = emails.isNotEmpty ? emails.first['value'] as String? : null;
    final phone = phones.isNotEmpty ? phones.first['value'] as String? : null;
    final photoUrl = photos.isNotEmpty ? photos.first['url'] as String? : null;
    final displayName = names.isNotEmpty
        ? (names.first['displayName'] as String? ?? 'Không tên')
        : (email ?? phone ?? 'Không tên');

    return AppContact(
      id: '${source}_$resourceName',
      displayName: displayName,
      email: email,
      phoneNumber: phone,
      department: orgs.isNotEmpty ? orgs.first['department'] as String? : null,
      jobTitle: orgs.isNotEmpty ? orgs.first['title'] as String? : null,
      officeLocation: orgs.isNotEmpty ? orgs.first['location'] as String? : null,
      photoUrl: photoUrl,
      sources: [source],
      notes: source == ContactSource.googleWorkspace
          ? 'Tự động đồng bộ từ Google Workspace Directory.'
          : 'Đồng bộ từ danh bạ Google cá nhân.',
      updatedAt: DateTime.now(),
    );
  }
}
