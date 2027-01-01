import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_contacts/flutter_contacts.dart';

import '../../domain/models/contact_model.dart';
import 'android_accounts_ds.dart';

/// Reads native device contacts on Android, iOS, and macOS (including synced iCloud contacts).
class DeviceContactsDataSource {
  Future<List<AppContact>> fetchDeviceContacts() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) {
      return [];
    }

    try {
      final status = await FlutterContacts.permissions.request(
        PermissionType.read,
      );
      if (status != PermissionStatus.granted &&
          status != PermissionStatus.limited) {
        return [];
      }

      // Android: read contacts grouped by their system account
      // (Google / Exchange / Office 365 / Outlook) — like Google Contacts.
      if (AndroidAccountsBridge.isSupported) {
        final synced = await AndroidAccountsBridge.instance.getSyncedContacts();
        if (synced != null) return synced;
      }

      final raw = await FlutterContacts.getAll(
        properties: {
          ContactProperty.name,
          ContactProperty.phone,
          ContactProperty.email,
          ContactProperty.organization,
        },
      );

      final now = DateTime.now();
      return raw.map((c) {
        final phones =
            AppContact.sortPhones(c.phones.map((e) => e.number));
        final emails =
            AppContact.uniqueEmails(c.emails.map((e) => e.address));
        final org = c.organizations.isNotEmpty ? c.organizations.first : null;
        final name = (c.displayName ?? '').trim();

        return AppContact(
          id: 'device_${c.id ?? name.hashCode}',
          displayName: name.isEmpty ? (phones.firstOrNull ?? emails.firstOrNull ?? 'Không tên') : name,
          phones: phones,
          emails: emails,
          department: org?.departmentName,
          jobTitle: org?.jobTitle ?? org?.name,
          sources: const [ContactSource.device],
          notes: 'Đọc từ danh bạ thiết bị / iCloud.',
          updatedAt: now,
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }
}
