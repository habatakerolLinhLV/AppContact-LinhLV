import 'dart:isolate';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../../core/auth/oauth_service.dart';
import '../../domain/models/contact_model.dart';
import '../datasources/custom_domain_ds.dart';
import '../datasources/demo_contacts_ds.dart';
import '../datasources/device_contacts_ds.dart';
import '../datasources/file_import_ds.dart';
import '../datasources/google_contacts_ds.dart';
import '../datasources/microsoft_contacts_ds.dart';
import '../local/app_database.dart';

class ContactRepository {
  ContactRepository({
    AppDatabase? db,
    DeviceContactsDataSource? deviceDs,
    GoogleContactsDataSource? googleDs,
    MicrosoftContactsDataSource? microsoftDs,
    CustomDomainDataSource? customDomainDs,
    FileImportDataSource? fileImportDs,
  })  : _db = db ?? AppDatabase.instance,
        _deviceDs = deviceDs ?? DeviceContactsDataSource(),
        _googleDs = googleDs ?? GoogleContactsDataSource(),
        _microsoftDs = microsoftDs ?? MicrosoftContactsDataSource(),
        _customDomainDs = customDomainDs ?? CustomDomainDataSource(),
        _fileImportDs = fileImportDs ?? FileImportDataSource();

  final AppDatabase _db;
  final DeviceContactsDataSource _deviceDs;
  final GoogleContactsDataSource _googleDs;
  final MicrosoftContactsDataSource _microsoftDs;
  final CustomDomainDataSource _customDomainDs;
  final FileImportDataSource _fileImportDs;

  Future<List<AppContact>> getCachedContacts() => _db.getAllContacts();

  Future<int> importContactsFromFile() => _fileImportDs.pickAndImportFile();

  Future<List<AppContact>> syncAll(DomainSession session) async {
    final futures = <Future<List<AppContact>>>[];

    // 1. Google Workspace + Gmail Personal + Other Contacts (with 401 auto-refresh)
    if (session.isGoogleSignedIn) {
      if (session.googleDemoMode || session.googleAccessToken == null) {
        futures.add(Future.value(DemoContactsDataSource.googleWorkspaceDemo()));
      } else {
        futures.add(_fetchGoogleWithAutoRefresh(session.googleAccessToken!));
      }
    }

    // 2. Microsoft 365 / Entra ID (3 Graph endpoints with 401 auto-refresh)
    if (session.isMicrosoftSignedIn) {
      if (session.microsoftDemoMode || session.microsoftAccessToken == null) {
        futures.add(Future.value(DemoContactsDataSource.microsoft365Demo()));
      } else {
        futures.add(_fetchMicrosoftWithAutoRefresh(session.microsoftAccessToken!));
      }
    }

    // 3. Other Corporate Domain (Generic OIDC with 401 auto-refresh)
    if (session.isCustomDomainSignedIn &&
        session.customDomainAccessToken != null) {
      futures.add(
        _fetchCustomDomainWithAutoRefresh(session.customDomainAccessToken!),
      );
    }

    // 4. Imported vCard (.vcf) / CSV contacts
    futures.add(_fileImportDs.loadImportedContacts());

    // 5. Native Device / iCloud Contacts
    futures.add(_deviceDs.fetchDeviceContacts());

    final batches = await Future.wait(futures);
    final allRaw = batches.expand((e) => e).toList();

    final result = kIsWeb
        ? mergeAndSortContacts(allRaw)
        : await Isolate.run(() => mergeAndSortContacts(allRaw));

    await _db.replaceAllContacts(result);
    return result;
  }

  Future<List<AppContact>> _fetchGoogleWithAutoRefresh(String token) async {
    try {
      return await _googleDs.fetchAllGoogleContacts(token);
    } catch (_) {
      final refreshed = await OAuthService.instance.refreshGoogleTokenIfNeeded();
      if (refreshed != null && refreshed.isNotEmpty) {
        return _googleDs.fetchAllGoogleContacts(refreshed);
      }
      rethrow;
    }
  }

  Future<List<AppContact>> _fetchMicrosoftWithAutoRefresh(String token) async {
    try {
      return await _microsoftDs.fetchAllMicrosoftContacts(token);
    } catch (_) {
      final refreshed =
          await OAuthService.instance.refreshMicrosoftTokenIfNeeded();
      if (refreshed != null && refreshed.isNotEmpty) {
        return _microsoftDs.fetchAllMicrosoftContacts(refreshed);
      }
      rethrow;
    }
  }

  Future<List<AppContact>> _fetchCustomDomainWithAutoRefresh(
    String token,
  ) async {
    final config = await OAuthService.instance.loadConfig();
    if (config.customContactsApiUrl.isEmpty) return [];
    try {
      return await _customDomainDs.fetchContacts(
        apiUrl: config.customContactsApiUrl,
        accessToken: token,
      );
    } catch (_) {
      final refreshed =
          await OAuthService.instance.refreshCustomDomainTokenIfNeeded();
      if (refreshed != null && refreshed.isNotEmpty) {
        return _customDomainDs.fetchContacts(
          apiUrl: config.customContactsApiUrl,
          accessToken: refreshed,
        );
      }
      rethrow;
    }
  }

  /// Pure function executed inside a background Isolate.
  static List<AppContact> mergeAndSortContacts(List<AppContact> allRaw) {
    final copy = List<AppContact>.from(allRaw);
    copy.sort((a, b) {
      final aPrio = a.isDomainContact ? 0 : 1;
      final bPrio = b.isDomainContact ? 0 : 1;
      return aPrio.compareTo(bPrio);
    });

    final merged = <String, AppContact>{};
    for (final item in copy) {
      final key = _dedupeKey(item);
      if (!merged.containsKey(key)) {
        merged[key] = item;
      } else {
        final existing = merged[key]!;
        final combinedSources = {...existing.sources, ...item.sources}.toList();
        merged[key] = existing.copyWith(
          phoneNumber: (existing.phoneNumber == null ||
                  existing.phoneNumber!.isEmpty)
              ? item.phoneNumber
              : existing.phoneNumber,
          email: (existing.email == null || existing.email!.isEmpty)
              ? item.email
              : existing.email,
          department: existing.department ?? item.department,
          jobTitle: existing.jobTitle ?? item.jobTitle,
          officeLocation: existing.officeLocation ?? item.officeLocation,
          photoUrl: existing.photoUrl ?? item.photoUrl,
          sources: combinedSources,
        );
      }
    }

    final sorted = merged.values.toList()
      ..sort(
        (a, b) => AppContact.removeVietnameseDiacritics(a.displayName)
            .compareTo(AppContact.removeVietnameseDiacritics(b.displayName)),
      );
    for (final c in sorted) {
      c.matchesNormalizedQuery('', '');
      c.acronym;
      c.phoneDigits;
      c.groupLetter;
      c.subtitle;
    }
    return sorted;
  }

  static String _dedupeKey(AppContact c) {
    final email = c.email?.trim().toLowerCase();
    if (email != null && email.isNotEmpty) return 'email:$email';
    final phone = _normalizePhone(c.phoneNumber);
    if (phone != null && phone.isNotEmpty) return 'phone:$phone';
    return 'id:${c.id}';
  }

  static String? _normalizePhone(String? raw) {
    if (raw == null) return null;
    final digits = raw.replaceAll(RegExp(r'[^\d+]'), '');
    if (digits.isEmpty) return null;
    if (digits.startsWith('0') && digits.length >= 10) {
      return '+84${digits.substring(1)}';
    }
    return digits;
  }
}
