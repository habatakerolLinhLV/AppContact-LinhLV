import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import '../../domain/models/contact_model.dart';

/// A system account registered on the phone (Settings → Accounts).
class DeviceAccount {
  const DeviceAccount({
    required this.name,
    required this.type,
    required this.contactCount,
  });

  final String name;
  final String type;
  final int contactCount;

  AccountKind get kind => AndroidAccountsBridge.kindOf(type);

  Map<String, String> toSyncArg() => {'name': name, 'type': type};
}

enum AccountKind { google, microsoft, other }

/// Native bridge to Android `AccountManager` + `ContactsContract.RawContacts`.
///
/// This is exactly how Google Contacts / Samsung Contacts work: the user signs in
/// ONCE on the system "Add account" screen (password + 2FA handled by Google /
/// Microsoft themselves), Android syncs the contacts, and AppContact reads them
/// grouped by account. No OAuth Client ID and no Azure/Google Cloud registration
/// are needed, and corporate Conditional Access policies are respected.
class AndroidAccountsBridge {
  AndroidAccountsBridge._();
  static final AndroidAccountsBridge instance = AndroidAccountsBridge._();

  static const MethodChannel _channel = MethodChannel('app_contact/accounts');

  static bool get isSupported => !kIsWeb && Platform.isAndroid;

  static const googleAccountType = 'com.google';
  static const outlookPackage = 'com.microsoft.office.outlook';

  static AccountKind kindOf(String? type) {
    final t = (type ?? '').toLowerCase();
    if (t.isEmpty) return AccountKind.other;
    if (t.contains('exchange') ||
        t.contains('outlook') ||
        t.contains('microsoft') ||
        t.contains('office365') ||
        t.contains('office')) {
      return AccountKind.microsoft;
    }
    if (t == googleAccountType) return AccountKind.google;
    return AccountKind.other;
  }

  static String sourceFor(String? type, String? accountName) {
    switch (kindOf(type)) {
      case AccountKind.google:
        final n = (accountName ?? '').toLowerCase();
        final personal =
            n.endsWith('@gmail.com') || n.endsWith('@googlemail.com');
        return personal
            ? ContactSource.googlePersonal
            : ContactSource.googleWorkspace;
      case AccountKind.microsoft:
        return ContactSource.microsoft365;
      case AccountKind.other:
        return ContactSource.device;
    }
  }

