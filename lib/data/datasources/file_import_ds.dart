import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:xml/xml.dart';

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

/// Imports corporate/personal contacts from Google Contacts CSV (.csv),
/// Excel (.xlsx), or vCard (.vcf) files on both Mobile and PC.
class FileImportDataSource {
  static const String sampleCsvFileName = 'AppContact_Mau_Upload.csv';

  static String buildSampleCsvContent() {
    return '\uFEFF${[
      'Họ và tên,Biệt danh,Số điện thoại 1 (Di động),Số điện thoại 2 (Cơ quan),Email 1,Email 2,Công ty / Cơ quan,Phòng ban,Chức vụ,Địa chỉ,Ngày sinh,Mã NV / Custom,Nhãn (Labels),Ghi chú',
      'Nguyễn Minh Quân,quan.nm,0912345678,02438221100,quan.nm@seabank.com.vn,,SeABank,Khối CNTT,Trưởng phòng,"198 Trần Quang Khải, Hà Nội",1988-05-12,SB01234,SeABank All ::: Khối CNTT,Liên hệ giờ hành chính',
      'Trần Thu Hà,ha.tt,0987654321,,ha.tt@partner.vn,thuhafpt@gmail.com,FPT Software,Dự án Bank,Quản lý dự án,"Khu CNC Hòa Lạc, Hà Nội",1990-10-20,FPT8899,Đối tác,Đầu mối tích hợp hệ thống',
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

  /// Picks and parses a `.csv`, `.xlsx`, or `.vcf` file on both Mobile and PC.
  Future<List<AppContact>> pickContactsFromFile() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: 'Chọn file danh bạ (.csv, .xlsx hoặc .vcf)',
      type: FileType.custom,
      allowedExtensions: const ['csv', 'xlsx', 'vcf'],
    );
    if (picked.isEmpty) return [];

    final file = picked.first;
    final path = file.path;
    if (path == null || path.isEmpty) return [];

    final lower = path.toLowerCase();
    List<AppContact> parsed;
    if (lower.endsWith('.xlsx')) {
      final bytes = await File(path).readAsBytes();
      parsed = parseXlsxBytes(bytes);
    } else {
      final rawBytes = await File(path).readAsBytes();
      final content = utf8.decode(rawBytes, allowMalformed: true);
      if (content.trim().isEmpty) return [];
      parsed = parseContactsContent(content);
    }

