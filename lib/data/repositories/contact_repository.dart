import 'dart:isolate';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../../core/auth/oauth_service.dart';
import '../../core/cache/sync_cursor_store.dart';
import '../../domain/models/contact_model.dart';
import '../datasources/custom_domain_ds.dart';
import '../datasources/demo_contacts_ds.dart';
import '../datasources/device_contacts_ds.dart';
import '../datasources/file_import_ds.dart';
import '../datasources/google_contacts_ds.dart';
import '../datasources/microsoft_contacts_ds.dart';
import '../local/app_database.dart';

class ContactSyncResult {
  const ContactSyncResult(this.contacts, this.failedSources);
  final List<AppContact> contacts;
  final List<String> failedSources;
}

class ContactRepository {
  ContactRepository({
    AppDatabase? db,
    DeviceContactsDataSource? deviceDs,
    GoogleContactsDataSource? googleDs,
    MicrosoftContactsDataSource? microsoftDs,
    CustomDomainDataSource? customDomainDs,
    FileImportDataSource? fileImportDs,
  }) : _db = db ?? AppDatabase.instance,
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

  /// Never flash a previous account's contacts. On a normal relaunch there
  /// is no need to decode all source snapshots or read merged rows twice.
  Future<List<AppContact>> startupContacts(DomainSession session) async {
    final keys = await _db.snapshotKeys();
    if (keys.isEmpty ||
        !_sourceKeys(session).values.toSet().containsAll(keys)) {
      return pruneInactive(session);
    }
    return getCachedContacts();
  }

  Future<int> importContactsFromFile() => _fileImportDs.pickAndImportFile();

  static Map<String, String> _sourceKeys(DomainSession session) {
    String account(String provider, String email, bool demo) =>
        '$provider:${demo ? "demo" : "live"}:${email.trim().toLowerCase()}';
    return {
      'device': 'device',
      'local': 'local',
      'file': 'file',
      if (session.isGoogleSignedIn)
        'google': account(
          'google',
          session.googleEmail!,
          session.googleDemoMode,
        ),
      if (session.isMicrosoftSignedIn)
        'microsoft': account(
          'microsoft',
          session.microsoftEmail!,
          session.microsoftDemoMode,
        ),
      if (session.isCustomDomainSignedIn)
        'custom': account('custom', session.customDomainEmail!, false),
    };
  }

  Future<List<AppContact>> pruneInactive(
    DomainSession session, {
    DomainSession? previous,
  }) async {
    final keys = _sourceKeys(session);
    final snapshots = await _db.readSourceSnapshots();
    if (snapshots == null) {
      // Legacy mergers cannot separate individual fields. Drop affected rows
      // conservatively; the next complete sync rebuilds them from clean inputs.
      final before = previous == null ? keys : _sourceKeys(previous);
      final blocked = <String>{
        if ((!keys.containsKey('google') && !keys.containsKey('custom')) ||
            keys['google'] != before['google'] ||
            keys['custom'] != before['custom'])
          ContactSource.googleWorkspace,
        if (!keys.containsKey('google') || keys['google'] != before['google'])
          ContactSource.googlePersonal,
        if (!keys.containsKey('microsoft') ||
            keys['microsoft'] != before['microsoft'])
          ContactSource.microsoft365,
      };
      final old = await _db.getAllContacts();
      final kept = old
          .where((item) => !item.sources.any(blocked.contains))
          .toList();
      if (kept.length != old.length) await _db.replaceAllContacts(kept);
      return kept;
    }
    final activeKeys = keys.values.toSet();
    final retained = Map<String, List<AppContact>>.of(snapshots)
      ..removeWhere((key, _) => !activeKeys.contains(key));
    if (retained.length == snapshots.length) return _db.getAllContacts();
    final contacts = await _mergeAsync(retained);
    await _db.replaceAllContacts(contacts, snapshots: retained);
    return contacts;
  }

