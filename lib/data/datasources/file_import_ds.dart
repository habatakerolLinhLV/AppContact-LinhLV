import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/models/contact_model.dart';

/// Imports corporate/personal contacts from standard vCard (.vcf) or CSV (.csv)
/// files (exported from Microsoft Outlook, Excel, Google Contacts, or iCloud).
/// Ideal when an organization enforces strict Conditional Access (e.g. Error 53003).
class FileImportDataSource {
  static const _channel = MethodChannel('app_contact/updater');

  Future<File> _storageFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, 'imported_contacts_v1.json'));
  }

  Future<List<AppContact>> loadImportedContacts() async {
    if (kIsWeb) return [];
    final file = await _storageFile();
    if (!await file.exists()) return [];
    final raw = await file.readAsString();
    final decoded = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    return decoded.map(AppContact.fromMap).toList();
  }

  Future<int> pickAndImportFile() async {
    if (kIsWeb || !Platform.isAndroid) {
      throw Exception('Tính năng chọn file trực tiếp hiện hỗ trợ trên Android.');
    }
    final content = await _channel.invokeMethod<String>('pickContactFile');
    if (content == null || content.trim().isEmpty) return 0;

    final parsed = parseContactsContent(content);
    if (parsed.isEmpty) {
      throw Exception(
        'Không tìm thấy liên hệ hợp lệ trong file (hỗ trợ .vcf vCard và .csv Outlook/Excel).',
      );
    }

    final existing = await loadImportedContacts();
    final combined = [...existing, ...parsed];
    final file = await _storageFile();
    await file.writeAsString(
      jsonEncode(combined.map((c) => c.toMap()).toList()),
    );
    return parsed.length;
  }

  Future<void> clearImportedContacts() async {
    if (kIsWeb) return;
    final file = await _storageFile();
    if (await file.exists()) {
      await file.delete();
    }
  }

  /// Auto-detects vCard (.vcf) vs CSV (.csv) and parses into AppContact records.
  static List<AppContact> parseContactsContent(String content) {
    final trimmed = content.trimLeft();
    if (trimmed.toUpperCase().contains('BEGIN:VCARD')) {
      return parseVCard(content);
    }
    return parseCsv(content);
  }

  static List<AppContact> parseVCard(String content) {
    final results = <AppContact>[];
    final now = DateTime.now();
    final blocks = content.split(RegExp(r'END:VCARD', caseSensitive: false));

    for (var idx = 0; idx < blocks.length; idx++) {
      final block = blocks[idx];
      if (!block.toUpperCase().contains('BEGIN:VCARD')) continue;

      String? name;
      final phones = <String>[];
      final emails = <String>[];
      final profiles=<String>[];
      String? department;
      String? title;

      final lines = block.split(RegExp(r'\r?\n'));
      for (final line in lines) {
        final colon = line.indexOf(':');
        if (colon <= 0) continue;
        final key = line.substring(0, colon).toUpperCase();
        final value = line.substring(colon + 1).trim();
        if (value.isEmpty) continue;

        if(key=='URL'||key.startsWith('URL;')){
          profiles.add(value);
        } else if (key == 'FN' || key.startsWith('FN;')) {
          name ??= value;
        } else if (key == 'TEL' || key.startsWith('TEL;')) {
          phones.add(value);
        } else if (key == 'EMAIL' || key.startsWith('EMAIL;')) {
          emails.add(value);
        } else if ((key == 'ORG' || key.startsWith('ORG;')) &&
            department == null) {
          department = value.replaceAll(';', ' · ').trim();
        } else if ((key == 'TITLE' || key.startsWith('TITLE;')) &&
            title == null) {
          title = value;
        }
      }

      final phone = AppContact.sortPhones(phones).firstOrNull;
      final email = emails.firstOrNull;
      if (name != null || phone != null || email != null) {
        results.add(
          AppContact(
            id: 'import_vcf_${idx}_${(email ?? phone ?? name).hashCode}',
            displayName: name ?? email ?? phone ?? 'Liên hệ',
            profiles:AppContact.knownProfiles(profiles),
            phones: phones,
            emails: emails,
            department: department,
            jobTitle: title,
            sources: const [ContactSource.microsoft365],
            notes: 'Nhập từ file danh bạ vCard (.vcf).',
            updatedAt: now,
          ),
        );
      }
    }
    return results;
  }

  static List<AppContact> parseCsv(String content) {
    final lines = content
        .replaceFirst('\uFEFF', '')
        .split(RegExp(r'\r?\n'))
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (lines.length < 2) return [];

    final headers = _splitCsvLine(lines.first)
        .map((h) => AppContact.removeVietnameseDiacritics(h.trim()))
        .toList();

    int findCol(List<String> candidates) {
      for (final cand in candidates) {
        final idx = headers.indexWhere((h) => h.contains(cand));
        if (idx >= 0) return idx;
      }
      return -1;
    }

    final nameIdx = findCol(['ho ten', 'ho va ten', 'display name', 'full name', 'name', 'ten']);
    List<int> findCols(List<String> candidates) => [
          for (var i = 0; i < headers.length; i++)
            if (candidates.any(headers[i].contains) &&
                !headers[i].contains('type') &&
                !headers[i].contains('label'))
              i,
        ];

    final phoneCols =
        findCols(['dien thoai', 'sdt', 'mobile', 'phone', 'so dt']);
    final emailCols = findCols(['email', 'e-mail', 'mail']);
    final deptIdx = findCol(['phong ban', 'don vi', 'department', 'org', 'bo phan']);
    final titleIdx = findCol(['chuc vu', 'chuc danh', 'job title', 'title']);

    if (nameIdx < 0 && phoneCols.isEmpty && emailCols.isEmpty) return [];

    final now = DateTime.now();
    final results = <AppContact>[];

    for (var i = 1; i < lines.length; i++) {
      final cols = _splitCsvLine(lines[i]);
      String? pick(int idx) =>
          (idx >= 0 && idx < cols.length && cols[idx].trim().isNotEmpty)
              ? cols[idx].trim()
              : null;

      final name = pick(nameIdx);
      final phones = [for (final i in phoneCols) ?pick(i)];
      final emails = [for (final i in emailCols) ?pick(i)];
      final phone = AppContact.sortPhones(phones).firstOrNull;
      final email = emails.firstOrNull;
      if (name == null && phone == null && email == null) continue;

      results.add(
        AppContact(
          id: 'import_csv_${i}_${(email ?? phone ?? name).hashCode}',
          displayName: name ?? email ?? phone ?? 'Liên hệ',
          phones: phones,
          emails: emails,
          department: pick(deptIdx),
          jobTitle: pick(titleIdx),
          sources: const [ContactSource.microsoft365],
          notes: 'Nhập từ file danh bạ CSV / Excel.',
          updatedAt: now,
        ),
      );
    }
    return results;
  }

  static List<String> _splitCsvLine(String line) {
    final result = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        inQuotes = !inQuotes;
      } else if ((ch == ',' || ch == ';') && !inQuotes) {
        result.add(buf.toString());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    result.add(buf.toString());
    return result;
  }
}