    if (parsed.isEmpty) {
      throw Exception(
        'Không tìm thấy liên hệ hợp lệ trong file (hỗ trợ Google .csv, Excel .xlsx và .vcf vCard).',
      );
    }
    return parsed;
  }

  /// Exports the 14-column UTF-8 BOM sample CSV template on both Mobile and PC.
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
        text: 'File mẫu Upload danh bạ AppContact (chuẩn Google & Excel UTF-8)',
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
      'Ghi chú / Thông tin bổ sung',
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

  /// Parses an Excel `.xlsx` file (first worksheet) into AppContact records.
  static List<AppContact> parseXlsxBytes(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final sharedStrings = <String>[];

    final ssFile = archive.findFile('xl/sharedStrings.xml');
    if (ssFile != null) {
      final ssXml = XmlDocument.parse(utf8.decode(ssFile.content as List<int>));
      for (final si in ssXml.findAllElements('si')) {
        final buf = StringBuffer();
        for (final t in si.findAllElements('t')) {
          buf.write(t.innerText);
        }
        sharedStrings.add(buf.toString());
      }
    }

    final sheetFile = archive.findFile('xl/worksheets/sheet1.xml');
    if (sheetFile == null) return [];
    final sheetXml = XmlDocument.parse(
      utf8.decode(sheetFile.content as List<int>),
    );

    int colRefToIndex(String ref) {
      var col = 0;
      for (final code in ref.codeUnits) {
        if (code >= 65 && code <= 90) {
          col = col * 26 + (code - 64);
        } else {
          break;
        }
      }
      return col > 0 ? col - 1 : 0;
    }

    final table = <List<String>>[];
    for (final rowEl in sheetXml.findAllElements('row')) {
      final rowMap = <int, String>{};
      var maxCol = -1;
      for (final c in rowEl.findElements('c')) {
        final ref = c.getAttribute('r') ?? '';
        final colIdx = ref.isNotEmpty ? colRefToIndex(ref) : maxCol + 1;
        if (colIdx > maxCol) maxCol = colIdx;

        final type = c.getAttribute('t');
        String val = '';
        if (type == 'inlineStr') {
          val = c.findAllElements('t').map((e) => e.innerText).join();
        } else {
          final vEl = c.getElement('v');
          if (vEl != null) {
            final raw = vEl.innerText;
            if (type == 's') {
              final idx = int.tryParse(raw) ?? -1;
              if (idx >= 0 && idx < sharedStrings.length) {
                val = sharedStrings[idx];
              }
            } else {
              val = raw;
            }
          }
        }
        rowMap[colIdx] = val;
      }
      if (maxCol >= 0) {
        final rowList = List<String>.generate(
          maxCol + 1,
          (i) => rowMap[i] ?? '',
        );
        if (rowList.any((cell) => cell.trim().isNotEmpty)) {
          table.add(rowList);
        }
      }
    }

    return _parseTableRows(table);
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
    final table = _parseCsvTable(content.replaceFirst('\uFEFF', ''));
    return _parseTableRows(table);
  }

  /// Parses both Google Contacts Export/Template format (First/Middle/Last Name,
  /// Organization Name/Department/Title, Phone N - Value, E-mail N - Value,
  /// Address 1 - *, Birthday, Custom Field, Labels, Notes) AND Vietnamese CSV/XLSX.
  static List<AppContact> _parseTableRows(List<List<String>> table) {
    if (table.length < 2) return [];

    final headers = table.first
        .map((h) => AppContact.removeVietnameseDiacritics(h.trim()))
        .toList();

    int findExactOrContains(List<String> exact, [List<String> contains = const []]) {
      for (final e in exact) {
        final idx = headers.indexWhere((h) => h == e);
        if (idx >= 0) return idx;
      }
      for (final c in contains) {
        final idx = headers.indexWhere((h) => h.contains(c));
        if (idx >= 0) return idx;
      }
      return -1;
    }

    List<int> findValueCols(List<String> candidates) => [
          for (var i = 0; i < headers.length; i++)
            if (candidates.any(headers[i].contains) &&
                !headers[i].contains('label') &&
                !headers[i].contains('type'))
              i,
        ];

    // Name columns (explicitly avoid Phonetic/Organization/File As collisions)
    final fullNameIdx = findExactOrContains(
      ['ho va ten', 'ho ten', 'full name', 'display name', 'name'],
      ['ho va ten', 'ho ten', 'display name', 'full name'],
    );
    final prefixIdx = findExactOrContains(['name prefix']);
    final firstNameIdx = findExactOrContains(['first name']);
    final middleNameIdx = findExactOrContains(['middle name']);
    final lastNameIdx = findExactOrContains(['last name']);
    final suffixIdx = findExactOrContains(['name suffix']);
    final nicknameIdx = findExactOrContains(['nickname', 'biet danh'], ['biet danh']);

    final phoneCols = findValueCols(['dien thoai', 'sdt', 'mobile', 'phone', 'so dt']);
    final emailCols = findValueCols(['e-mail', 'email', 'mail']);

    final companyIdx = findExactOrContains(
      ['organization name', 'cong ty', 'co quan', 'company'],
      ['cong ty', 'co quan', 'organization name'],
    );
    final deptIdx = findExactOrContains(
      ['organization department', 'phong ban', 'don vi', 'department', 'bo phan'],
      ['phong ban', 'don vi', 'organization department', 'department'],
    );
    final titleIdx = findExactOrContains(
      ['organization title', 'chuc vu', 'chuc danh', 'job title', 'title'],
      ['chuc vu', 'chuc danh', 'organization title', 'job title'],
    );

    final addrCols = [
      for (final colName in [
        'dia chi',
        'address 1 - formatted',
        'address 1 - street',
        'address 1 - extended address',
        'address 1 - city',
        'address 1 - region',
        'address 1 - country',
      ])
        headers.indexWhere((h) => h == colName || (colName == 'dia chi' && h.contains('dia chi'))),
    ].where((i) => i >= 0).toList();

    final birthdayIdx = findExactOrContains(['birthday', 'ngay sinh'], ['ngay sinh']);
    final customLabelIdx = findExactOrContains(['custom field 1 - label']);
    final customValIdx = findExactOrContains(
      ['custom field 1 - value', 'ma nv'],
      ['custom field 1 - value', 'ma nv'],
    );
    final labelsIdx = findExactOrContains(['labels', 'nhan'], ['labels', 'nhan (labels)']);
    final notesIdx = findExactOrContains(['notes', 'ghi chu', 'note'], ['ghi chu']);

    if (fullNameIdx < 0 &&
        firstNameIdx < 0 &&
        lastNameIdx < 0 &&
        phoneCols.isEmpty &&
        emailCols.isEmpty) {
      return [];
    }

    final now = DateTime.now();
    final results = <AppContact>[];

    for (var i = 1; i < table.length; i++) {
      final cols = table[i];
      String? pick(int idx) =>
          (idx >= 0 && idx < cols.length && cols[idx].trim().isNotEmpty)
              ? cols[idx].trim()
              : null;

      String? displayName = pick(fullNameIdx);
      if (displayName == null) {
        final nameParts = [
          ?pick(prefixIdx),
          ?pick(firstNameIdx),
          ?pick(middleNameIdx),
          ?pick(lastNameIdx),
          ?pick(suffixIdx),
        ];
        if (nameParts.isNotEmpty) {
          displayName = nameParts.join(' ');
        }
      }

      final phones = [for (final col in phoneCols) ?pick(col)];
      final emails = [
        for (final col in emailCols)
          if (pick(col) != null) pick(col)!,
      ];
      final phone = AppContact.sortPhones(phones).firstOrNull;
      final email = emails.firstOrNull;
      if (displayName == null && phone == null && email == null) continue;

      final company = pick(companyIdx);
      final dept = pick(deptIdx);
      final combinedOrg = [
        if (company != null) company,
        if (dept != null && dept != company) dept,
      ].join(' · ');

      final addrParts = <String>[
        for (final col in addrCols) ?pick(col),
      ];
      final address = addrParts.isNotEmpty ? addrParts.join(', ') : null;

      // Combine rich metadata into notes so nothing is lost on Google or Windows
      final noteLines = <String>[];
      final nickname = pick(nicknameIdx);
      if (nickname != null) noteLines.add('Biệt danh: $nickname');
      final birthday = pick(birthdayIdx);
      if (birthday != null) noteLines.add('Ngày sinh: $birthday');
      final customVal = pick(customValIdx);
      if (customVal != null) {
        final customLbl = pick(customLabelIdx) ?? 'Mã NV';
        noteLines.add('$customLbl: $customVal');
      }
      final labels = pick(labelsIdx);
      if (labels != null) {
        final cleanLabels = labels
            .split(':::')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty && !s.startsWith('*'))
            .join(', ');
        if (cleanLabels.isNotEmpty) noteLines.add('Nhóm: $cleanLabels');
      }
      final rawNote = pick(notesIdx);
      if (rawNote != null) noteLines.add(rawNote);

      results.add(
        AppContact(
          id: 'import_csv_${i}_${(email ?? phone ?? displayName).hashCode}',
          displayName: displayName ?? email ?? phone ?? 'Liên hệ',
          phones: phones,
          emails: emails,
          department: combinedOrg.isNotEmpty ? combinedOrg : null,
          jobTitle: pick(titleIdx),
          officeLocation: address,
          sources: const [ContactSource.microsoft365],
          notes: noteLines.isNotEmpty
              ? noteLines.join('\n')
              : 'Nhập từ file danh bạ CSV / Excel.',
          updatedAt: now,
        ),
      );
    }
    return results;
  }

  /// RFC-4180 compliant CSV parser supporting multi-line quoted cells & `""` escapes.
  static List<List<String>> _parseCsvTable(String content) {
    final rows = <List<String>>[];
    var currentRow = <String>[];
    final cell = StringBuffer();
    var inQuotes = false;

    // Auto-detect delimiter from first line if outside quotes (',' vs ';')
    final firstLineEnd = content.indexOf('\n');
    final headerSample =
        firstLineEnd >= 0 ? content.substring(0, firstLineEnd) : content;
    final delimiter =
        (','.allMatches(headerSample).length >= ';'.allMatches(headerSample).length)
            ? ','
            : ';';

    for (var i = 0; i < content.length; i++) {
      final ch = content[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < content.length && content[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == delimiter && !inQuotes) {
        currentRow.add(cell.toString());
        cell.clear();
      } else if ((ch == '\n' || ch == '\r') && !inQuotes) {
        if (ch == '\r' && i + 1 < content.length && content[i + 1] == '\n') {
          i++;
        }
        currentRow.add(cell.toString());
        cell.clear();
        if (currentRow.any((c) => c.trim().isNotEmpty)) {
          rows.add(currentRow);
        }
        currentRow = <String>[];
      } else {
        cell.write(ch);
      }
    }

    if (cell.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(cell.toString());
      if (currentRow.any((c) => c.trim().isNotEmpty)) {
        rows.add(currentRow);
      }
    }
    return rows;
  }
}