  static Future<List<AppContact>> _mergeAsync(
    Map<String, List<AppContact>> snapshots, {
    bool byFirstName = true,
  }) async {
    final raw = snapshots.values.expand((items) => items).toList();
    return kIsWeb
        ? mergeAndSortContacts(raw, byFirstName: byFirstName)
        : await Isolate.run(
            () => mergeAndSortContacts(raw, byFirstName: byFirstName),
          );
  }

  static String _sourceLabel(String source) => switch (source) {
    'google' => 'Google',
    'microsoft' => 'Microsoft 365',
    'custom' => 'Danh bạ cơ quan',
    'file' => 'Tệp nhập',
    _ => 'Thiết bị',
  };

  Future<List<AppContact>> rememberCreated(
    DomainSession session,
    String source,
    AppContact contact, {
    bool byFirstName = true,
  }) async {
    final snapshots = await _db.readSourceSnapshots();
    final key = _sourceKeys(session)[source]!;
    final List<AppContact> merged;
    if (snapshots == null) {
      final current = await _db.getAllContacts();
      merged = await _mergeAsync({
        'legacy': [...current, contact],
      }, byFirstName: byFirstName);
    } else {
      (snapshots[key] ??= []).add(contact);
      merged = await _mergeAsync(snapshots, byFirstName: byFirstName);
    }
    await _db.replaceAllContacts(
      merged,
      snapshots: snapshots,
      local: source == 'local' ? contact : null,
    );
    return merged;
  }

  Future<ContactSyncResult> syncAll(
    DomainSession session, {
    bool byFirstName = true,
  }) async {
    final keys = _sourceKeys(session);
    final old = await _db.readSourceSnapshots();
    final inputs = <String, Future<List<AppContact>> Function()>{
      'device': _deviceDs.fetchDeviceContacts,
      'local': _db.localContacts,
      'file': _fileImportDs.loadImportedContacts,
      if (session.isGoogleSignedIn)
        'google': () async {
          if (session.googleDemoMode) {
            return DemoContactsDataSource.googleWorkspaceDemo();
          }
          final token = session.googleAccessToken;
          if (token == null) throw StateError('Google session unavailable');
          return _fetchGoogleWithAutoRefresh(
            token,
            accountEmail: session.googleEmail,
            previousContacts: old?[keys['google']!],
          );
        },
      if (session.isMicrosoftSignedIn)
        'microsoft': () async {
          if (session.microsoftDemoMode) {
            return DemoContactsDataSource.microsoft365Demo();
          }
          final token = session.microsoftAccessToken;
          if (token == null) throw StateError('Microsoft session unavailable');
          return _fetchMicrosoftWithAutoRefresh(
            token,
            accountEmail: session.microsoftEmail,
            previousContacts: old?[keys['microsoft']!],
          );
        },
      if (session.isCustomDomainSignedIn)
        'custom': () async {
          final token = session.customDomainAccessToken;
          if (token == null) throw StateError('Domain session unavailable');
          return _fetchCustomDomainWithAutoRefresh(token);
        },
    };
    final failed = <String>[];
    final batches = <String, CursorBatch>{};
    final next = <String, List<AppContact>>{};
    final fetched = await Future.wait(
      inputs.entries.map((entry) async {
        try {
          if (entry.key != 'google' && entry.key != 'microsoft') {
            return (entry.key, await entry.value());
          }
          final batch = CursorBatch();
          final rows = await batch.collect(entry.value);
          batches[entry.key] = batch;
          return (entry.key, rows);
        } catch (_) {
          return (entry.key, null);
        }
      }),
    );
    for (final (source, rows) in fetched) {
      final key = keys[source]!;
      if (rows != null) {
        next[key] = rows;
      } else {
        failed.add(_sourceLabel(source));
        final previousRows = old?[key];
        if (previousRows != null) next[key] = previousRows;
      }
    }
    // On upgrade the old merged rows cannot be assigned to accounts safely.
    // Preserve them until the first completely successful baseline.
    if (old == null && failed.isNotEmpty) {
      return ContactSyncResult(await _db.getAllContacts(), failed);
    }
    final contacts = await _mergeAsync(next, byFirstName: byFirstName);
    await _db.replaceAllContacts(contacts, snapshots: next);
    for (final batch in batches.values) {
      await batch.commit();
    }
    return ContactSyncResult(contacts, failed);
  }

