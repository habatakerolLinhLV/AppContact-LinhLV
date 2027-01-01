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

    // Two records are the same person when they share an email, or share a
    // phone number AND have matching names (colleagues often share a
    // switchboard number).
    final merged = <AppContact>[];
    final byEmail = <String, int>{};
    final byPhone = <String, List<int>>{};

    for (final item in copy) {
      int? match;
      for (final e in item.emails) {
        match ??= byEmail[e.toLowerCase()];
      }
      for (final n in item.phones) {
        for (final i in byPhone[AppContact.phoneKey(n)] ?? const <int>[]) {
          if (match == null && _sameName(merged[i], item)) match = i;
        }
      }

      final index = match ?? merged.length;
      if (match == null) {
        merged.add(item);
      } else {
        final existing = merged[index];
        merged[index] = existing.copyWith(
          phones: [...existing.phones, ...item.phones],
          emails: [...existing.emails, ...item.emails],
          department: existing.department ?? item.department,
          jobTitle: existing.jobTitle ?? item.jobTitle,
          officeLocation: existing.officeLocation ?? item.officeLocation,
          photoUrl: existing.photoUrl ?? item.photoUrl,
          sources: {...existing.sources, ...item.sources}.toList(),
        );
      }

      for (final e in item.emails) {
        byEmail[e.toLowerCase()] = index;
      }
      for (final n in item.phones) {
        final list = byPhone.putIfAbsent(AppContact.phoneKey(n), () => []);
        if (!list.contains(index)) list.add(index);
      }
    }

    final sorted = merged.toList()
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

  /// Ignores case, spacing and word order. Diacritics are only ignored when one
  /// side was typed without any, so "Hùng" and "Hưng" stay separate.
  static bool _sameName(AppContact a, AppContact b) {
    String words(String s) =>
        (s.toLowerCase().trim().split(RegExp(r'\s+'))..sort()).join(' ');
    String plain(String s) => words(AppContact.removeVietnameseDiacritics(s));

    final x = a.displayName, y = b.displayName;
    if (words(x) == words(y)) return true;
    bool unaccented(String s) =>
        s.toLowerCase() == AppContact.removeVietnameseDiacritics(s);
    return (unaccented(x) || unaccented(y)) && plain(x) == plain(y);
  }
}
