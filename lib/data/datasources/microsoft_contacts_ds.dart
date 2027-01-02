import 'package:dio/dio.dart';

import '../../core/cache/sync_cursor_store.dart';
import '../../core/network/resilient_http.dart';
import '../../domain/models/contact_model.dart';

/// Fetches Microsoft 365 / Entra ID contacts from 3 Microsoft Graph endpoints:
/// 1. `/v1.0/users/delta` (Organization Global Address List — incremental delta)
/// 2. `/v1.0/me/people` (Relevant colleagues)
/// 3. `/v1.0/me/contacts/delta` (Personal Outlook 365 contacts — incremental delta)
///
/// Uses `@odata.deltaLink` and `@removed` tombstones so subsequent syncs only
/// download changed/deleted contacts, falling back gracefully when an org
/// restricts scopes or expires a delta token.
class MicrosoftContactsDataSource {
  MicrosoftContactsDataSource({
    Dio? dio,
    SyncCursorStore? cursorStore,
    this.retryDelay = const Duration(milliseconds: 400),
  })  : _dio = dio ?? ResilientHttp.createDio(),
        _cursors = cursorStore ?? SyncCursorStore.instance;

  final Dio _dio;
  final SyncCursorStore _cursors;
  final Duration retryDelay;

  Future<List<AppContact>> fetchAllMicrosoftContacts(
    String accessToken, {
    String? accountEmail,
    List<AppContact>? previousContacts,
  }) async {
    List<AppContact>? prevUsers;
    List<AppContact>? prevPeople;
    List<AppContact>? prevContacts;
    if (previousContacts != null) {
      prevUsers = [];
      prevPeople = [];
      prevContacts = [];
      for (final c in previousContacts) {
        if (c.id.startsWith('ms_user_')) {
          prevUsers.add(c);
        } else if (c.id.startsWith('ms_people_')) {
          prevPeople.add(c);
        } else if (c.id.startsWith('ms_contact_')) {
          prevContacts.add(c);
        }
      }
    }

    final results = await Future.wait([
      fetchDirectoryUsers(
        accessToken,
        accountEmail: accountEmail,
        previousContacts: prevUsers,
      ),
      _fetchRelevantPeople(
        accessToken,
        previousContacts: prevPeople,
      ),
      fetchPersonalOutlookContacts(
        accessToken,
        accountEmail: accountEmail,
        previousContacts: prevContacts,
      ),
    ]);
    return results.expand((list) => list).toList();
  }