  Future<List<AppContact>> _fetchGoogleWithAutoRefresh(
    String token, {
    String? accountEmail,
    List<AppContact>? previousContacts,
  }) async {
    try {
      return await _googleDs.fetchAllGoogleContacts(
        token,
        accountEmail: accountEmail,
        previousContacts: previousContacts,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode != 401) rethrow;
      final refreshed = await OAuthService.instance
          .refreshGoogleTokenIfNeeded();
      if (refreshed != null && refreshed.isNotEmpty) {
        return _googleDs.fetchAllGoogleContacts(
          refreshed,
          accountEmail: accountEmail,
          previousContacts: previousContacts,
        );
      }
      rethrow;
    }
  }

  Future<List<AppContact>> _fetchMicrosoftWithAutoRefresh(
    String token, {
    String? accountEmail,
    List<AppContact>? previousContacts,
  }) async {
    try {
      return await _microsoftDs.fetchAllMicrosoftContacts(
        token,
        accountEmail: accountEmail,
        previousContacts: previousContacts,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode != 401) rethrow;
      final refreshed = await OAuthService.instance
          .refreshMicrosoftTokenIfNeeded();
      if (refreshed != null && refreshed.isNotEmpty) {
        return _microsoftDs.fetchAllMicrosoftContacts(
          refreshed,
          accountEmail: accountEmail,
          previousContacts: previousContacts,
        );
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
    } on DioException catch (e) {
      if (e.response?.statusCode != 401) rethrow;
      final refreshed = await OAuthService.instance
          .refreshCustomDomainTokenIfNeeded();
      if (refreshed != null && refreshed.isNotEmpty) {
        return _customDomainDs.fetchContacts(
          apiUrl: config.customContactsApiUrl,
          accessToken: refreshed,
        );
      }
      rethrow;
    }
  }

  static List<AppContact> sortContacts(
    Iterable<AppContact> items, {
    bool byFirstName = true,
  }) {
    final sorted = List<AppContact>.from(items);
    for (final c in sorted) {
      c.prepareForList();
    }
    sorted.sort(
      (a, b) => a
          .sortKeyFor(byFirstName: byFirstName)
          .compareTo(b.sortKeyFor(byFirstName: byFirstName)),
    );
    return sorted;
  }

  /// Pure function executed inside a background Isolate.
  static List<AppContact> mergeAndSortContacts(
    List<AppContact> allRaw, {
    bool byFirstName = false,
  }) {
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
          profiles: {...existing.profiles, ...item.profiles}.toList(),
          sources: {...existing.sources, ...item.sources}.toList(),
          notes: _mergeNotes(existing.notes, item.notes),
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

    return sortContacts(merged, byFirstName: byFirstName);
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

  static bool _isBoilerplateNote(String n) {
    final t = n.trim();
    return t.isEmpty ||
        t.startsWith('Tự động đồng bộ từ ') ||
        t.startsWith('Đồng bộ từ ') ||
        t.startsWith('Đọc từ danh bạ ') ||
        t.startsWith('Danh bạ toàn cơ quan ') ||
        t.startsWith('Đồng nghiệp liên hệ ') ||
        t.startsWith('Danh bạ Outlook ');
  }

  static String? _mergeNotes(String? a, String? b) {
    final aReal = (a != null && !_isBoilerplateNote(a)) ? a.trim() : '';
    final bReal = (b != null && !_isBoilerplateNote(b)) ? b.trim() : '';
    if (aReal.isEmpty && bReal.isEmpty) return a ?? b;
    if (aReal.isEmpty) return bReal;
    if (bReal.isEmpty || aReal == bReal) return aReal;
    final lines = <String>[
      ...aReal.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty),
    ];
    for (final line in bReal.split('\n').map((l) => l.trim())) {
      if (line.isNotEmpty && !lines.contains(line)) lines.add(line);
    }
    return lines.join('\n');
  }
}
