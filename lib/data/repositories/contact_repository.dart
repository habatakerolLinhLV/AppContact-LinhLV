import 'dart:isolate';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../../core/auth/oauth_service.dart';
import '../../domain/models/contact_model.dart';
import '../datasources/demo_contacts_ds.dart';
import '../datasources/device_contacts_ds.dart';
import '../datasources/google_contacts_ds.dart';
import '../datasources/microsoft_contacts_ds.dart';
import '../local/app_database.dart';

class ContactRepository {
  ContactRepository({
    AppDatabase? db,
    DeviceContactsDataSource? deviceDs,
    GoogleContactsDataSource? googleDs,
    MicrosoftContactsDataSource? microsoftDs,
  })  : _db = db ?? AppDatabase.instance,
        _deviceDs = deviceDs ?? DeviceContactsDataSource(),
        _googleDs = googleDs ?? GoogleContactsDataSource(),
        _microsoftDs = microsoftDs ?? MicrosoftContactsDataSource();

  final AppDatabase _db;
  final DeviceContactsDataSource _deviceDs;
  final GoogleContactsDataSource _googleDs;
  final MicrosoftContactsDataSource _microsoftDs;

  Future<List<AppContact>> getCachedContacts() => _db.getAllContacts();

  Future<List<AppContact>> syncAll(DomainSession session) async {
    final futures = <Future<List<AppContact>>>[];

    if (session.isGoogleSignedIn) {
      if (session.googleDemoMode || session.googleAccessToken == null) {
        futures.add(Future.value(DemoContactsDataSource.googleWorkspaceDemo()));
      } else {
        final token = session.googleAccessToken!;
        futures.add(_googleDs.fetchDomainDirectory(token));
        futures.add(_googleDs.fetchPersonalContacts(token));
      }
    }

    if (session.isMicrosoftSignedIn) {
      if (session.microsoftDemoMode || session.microsoftAccessToken == null) {
        futures.add(Future.value(DemoContactsDataSource.microsoft365Demo()));
      } else {
        futures.add(_fetchMicrosoftWithAutoRefresh(session.microsoftAccessToken!));
      }
    }

    futures.add(_deviceDs.fetchDeviceContacts());

    final batches = await Future.wait(futures);
    final allRaw = batches.expand((e) => e).toList();

    // Offload deduplication & Vietnamese sorting to a background Isolate for 120Hz zero-jank UI
    final result = kIsWeb
        ? mergeAndSortContacts(allRaw)
        : await Isolate.run(() => mergeAndSortContacts(allRaw));

    await _db.replaceAllContacts(result);
    return result;
  }

  Future<List<AppContact>> _fetchMicrosoftWithAutoRefresh(String token) async {
    try {
      return await _microsoftDs.fetchAllMicrosoftContacts(token);
    } catch (_) {
      final refreshed = await OAuthService.instance.refreshMicrosoftTokenIfNeeded();
      if (refreshed != null && refreshed.isNotEmpty) {
        return _microsoftDs.fetchAllMicrosoftContacts(refreshed);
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
    // Warm up late final search/display fields inside the background Isolate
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