  Future<List<AppContact>> fetchDirectoryUsers(
    String accessToken, {
    String? accountEmail,
    List<AppContact>? previousContacts,
  }) async {
    final hasBaseline = previousContacts != null;
    final savedDelta = hasBaseline
        ? await _cursors.read('ms', 'users', accountEmail)
        : null;

    if (savedDelta != null) {
      try {
        return await _runUsersDelta(
          accessToken: accessToken,
          accountEmail: accountEmail,
          startUrl: savedDelta,
          baseline: previousContacts,
        );
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        if (code == 410 || code == 400 || code == 404) {
          await _cursors.write('ms', 'users', accountEmail, null);
        } else {
          rethrow;
        }
      }
    }

    try {
      return await _runUsersDelta(
        accessToken: accessToken,
        accountEmail: accountEmail,
        startUrl:
            'https://graph.microsoft.com/v1.0/users/delta?\$select=id,displayName,mail,mobilePhone,businessPhones,department,jobTitle,officeLocation',
        baseline: null,
      );
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 400 || code == 404 || code == 501) {
        await _cursors.write('ms','users',accountEmail,null);
        return _fetchDirectoryUsersFullFallback(accessToken);
      }
      if (code == 403) {
        await _cursors.write('ms','users',accountEmail,null);
        return [];
      }
      rethrow;
    }
  }

  Future<List<AppContact>> _runUsersDelta({
    required String accessToken,
    required String? accountEmail,
    required String startUrl,
    required List<AppContact>? baseline,
  }) async {
    final byId = <String, AppContact>{
      if (baseline != null)
        for (final c in baseline) c.id: c,
    };
    String? nextLink = startUrl;
    String? deltaLink;

    while (nextLink != null) {
      final url = nextLink;
      final response = await ResilientHttp.withRetry(
        () => _dio.get(
          url,
          options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
        ),
        initialDelay: retryDelay,
      );

      final users = (response.data['value'] as List?) ?? [];
      for (final raw in users) {
        final u = Map<String, dynamic>.from(raw as Map);
        final id = u['id'];
        if (id == null) continue;
        final contactId = 'ms_user_$id';
        if (u['@removed'] != null) {
          byId.remove(contactId);
          continue;
        }
        final businessPhones = (u['businessPhones'] as List?) ?? [];
        final phones = <String>[
          ?u['mobilePhone'] as String?,
          ...businessPhones.whereType<String>(),
        ];
        byId[contactId] = AppContact(
          id: contactId,
          displayName: (u['displayName'] as String?) ?? 'Nhân sự',
          email: u['mail'] as String?,
          phones: phones,
          department: u['department'] as String?,
          jobTitle: u['jobTitle'] as String?,
          officeLocation: u['officeLocation'] as String?,
          sources: const [ContactSource.microsoft365],
          notes: 'Danh bạ toàn cơ quan Microsoft 365 / Entra ID.',
          updatedAt: DateTime.now(),
        );
      }
      nextLink = response.data['@odata.nextLink'] as String?;
      final dl = response.data['@odata.deltaLink'] as String?;
      if (dl != null && dl.isNotEmpty) deltaLink = dl;
    }

    await _cursors.write('ms', 'users', accountEmail, deltaLink);
    return byId.values.toList();
  }

  Future<List<AppContact>> _fetchDirectoryUsersFullFallback(
    String accessToken,
  ) async {
    final results = <AppContact>[];
    String? nextLink =
        'https://graph.microsoft.com/v1.0/users?\$select=id,displayName,mail,mobilePhone,businessPhones,department,jobTitle,officeLocation&\$top=500';
    var pagesRead = 0;
    try {
      while (nextLink != null) {
        final url = nextLink;
        final response = await ResilientHttp.withRetry(
          () => _dio.get(
            url,
            options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
          ),
          initialDelay: retryDelay,
        );
        final users = (response.data['value'] as List?) ?? [];
        for (final raw in users) {
          final u = Map<String, dynamic>.from(raw as Map);
          final businessPhones = (u['businessPhones'] as List?) ?? [];
          final phones = <String>[
            ?u['mobilePhone'] as String?,
            ...businessPhones.whereType<String>(),
          ];
          results.add(
            AppContact(
              id: 'ms_user_${u['id']}',
              displayName: (u['displayName'] as String?) ?? 'Nhân sự',
              email: u['mail'] as String?,
              phones: phones,
              department: u['department'] as String?,
              jobTitle: u['jobTitle'] as String?,
              officeLocation: u['officeLocation'] as String?,
              sources: const [ContactSource.microsoft365],
              notes: 'Danh bạ toàn cơ quan Microsoft 365 / Entra ID.',
              updatedAt: DateTime.now(),
            ),
          );
        }
        pagesRead++;
        nextLink = response.data['@odata.nextLink'] as String?;
      }
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (pagesRead == 0 && (code == 400 || code == 403)) return [];
      rethrow;
    }
    return results;
  }

  Future<List<AppContact>> _fetchRelevantPeople(
    String accessToken, {
    List<AppContact>? previousContacts,
  }) async {
    final results = <AppContact>[];
    String? nextLink = 'https://graph.microsoft.com/v1.0/me/people?\$top=250';

    var pagesRead = 0;
    try {
      while (nextLink != null) {
        final url = nextLink;
        final response = await ResilientHttp.withRetry(
          () => _dio.get(
            url,
            options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
          ),
          initialDelay: retryDelay,
        );

        final people = (response.data['value'] as List?) ?? [];
        for (final raw in people) {
          final p = Map<String, dynamic>.from(raw as Map);
          final emails = (p['scoredEmailAddresses'] as List?) ?? [];
          final phones = (p['phones'] as List?) ?? [];

          final emailList = AppContact.uniqueEmails(
            emails.map((e) => e['address']).whereType<String>(),
          );
          final phoneList =
              phones.map((e) => e['number']).whereType<String>().toList();

          results.add(
            AppContact(
              id: 'ms_people_${p['id']}',
              displayName: (p['displayName'] as String?) ??
                  (emailList.firstOrNull ?? 'Đồng nghiệp'),
              emails: emailList,
              phones: phoneList,
              department: p['department'] as String?,
              jobTitle: p['jobTitle'] as String?,
              officeLocation: p['officeLocation'] as String?,
              sources: const [ContactSource.microsoft365],
              notes: 'Đồng nghiệp liên hệ thường xuyên trên Microsoft 365.',
              updatedAt: DateTime.now(),
            ),
          );
        }
        pagesRead++;
        nextLink = response.data['@odata.nextLink'] as String?;
      }
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (pagesRead == 0 && (code == 400 || code == 403)) return [];
      if (previousContacts != null && previousContacts.isNotEmpty && code != 401) {
        return previousContacts;
      }
      rethrow;
    }

    return results;
  }

  Future<List<AppContact>> fetchPersonalOutlookContacts(
    String accessToken, {
    String? accountEmail,
    List<AppContact>? previousContacts,
  }) async {
    final hasBaseline = previousContacts != null;
    final savedDelta = hasBaseline
        ? await _cursors.read('ms', 'contacts', accountEmail)
        : null;

    if (savedDelta != null) {
      try {
        return await _runPersonalContactsDelta(
          accessToken: accessToken,
          accountEmail: accountEmail,
          startUrl: savedDelta,
          baseline: previousContacts,
        );
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        if (code == 410 || code == 400 || code == 404) {
          await _cursors.write('ms', 'contacts', accountEmail, null);
        } else {
          rethrow;
        }
      }
    }

    try {
      return await _runPersonalContactsDelta(
        accessToken: accessToken,
        accountEmail: accountEmail,
        startUrl:
            'https://graph.microsoft.com/v1.0/me/contacts/delta?\$select=id,displayName,emailAddresses,mobilePhone,businessPhones,department,jobTitle,officeLocation',
        baseline: null,
      );
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 400 || code == 404 || code == 501) {
        await _cursors.write('ms','contacts',accountEmail,null);
        return _fetchPersonalContactsFullFallback(accessToken);
      }
      rethrow;
    }
  }

  Future<List<AppContact>> _runPersonalContactsDelta({
    required String accessToken,
    required String? accountEmail,
    required String startUrl,
    required List<AppContact>? baseline,
  }) async {
    final byId = <String, AppContact>{
      if (baseline != null)
        for (final c in baseline) c.id: c,
    };
    String? nextLink = startUrl;
    String? deltaLink;

    while (nextLink != null) {
      final url = nextLink;
      final response = await ResilientHttp.withRetry(
        () => _dio.get(
          url,
          options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
        ),
        initialDelay: retryDelay,
      );

      final contacts = (response.data['value'] as List?) ?? [];
      for (final raw in contacts) {
        final c = Map<String, dynamic>.from(raw as Map);
        final id = c['id'];
        if (id == null) continue;
        final contactId = 'ms_contact_$id';
        if (c['@removed'] != null) {
          byId.remove(contactId);
          continue;
        }
        final emails = (c['emailAddresses'] as List?) ?? [];
        final businessPhones = (c['businessPhones'] as List?) ?? [];

        final emailList = AppContact.uniqueEmails(
          emails.map((e) => e['address']).whereType<String>(),
        );
        final phones = <String>[
          ?c['mobilePhone'] as String?,
          ...businessPhones.whereType<String>(),
        ];

        byId[contactId] = AppContact(
          id: contactId,
          displayName: (c['displayName'] as String?) ??
              (emailList.firstOrNull ?? 'Liên hệ'),
          emails: emailList,
          phones: phones,
          department: c['department'] as String?,
          jobTitle: c['jobTitle'] as String?,
          officeLocation: c['officeLocation'] as String?,
          sources: const [ContactSource.microsoft365],
          notes: 'Danh bạ Outlook 365 cá nhân.',
          updatedAt: DateTime.now(),
        );
      }
      nextLink = response.data['@odata.nextLink'] as String?;
      final dl = response.data['@odata.deltaLink'] as String?;
      if (dl != null && dl.isNotEmpty) deltaLink = dl;
    }

    await _cursors.write('ms', 'contacts', accountEmail, deltaLink);
    return byId.values.toList();
  }

  Future<List<AppContact>> _fetchPersonalContactsFullFallback(
    String accessToken,
  ) async {
    final results = <AppContact>[];
    String? nextLink =
        'https://graph.microsoft.com/v1.0/me/contacts?\$select=id,displayName,emailAddresses,mobilePhone,businessPhones,department,jobTitle,officeLocation&\$top=500';
    while (nextLink != null) {
      final url = nextLink;
      final response = await ResilientHttp.withRetry(
        () => _dio.get(
          url,
          options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
        ),
        initialDelay: retryDelay,
      );
      final contacts = (response.data['value'] as List?) ?? [];
      for (final raw in contacts) {
        final c = Map<String, dynamic>.from(raw as Map);
        final emails = (c['emailAddresses'] as List?) ?? [];
        final businessPhones = (c['businessPhones'] as List?) ?? [];
        final emailList = AppContact.uniqueEmails(
          emails.map((e) => e['address']).whereType<String>(),
        );
        final phones = <String>[
          ?c['mobilePhone'] as String?,
          ...businessPhones.whereType<String>(),
        ];
        results.add(
          AppContact(
            id: 'ms_contact_${c['id']}',
            displayName: (c['displayName'] as String?) ??
                (emailList.firstOrNull ?? 'Liên hệ'),
            emails: emailList,
            phones: phones,
            department: c['department'] as String?,
            jobTitle: c['jobTitle'] as String?,
            officeLocation: c['officeLocation'] as String?,
            sources: const [ContactSource.microsoft365],
            notes: 'Danh bạ Outlook 365 cá nhân.',
            updatedAt: DateTime.now(),
          ),
        );
      }
      nextLink = response.data['@odata.nextLink'] as String?;
    }
    return results;
  }
}
