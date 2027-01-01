import 'package:dio/dio.dart';

import '../../domain/models/contact_model.dart';

/// Fetches Microsoft 365 / Entra ID organization directory and personal contacts via Microsoft Graph API.
class MicrosoftContactsDataSource {
  final Dio _dio = Dio();

  Future<List<AppContact>> fetchDirectoryUsers(String accessToken) async {
    final results = <AppContact>[];
    String? nextLink =
        'https://graph.microsoft.com/v1.0/users?\$select=id,displayName,mail,mobilePhone,businessPhones,department,jobTitle,officeLocation&\$top=500';

    while (nextLink != null) {
      final response = await _dio.get(
        nextLink,
        options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
      );

      final users = (response.data['value'] as List?) ?? [];
      for (final raw in users) {
        final u = Map<String, dynamic>.from(raw as Map);
        final businessPhones = (u['businessPhones'] as List?) ?? [];
        final phone = (u['mobilePhone'] as String?) ??
            (businessPhones.isNotEmpty ? businessPhones.first as String? : null);

        results.add(
          AppContact(
            id: 'ms_${u['id']}',
            displayName: (u['displayName'] as String?) ?? 'Nhân sự',
            email: u['mail'] as String?,
            phoneNumber: phone,
            department: u['department'] as String?,
            jobTitle: u['jobTitle'] as String?,
            officeLocation: u['officeLocation'] as String?,
            sources: const [ContactSource.microsoft365],
            notes: 'Tự động đồng bộ từ Microsoft 365 / Entra ID.',
            updatedAt: DateTime.now(),
          ),
        );
      }

      nextLink = response.data['@odata.nextLink'] as String?;
    }

    return results;
  }
}
