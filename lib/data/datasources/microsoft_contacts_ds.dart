import 'package:dio/dio.dart';

import '../../domain/models/contact_model.dart';

/// Fetches Microsoft 365 / Entra ID contacts from 3 Microsoft Graph endpoints:
/// 1. `/v1.0/users` (Organization Global Address List — requires User.ReadBasic.All)
/// 2. `/v1.0/me/people` (Relevant colleagues — requires People.Read)
/// 3. `/v1.0/me/contacts` (Personal Outlook 365 contacts — requires Contacts.Read)
///
/// Each endpoint degrades gracefully if an organization restricts one of the scopes.
class MicrosoftContactsDataSource {
  final Dio _dio = Dio();

  Future<List<AppContact>> fetchAllMicrosoftContacts(String accessToken) async {
    final results = await Future.wait([
      _fetchDirectoryUsers(accessToken),
      _fetchRelevantPeople(accessToken),
      _fetchPersonalOutlookContacts(accessToken),
    ]);
    return results.expand((list) => list).toList();
  }

  Future<List<AppContact>> _fetchDirectoryUsers(String accessToken) async {
    final results = <AppContact>[];
    String? nextLink =
        'https://graph.microsoft.com/v1.0/users?\$select=id,displayName,mail,mobilePhone,businessPhones,department,jobTitle,officeLocation&\$top=500';

    var pagesRead = 0;
    try {
      while (nextLink != null) {
        final response = await _dio.get(
          nextLink,
          options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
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
      // A missing optional endpoint is expected only before any page.
      if (pagesRead == 0 && (code == 400 || code == 403)) return [];
      rethrow;
    }

    return results;
  }

  Future<List<AppContact>> _fetchRelevantPeople(String accessToken) async {
    final results = <AppContact>[];
    String? nextLink =
        'https://graph.microsoft.com/v1.0/me/people?\$top=250';

    var pagesRead = 0;
    try {
      while (nextLink != null) {
        final response = await _dio.get(
          nextLink,
          options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
        );

        final people = (response.data['value'] as List?) ?? [];
        for (final raw in people) {
          final p = Map<String, dynamic>.from(raw as Map);
          final emails = (p['scoredEmailAddresses'] as List?) ?? [];
          final phones = (p['phones'] as List?) ?? [];

          final emailList = AppContact.uniqueEmails(
              emails.map((e) => e['address']).whereType<String>());
          final phoneList =
              phones.map((e) => e['number']).whereType<String>().toList();

          results.add(
            AppContact(
              id: 'ms_people_${p['id']}',
              displayName: (p['displayName'] as String?) ?? (emailList.firstOrNull ?? 'Đồng nghiệp'),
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
      // A missing optional endpoint is expected only before any page.
      if (pagesRead == 0 && (code == 400 || code == 403)) return [];
      rethrow;
    }

    return results;
  }

  Future<List<AppContact>> _fetchPersonalOutlookContacts(
    String accessToken,
  ) async {
    final results = <AppContact>[];
    String? nextLink =
        'https://graph.microsoft.com/v1.0/me/contacts?\$select=id,displayName,emailAddresses,mobilePhone,businessPhones,department,jobTitle,officeLocation&\$top=500';

    try {
      while (nextLink != null) {
        final response = await _dio.get(
          nextLink,
          options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
        );

        final contacts = (response.data['value'] as List?) ?? [];
        for (final raw in contacts) {
          final c = Map<String, dynamic>.from(raw as Map);
          final emails = (c['emailAddresses'] as List?) ?? [];
          final businessPhones = (c['businessPhones'] as List?) ?? [];

          final emailList = AppContact.uniqueEmails(
              emails.map((e) => e['address']).whereType<String>());
          final phones = <String>[
            ?c['mobilePhone'] as String?,
            ...businessPhones.whereType<String>(),
          ];

          results.add(
            AppContact(
              id: 'ms_contact_${c['id']}',
              displayName: (c['displayName'] as String?) ?? (emailList.firstOrNull ?? 'Liên hệ'),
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
    } on DioException {
      rethrow;
    }

    return results;
  }
}