  void setOnContactsChanged(VoidCallback? callback) {
    if (!isSupported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'contactsChanged') callback?.call();
      return null;
    });
  }

  Future<List<DeviceAccount>> getAccounts() async {
    if (!isSupported) return const [];
    try {
      final raw = await _channel.invokeListMethod<dynamic>('getAccounts') ?? [];
      final result = <DeviceAccount>[];
      for (final item in raw) {
        final m = Map<String, dynamic>.from(item as Map);
        final name = (m['name'] as String?)?.trim() ?? '';
        final type = (m['type'] as String?)?.trim() ?? '';
        if (name.isEmpty || type.isEmpty) continue;
        result.add(
          DeviceAccount(
            name: name,
            type: type,
            contactCount: (m['count'] as num?)?.toInt() ?? 0,
          ),
        );
      }
      return result;
    } catch (_) {
      return const [];
    }
  }

  /// Returns null when the native query failed (caller falls back).
  Future<List<AppContact>?> getSyncedContacts() async {
    if (!isSupported) return null;
    try {
      final raw =
          await _channel.invokeListMethod<dynamic>('getSyncedContacts') ?? [];
      final now = DateTime.now();
      final contacts = <AppContact>[];
      for (final item in raw) {
        final m = Map<String, dynamic>.from(item as Map);
        final accountName = m['accountName'] as String?;
        final accountType = m['accountType'] as String?;
        final phones = AppContact.sortPhones(_cleanList(m['phones']));
        final emails = AppContact.uniqueEmails(_cleanList(m['emails']));
        final company = _clean(m['company']);
        final title = _clean(m['title']);
        final dept = _clean(m['department']);
        final address = _clean(m['address']);
        final note = _clean(m['note']);
        final birthday = _clean(m['birthday']);
        final nickname = _clean(m['nickname']);
        final labels = _cleanList(m['labels']).toSet().toList();
        if (phones.isEmpty &&
            emails.isEmpty &&
            company == null &&
            title == null &&
            dept == null) {
          continue;
        }
        final name = _clean(m['name']) ??
            phones.firstOrNull ??
            emails.firstOrNull;
        if (name == null) continue;

        final noteLines = <String>[
          if (nickname != null) 'Biệt danh: $nickname',
          if (birthday != null) 'Ngày sinh: $birthday',
          if (labels.isNotEmpty) 'Nhóm: ${labels.join(', ')}',
          ?note,
        ];

        final source = sourceFor(accountType, accountName);
        contacts.add(
          AppContact(
            id: 'sys_${m['rawId']}',
            profiles: AppContact.knownProfiles(_cleanList(m['profiles'])),
            displayName: name,
            phones: phones,
            emails: emails,
            department: dept ?? (source == ContactSource.device ? null : company),
            jobTitle: title ?? (source == ContactSource.device ? company : null),
            officeLocation: address,
            sources: [source],
            notes: noteLines.isNotEmpty
                ? noteLines.join('\n')
                : ((accountName != null && accountName.contains('@'))
                      ? 'Đồng bộ từ tài khoản $accountName trên máy.'
                      : 'Đọc từ danh bạ thiết bị.'),
            updatedAt: now,
          ),
        );
      }
      return contacts;
    } catch (_) {
      return null;
    }
  }

  Future<List<String>> getAuthenticatorTypes() async {
    if (!isSupported) return const [];
    try {
      return await _channel.invokeListMethod<String>('getAuthenticatorTypes') ??
          const [];
    } catch (_) {
      return const [];
    }
  }

  Future<bool> openAddAccount([List<String> types = const []]) async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'openAddAccount',
            {'types': types},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openSyncSettings() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('openSyncSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<int> requestSync(List<DeviceAccount> accounts) async {
    if (!isSupported || accounts.isEmpty) return 0;
    try {
      return await _channel.invokeMethod<int>('requestSync', {
            'accounts': accounts.map((a) => a.toSyncArg()).toList(),
          }) ??
          0;
    } catch (_) {
      return 0;
    }
  }

  Future<bool> isPackageInstalled(String pkg) async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'isPackageInstalled',
            {'package': pkg},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> launchPackage(String pkg) async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'launchPackage',
            {'package': pkg},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<String?> insertSystemContact({
    required String accountName,
    required String accountType,
    required String name,
    required String phone,
    String email = '',
  }) async {
    if (!isSupported) return null;
    try {
      return await _channel.invokeMethod<String>('insertSystemContact', {
        'accountName': accountName,
        'accountType': accountType,
        'name': name,
        'phone': phone,
        'email': email,
      });
    } catch (_) {
      return null;
    }
  }

  /// Updates a synced system contact and triggers immediate cloud sync.
  /// Returns the synced account name (or `""` if local-only), or `null` on failure.
  Future<String?> updateSystemContact({
    required int rawId,
    required String name,
    required List<String> phones,
    required List<String> emails,
    String title = '',
    String department = '',
  }) async {
    if (!isSupported) return null;
    try {
      return await _channel.invokeMethod<String>('updateSystemContact', {
        'rawId': rawId,
        'name': name,
        'phones': phones,
        'emails': emails,
        'title': title,
        'department': department,
      });
    } catch (_) {
      return null;
    }
  }

  static List<String> _cleanList(dynamic v) =>
      v is List ? v.whereType<String>().toList() : const [];

  static String? _clean(dynamic v) {
    if (v is! String) return null;
    final t = v.trim();
    return t.isEmpty ? null : t;
  }
}
