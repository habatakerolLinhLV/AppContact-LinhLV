import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/models/contact_model.dart';

class DuplicateUploadItem {
  const DuplicateUploadItem({required this.contact, required this.reason});
  final AppContact contact;
  final String reason;
}

class UpdateUploadItem {
  const UpdateUploadItem({
    required this.existing,
    required this.mergedContact,
    required this.changes,
  });
  final AppContact existing;
  final AppContact mergedContact;
  final List<String> changes;
}

class UploadDedupeResult {
  const UploadDedupeResult({
    required this.newContacts,
    this.toUpdate = const [],
    required this.duplicates,
  });
  final List<AppContact> newContacts;
  final List<UpdateUploadItem> toUpdate;
  final List<DuplicateUploadItem> duplicates;
  int get total => newContacts.length + toUpdate.length + duplicates.length;
}

/// Imports corporate/personal contacts from standard vCard (.vcf) or CSV (.csv)
/// files (exported from Microsoft Outlook, Excel, Google Contacts, or iCloud)
/// on both Mobile (Android/iOS) and PC (Windows/macOS/Linux).
class FileImportDataSource {
  static const String sampleCsvFileName = 'AppContact_Mau_Upload.csv';

  static String buildSampleCsvContent() {
    return '\uFEFF${[
      'Họ và tên,Số điện thoại 1 (Di động),Số điện thoại 2 (Cơ quan),Email 1,Email 2,Công ty / Cơ quan,Phòng ban,Chức vụ,Địa chỉ,Ghi chú',
      'Nguyễn Minh Quân,0912345678,02438221100,quan.nm@seabank.com.vn,,SeABank,Khối CNTT,Trưởng phòng,"198 Trần Quang Khải, Hà Nội",Liên hệ giờ hành chính',
      'Trần Thu Hà,0987654321,,ha.tt@partner.vn,thuhafpt@gmail.com,FPT Software,Dự án Bank,Quản lý dự án,"Khu CNC Hòa Lạc, Hà Nội",Đối tác triển khai',
    ].join('\n')}';
  }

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

  Future<void> saveImportedContacts(List<AppContact> contacts) async {
    if (kIsWeb) return;
    final existing = await loadImportedContacts();
    final combined = [...existing, ...contacts];
    final file = await _storageFile();
    await file.writeAsString(
      jsonEncode(combined.map((c) => c.toMap()).toList()),
    );
  }

  /// Picks and parses a `.csv` or `.vcf` file on both Mobile and PC.
  Future<List<AppContact>> pickContactsFromFile() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: 'Chọn file danh bạ (.csv hoặc .vcf)',
      type: FileType.custom,
      allowedExtensions: const ['csv', 'vcf'],
    );
    if (picked.isEmpty) return [];

    final file = picked.first;
    String content = '';
    if (file.path != null) {
      content = await File(file.path!).readAsString();
    }
    if (content.trim().isEmpty) return [];

    final parsed = parseContactsContent(content);
    if (parsed.isEmpty) {
      throw Exception(
        'Không tìm thấy liên hệ hợp lệ trong file (hỗ trợ .csv UTF-8 và .vcf vCard).',
      );
    }
    return parsed;
  }

  /// Exports the 10-column UTF-8 BOM sample CSV template on both Mobile and PC.
  /// Returns a status message describing where the file was saved/shared.
  Future<String> exportSampleCsv() async {
    final bytes = utf8.encode(buildSampleCsvContent());
    if (!kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      final savedUri = await FilePicker.saveFile(
        dialogTitle: 'Lưu file mẫu Upload danh bạ',
        fileName: sampleCsvFileName,
        type: FileType.custom,
        allowedExtensions: const ['csv'],
        bytes: bytes,
      );
      if (savedUri == null) {
        return 'Đã hủy lưu file mẫu.';
      }
      final outFile = File.fromUri(savedUri);
      if (!await outFile.exists()) {
        await outFile.writeAsBytes(bytes);
      }
      return 'Đã lưu file mẫu tại: ${outFile.path}';
    }

    final dir = await getTemporaryDirectory();
    final outFile = File(p.join(dir.path, sampleCsvFileName));
    await outFile.writeAsBytes(bytes);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(outFile.path, mimeType: 'text/csv')],
        text: 'File mẫu Upload danh bạ AppContact (10 trường chuẩn Excel UTF-8)',
      ),
    );
    return 'Đã tạo file mẫu $sampleCsvFileName';
  }

  Future<int> pickAndImportFile() async {
    final parsed = await pickContactsFromFile();
    if (parsed.isEmpty) return 0;
    await saveImportedContacts(parsed);
    return parsed.length;
  }

  Future<void> clearImportedContacts() async {
    if (kIsWeb) return;
    final file = await _storageFile();
    if (await file.exists()) {
      await file.delete();
    }
  }

  /// Classifies uploaded contacts into 3 groups:
  /// - `newContacts`: brand-new contacts to create
  /// - `toUpdate`: existing contacts whose title, department, address, notes, or phones/emails changed
  /// - `duplicates`: identical contacts with no new changes
  static UploadDedupeResult deduplicateForUpload(
    List<AppContact> uploaded,
    List<AppContact> existing,
  ) {
    final byPhone = <String, AppContact>{};
    final byEmail = <String, AppContact>{};

    for (final c in existing) {
      for (final p in c.phones) {
        final norm = _phoneDedupeKey(p);
        if (norm.isNotEmpty) byPhone.putIfAbsent(norm, () => c);
      }
      for (final e in c.emails) {
        final norm = e.trim().toLowerCase();
        if (norm.isNotEmpty) byEmail.putIfAbsent(norm, () => c);
      }
    }

    final newContacts = <AppContact>[];
    final toUpdate = <UpdateUploadItem>[];
    final duplicates = <DuplicateUploadItem>[];

    for (final c in uploaded) {
      AppContact? match;
      String? matchReason;

      for (final p in c.phones) {
        final norm = _phoneDedupeKey(p);
        if (norm.isNotEmpty && byPhone.containsKey(norm)) {
          match = byPhone[norm];
          matchReason = 'Trùng SĐT ($p)';
          break;
        }
      }
      if (match == null) {
        for (final e in c.emails) {
          final norm = e.trim().toLowerCase();
          if (norm.isNotEmpty && byEmail.containsKey(norm)) {
            match = byEmail[norm];
            matchReason = 'Trùng Email ($e)';
            break;
          }
        }
      }

      if (match != null) {
        final diff = _computeFieldDiff(match, c);
        if (diff.changes.isNotEmpty) {
          toUpdate.add(
            UpdateUploadItem(
              existing: match,
              mergedContact: diff.merged,
              changes: diff.changes,
            ),
          );
        } else {
          duplicates.add(
            DuplicateUploadItem(
              contact: c,
              reason: '$matchReason · Không có thay đổi',
            ),
          );
        }
      } else {
        newContacts.add(c);
        for (final p in c.phones) {
          final norm = _phoneDedupeKey(p);
          if (norm.isNotEmpty) byPhone[norm] = c;
        }
        for (final e in c.emails) {
          final norm = e.trim().toLowerCase();
          if (norm.isNotEmpty) byEmail[norm] = c;
        }
      }
    }

    return UploadDedupeResult(
      newContacts: newContacts,
      toUpdate: toUpdate,
      duplicates: duplicates,
    );
  }

  static ({AppContact merged, List<String> changes}) _computeFieldDiff(
    AppContact existing,
    AppContact uploaded,
  ) {
    final changes = <String>[];

    // Phones: add any new normalized phones
    final existingPhoneKeys = existing.phones.map(_phoneDedupeKey).toSet();
    final mergedPhones = [...existing.phones];
    for (final p in uploaded.phones) {
      final k = _phoneDedupeKey(p);
      if (k.isNotEmpty && !existingPhoneKeys.contains(k)) {
        mergedPhones.add(p);
        existingPhoneKeys.add(k);
        changes.add('Thêm SĐT: $p');
      }
    }

    // Emails: add any new emails
    final existingEmailKeys =
        existing.emails.map((e) => e.trim().toLowerCase()).toSet();
    final mergedEmails = [...existing.emails];
    for (final e in uploaded.emails) {
      final k = e.trim().toLowerCase();
      if (k.isNotEmpty && !existingEmailKeys.contains(k)) {
        mergedEmails.add(e.trim());
        existingEmailKeys.add(k);
        changes.add('Thêm Email: ${e.trim()}');
      }
    }

    String pickField(
      String label,
      String? oldVal,
      String? newVal, {
      bool ignoreDefaultImportNote = false,
    }) {
      final n = newVal?.trim() ?? '';
      final o = oldVal?.trim() ?? '';
      if (n.isEmpty) return o;
      if (ignoreDefaultImportNote &&
          (n == 'Nhập từ file danh bạ CSV / Excel.' ||
              n == 'Nhập từ file danh bạ vCard (.vcf).')) {
        return o;
      }
      if (n != o) {
        changes.add(o.isEmpty ? '$label: $n' : '$label: $o → $n');
        return n;
      }
      return o;
    }

    final newName = (uploaded.displayName.trim().isNotEmpty &&
            uploaded.displayName.trim() != 'Liên hệ' &&
            uploaded.displayName.trim() != existing.displayName.trim())
        ? () {
            changes.add(
              'Họ tên: ${existing.displayName} → ${uploaded.displayName.trim()}',
            );
            return uploaded.displayName.trim();
          }()
        : existing.displayName;

    final newDept = pickField(
      'Công ty / Phòng ban',
      existing.department,
      uploaded.department,
    );
    final newTitle = pickField(
      'Chức vụ',
      existing.jobTitle,
      uploaded.jobTitle,
    );
    final newAddr = pickField(
      'Địa chỉ',
      existing.officeLocation,
      uploaded.officeLocation,
    );
    final newNotes = pickField(
      'Ghi chú',
      existing.notes,
      uploaded.notes,
      ignoreDefaultImportNote: true,
    );

    final merged = existing.copyWith(
      displayName: newName,
      phones: AppContact.sortPhones(mergedPhones),
      emails: AppContact.uniqueEmails(mergedEmails),
      department: newDept.isNotEmpty ? newDept : null,
      jobTitle: newTitle.isNotEmpty ? newTitle : null,
      officeLocation: newAddr.isNotEmpty ? newAddr : null,
      notes: newNotes.isNotEmpty ? newNotes : null,
    );

    return (merged: merged, changes: changes);
  }

  static String _phoneDedupeKey(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^\d]'), '');
    if (digits.isEmpty) return '';
    if (digits.startsWith('84') && digits.length >= 10) {
      return '0${digits.substring(2)}';
    }
    return digits;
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
      final profiles = <String>[];
      String? department;
      String? title;
      String? address;
      String? notes;

      final lines = block.split(RegExp(r'\r?\n'));
      for (final line in lines) {
        final colon = line.indexOf(':');
        if (colon <= 0) continue;
        final key = line.substring(0, colon).toUpperCase();
        final value = line.substring(colon + 1).trim();
        if (value.isEmpty) continue;

        if (key == 'URL' || key.startsWith('URL;')) {
          profiles.add(value);
        } else if (key == 'FN' || key.startsWith('FN;')) {
          name ??= value;
        } else if (key == 'TEL' || key.startsWith('TEL;')) {
          phones.add(value);
        } else if (key == 'EMAIL' || key.startsWith('EMAIL;')) {
          emails.add(value);
        } else if ((key == 'ORG' || key.startsWith('ORG;')) &&
            department == null) {
          department = value
              .split(';')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .join(' · ');
        } else if ((key == 'TITLE' || key.startsWith('TITLE;')) &&
            title == null) {
          title = value;
        } else if ((key == 'ADR' || key.startsWith('ADR;')) &&
            address == null) {
          address = value
              .split(';')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .join(', ');
        } else if ((key == 'NOTE' || key.startsWith('NOTE;')) &&
            notes == null) {
          notes = value;
        }
      }

      final phone = AppContact.sortPhones(phones).firstOrNull;
      final email = emails.firstOrNull;
      if (name != null || phone != null || email != null) {
        results.add(
          AppContact(
            id: 'import_vcf_${idx}_${(email ?? phone ?? name).hashCode}',
            displayName: name ?? email ?? phone ?? 'Liên hệ',
            profiles: AppContact.knownProfiles(profiles),
            phones: phones,
            emails: emails,
            department: department,
            jobTitle: title,
            officeLocation: address,
            sources: const [ContactSource.microsoft365],
            notes: notes ?? 'Nhập từ file danh bạ vCard (.vcf).',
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

    final nameIdx = findCol(
      ['ho va ten', 'ho ten', 'display name', 'full name', 'name', 'ten'],
    );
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
    final companyIdx = findCol(['cong ty', 'co quan', 'company', 'organization']);
    final deptIdx = findCol(['phong ban', 'don vi', 'department', 'bo phan', 'org']);
    final titleIdx = findCol(['chuc vu', 'chuc danh', 'job title', 'title']);
    final addrIdx = findCol(['dia chi', 'address', 'noi o', 'van phong']);
    final notesIdx = findCol(['ghi chu', 'notes', 'note', 'mo ta']);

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
      final phones = [for (final col in phoneCols) ?pick(col)];
      final emails = [for (final col in emailCols) ?pick(col)];
      final phone = AppContact.sortPhones(phones).firstOrNull;
      final email = emails.firstOrNull;
      if (name == null && phone == null && email == null) continue;

      final company = pick(companyIdx);
      final dept = pick(deptIdx);
      final combinedOrg = [
        if (company != null) company,
        if (dept != null && dept != company) dept,
      ].join(' · ');

      results.add(
        AppContact(
          id: 'import_csv_${i}_${(email ?? phone ?? name).hashCode}',
          displayName: name ?? email ?? phone ?? 'Liên hệ',
          phones: phones,
          emails: emails,
          department: combinedOrg.isNotEmpty ? combinedOrg : null,
          jobTitle: pick(titleIdx),
          officeLocation: pick(addrIdx),
          sources: const [ContactSource.microsoft365],
          notes: pick(notesIdx) ?? 'Nhập từ file danh bạ CSV / Excel.',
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

