import 'package:dio/dio.dart';

import '../../core/network/resilient_http.dart';
import '../../domain/models/contact_model.dart';

/// Fetches corporate directory contacts from any OIDC-protected REST API
/// (e.g. internal LDAP/AD gateway, Okta, Keycloak, Zoho, or custom enterprise API).
class CustomDomainDataSource {
  CustomDomainDataSource({Dio? dio})
      : _dio = dio ?? ResilientHttp.createDio();

  final Dio _dio;

  Future<List<AppContact>> fetchContacts({
    required String apiUrl,
    required String accessToken,
  }) async {
    if (apiUrl.trim().isEmpty) return [];

    final response = await ResilientHttp.withRetry(
      () => _dio.get(
        apiUrl.trim(),
        options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
      ),
    );

    final data = response.data;
    List rawList = const [];
    if (data is List) {
      rawList = data;
    } else if (data is Map) {
      rawList = (data['contacts'] as List?) ??
          (data['users'] as List?) ??
          (data['people'] as List?) ??
          (data['items'] as List?) ??
          (data['value'] as List?) ??
          (data['data'] as List?) ??
          const [];
    }

    final now = DateTime.now();
    return rawList.whereType<Map>().map((raw) {
      final m = Map<String, dynamic>.from(raw);
      final name = (m['displayName'] ??
              m['fullName'] ??
              m['name'] ??
              m['email'] ??
              'Nhân sự')
          .toString();
      final email =
          (m['email'] ?? m['mail'] ?? m['userPrincipalName'])?.toString();
      final phones = [
        for (final k in ['mobilePhone', 'mobile', 'phoneNumber', 'phone'])
          ?m[k]?.toString(),
      ];
      final dept = (m['department'] ?? m['dept'] ?? m['unit'])?.toString();
      final title = (m['jobTitle'] ?? m['title'] ?? m['position'])?.toString();
      final office = (m['officeLocation'] ?? m['office'])?.toString();
      final photo = (m['photoUrl'] ?? m['avatar'])?.toString();

      return AppContact(
        id: 'custom_${m['id'] ?? email ?? name.hashCode}',
        displayName: name,
        email: email,
        phones: phones,
        department: dept,
        jobTitle: title,
        officeLocation: office,
        photoUrl: photo,
        sources: const [ContactSource.googleWorkspace],
        notes: 'Đồng bộ từ tài khoản Domain doanh nghiệp (OIDC).',
        updatedAt: now,
      );
    }).toList();
  }
}
