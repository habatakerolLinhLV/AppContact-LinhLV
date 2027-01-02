import 'dart:convert';

import 'package:flutter/material.dart';

class ContactSource {
  static const String googleWorkspace = 'google_workspace';
  static const String googlePersonal = 'google_personal';
  static const String microsoft365 = 'microsoft_365';
  static const String device = 'device';

  static String label(String source) {
    switch (source) {
      case googleWorkspace:
        return 'Google Workspace';
      case googlePersonal:
        return 'Google Cá nhân';
      case microsoft365:
        return 'Microsoft 365';
      case device:
        return 'Thiết bị / iCloud';
      default:
        return 'Tất cả danh bạ';
    }
  }

  static String shortLabel(String source) {
    switch (source) {
      case googleWorkspace:
        return 'Google';
      case googlePersonal:
        return 'Gmail';
      case microsoft365:
        return 'Microsoft 365';
      case device:
        return 'Thiết bị';
      default:
        return 'Tất cả';
    }
  }

  static Color color(String source) {
    switch (source) {
      case googleWorkspace:
        return const Color(0xFF34C759);
      case googlePersonal:
        return const Color(0xFFFF9500);
      case microsoft365:
        return const Color(0xFF0A84FF);
      case device:
        return const Color(0xFFAF52DE);
      default:
        return const Color(0xFF007AFF);
    }
  }
}

class AppContact {
  final String id;
  final String displayName;

  /// All numbers, mobile first.
  final List<String> phones;
  final List<String> emails;
  String? get phoneNumber => phones.isEmpty ? null : phones.first;
  String? get email => emails.isEmpty ? null : emails.first;
  final String? department;
  final String? jobTitle;
  final String? officeLocation;
  final String? photoUrl;
  final List<String> sources;
  final String? notes;
  final List<String> profiles;
  static final _profileUrl = RegExp(
    r'^https://(?:m\.me/[A-Za-z0-9_.-]+|line\.me/ti/p/[A-Za-z0-9_@.~%-]+)$',
  );
  static List<String> knownProfiles(Iterable<String> urls) =>
      urls.where(_profileUrl.hasMatch).toSet().toList();
  final DateTime updatedAt;

  // Precomputed immutable fields for O(1) rendering and sub-millisecond search
  late final String _normalizedHaystack = removeVietnameseDiacritics(
    '$displayName ${phones.join(' ')} ${emails.join(' ')} ${department ?? ''} ${jobTitle ?? ''}',
  );
  late final String normalizedName = removeVietnameseDiacritics(displayName);
  late final List<String> normalizedWords = normalizedName.split(' ');
  late final String acronym = _computeAcronym(displayName);
  static String t9(String value) {
    const keys = '22233344455566677778889999';
    final result = StringBuffer();
    for (final ch in removeVietnameseDiacritics(value).codeUnits) {
      if (ch >= 97 && ch <= 122) result.write(keys[ch - 97]);
    }
    return result.toString();
  }

  late final String nameKeys = t9(displayName);
  late final String initialKeys = t9(acronym);
  late final List<String> dialKeys = phones
      .map(phoneKey)
      .toList(growable: false);
  late final List<String> localDialKeys = dialKeys
      .map((n) => n.startsWith('84') ? '0${n.substring(2)}' : n)
      .toList(growable: false);

  /// Digits of every number, space separated so a query cannot span two.
  late final String phoneDigits = phones
      .map((n) => n.replaceAll(RegExp(r'[^\d]'), ''))
      .join(' ');
  late final String initials = _computeInitials(displayName);
  late final Color avatarColor = _computeAvatarColor(displayName);
  late final LinearGradient avatarGradient = _computeGradient(avatarColor);
  late final String familyGroupLetter = _computeGroupLetter(displayName);
  late final String familySortKey =
      '${familyGroupLetter == '#' ? '~' : familyGroupLetter}\x00$normalizedName';
  late final ({String letter, String sortKey}) _givenMeta = _computeGivenMeta(
    displayName,
    normalizedName,
  );
  String get groupLetter => familyGroupLetter;
  String get givenGroupLetter => _givenMeta.letter;
  String get givenSortKey => _givenMeta.sortKey;

  String groupLetterFor({required bool byFirstName}) =>
      byFirstName ? givenGroupLetter : familyGroupLetter;

  String sortKeyFor({required bool byFirstName}) =>
      byFirstName ? givenSortKey : familySortKey;

  static int compareGroupLetters(String a, String b) {
    if (a == b) return 0;
    if (a == '#') return 1;
    if (b == '#') return -1;
    return a.compareTo(b);
  }

  late final String subtitle = _computeSubtitle(
    displayName,
    jobTitle,
    department,
    phoneNumber,
    email,
  );
  late final bool isDomainContact =
      sources.contains(ContactSource.googleWorkspace) ||
      sources.contains(ContactSource.microsoft365);

  AppContact({
    required this.id,
    required this.displayName,
    String? phoneNumber,
    String? email,
    List<String> phones = const [],
    List<String> emails = const [],
    this.department,
    this.jobTitle,
    this.officeLocation,
    this.photoUrl,
    required this.sources,
    this.notes,
    this.profiles = const [],
    required this.updatedAt,
  }) : phones = sortPhones([?phoneNumber, ...phones]),
       emails = uniqueEmails([?email, ...emails]);

  /// Canonical form for comparing numbers: +84 / 84 / 0 are the same.
  static String phoneKey(String raw) {
    var d = raw.replaceAll(RegExp(r'[^\d]'), '');
    if (d.startsWith('00')) d = d.substring(2);
    if (d.startsWith('0') && d.length >= 10) d = '84${d.substring(1)}';
    return d;
  }

  /// Vietnamese mobile numbers: 03x, 05x, 07x, 08x, 09x (10 digits).
  static bool isMobile(String raw) =>
      RegExp(r'^84[35789]\d{8}$').hasMatch(phoneKey(raw));

  /// De-duplicates and puts mobile numbers first, keeping the original order
  /// otherwise, so Gọi / Zalo / WhatsApp do not default to an office line.
  static List<String> sortPhones(Iterable<String> raw) {
    final seen = <String>{};
    final mobile = <String>[];
    final other = <String>[];
    for (final item in raw) {
      final n = item.trim();
      if (n.isEmpty) continue;
      final key = phoneKey(n);
      if (!seen.add(key.isEmpty ? n : key)) continue;
      (isMobile(n) ? mobile : other).add(n);
    }
    return List.unmodifiable([...mobile, ...other]);
  }

  static List<String> uniqueEmails(Iterable<String> raw) {
    final seen = <String>{};
    return List.unmodifiable([
      for (final item in raw)
        if (item.trim().isNotEmpty && seen.add(item.trim().toLowerCase()))
          item.trim(),
    ]);
  }

  /// Resolve lazy fields during merging, before the first search on the UI thread.
  void prepareForList() {
    nameKeys;
    initialKeys;
    dialKeys;
    localDialKeys;
    _normalizedHaystack;
    normalizedName;
    normalizedWords;
    acronym;
    phoneDigits;
    familyGroupLetter;
    familySortKey;
    _givenMeta;
    subtitle;
  }

  bool matchesNormalizedQuery(String normalizedQuery, String queryDigits) {
    if (normalizedQuery.isEmpty) return true;
    if (_normalizedHaystack.contains(normalizedQuery)) return true;
    if (acronym.contains(normalizedQuery)) return true;
    if (queryDigits.length >= 3 && phoneDigits.contains(queryDigits)) {
      return true;
    }
    return false;
  }

  bool matchesQuery(String rawQuery) {
    final q = removeVietnameseDiacritics(rawQuery.trim());
    final digits = q.replaceAll(RegExp(r'[^\d]'), '');
    return matchesNormalizedQuery(q, digits);
  }

  static String _computeAcronym(String name) {
    final norm = removeVietnameseDiacritics(name).trim();
    if (norm.isEmpty) return '';
    final buf = StringBuffer();
    var takeNext = true;
    for (var i = 0; i < norm.length; i++) {
      final ch = norm[i];
      if (ch == ' ' || ch == '\t') {
        takeNext = true;
      } else if (takeNext) {
        buf.write(ch);
        takeNext = false;
      }
    }
    return buf.toString();
  }

  static String _computeInitials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return (parts[parts.length - 2][0] + parts.last[0]).toUpperCase();
  }

  static Color _computeAvatarColor(String name) {
    const palette = [
      Color(0xFF007AFF),
      Color(0xFF34C759),
      Color(0xFF5856D6),
      Color(0xFFFF9500),
      Color(0xFFAF52DE),
      Color(0xFFFF2D55),
      Color(0xFF30B0C7),
    ];
    final hash = name.codeUnits.fold<int>(0, (a, b) => a + b);
    return palette[hash % palette.length];
  }

  static LinearGradient _computeGradient(Color base) {
    final hsl = HSLColor.fromColor(base);
    final lighter = hsl
        .withLightness((hsl.lightness + 0.12).clamp(0.0, 1.0))
        .toColor();
    final darker = hsl
        .withLightness((hsl.lightness - 0.08).clamp(0.0, 1.0))
        .toColor();
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [lighter, darker],
    );
  }

  static final RegExp _parenSuffixRe = RegExp(r'\([^)]*\)|\[[^\]]*\]');

  static String _computeGroupLetter(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '#';
    final first = removeVietnameseDiacritics(trimmed[0]).toUpperCase();
    final code = first.codeUnitAt(0);
    return (code >= 65 && code <= 90) ? first : '#';
  }

  /// Extracts the Vietnamese given name (Tên — last alphabetic token, ignoring
  /// trailing numbers or parenthetical tags like "(IT)" or " - Phòng CNTT").
  static ({String letter, String sortKey}) _computeGivenMeta(
    String rawName,
    String normalizedFull,
  ) {
    var cleaned = rawName.replaceAll(_parenSuffixRe, ' ').trim();
    final dashIdx = cleaned.indexOf(' - ');
    if (dashIdx > 0) {
      final beforeDash = cleaned.substring(0, dashIdx).trim();
      if (beforeDash.isNotEmpty) cleaned = beforeDash;
    }
    final norm = removeVietnameseDiacritics(cleaned).trim();
    if (norm.isNotEmpty) {
      final parts = norm.split(RegExp(r'\s+'));
      for (var i = parts.length - 1; i >= 0; i--) {
        final token = parts[i];
        if (token.isEmpty) continue;
        final c0 = token.codeUnitAt(0);
        if (c0 >= 97 && c0 <= 122) {
          final letter = String.fromCharCode(c0 - 32); // 'A'..'Z'
          return (
            letter: letter,
            sortKey: '$letter\x00$token\x00$normalizedFull',
          );
        }
      }
    }
    return (letter: '#', sortKey: '~\x00$normalizedFull');
  }

  static String _computeSubtitle(
    String displayName,
    String? jobTitle,
    String? department,
    String? phone,
    String? email,
  ) {
    if (department != null && department.isNotEmpty) {
      if (jobTitle != null && jobTitle.isNotEmpty) {
        return '$jobTitle · $department';
      }
      return department;
    }
    final fallback = phone ?? email ?? '';
    return fallback == displayName ? '' : fallback;
  }

  AppContact copyWith({
    String? id,
    String? displayName,
    String? phoneNumber,
    String? email,
    List<String>? phones,
    List<String>? emails,
    String? department,
    String? jobTitle,
    String? officeLocation,
    String? photoUrl,
    List<String>? sources,
    String? notes,
    List<String>? profiles,
    DateTime? updatedAt,
  }) {
    return AppContact(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      phoneNumber: phoneNumber,
      email: email,
      phones: phones ?? this.phones,
      emails: emails ?? this.emails,
      department: department ?? this.department,
      jobTitle: jobTitle ?? this.jobTitle,
      officeLocation: officeLocation ?? this.officeLocation,
      photoUrl: photoUrl ?? this.photoUrl,
      sources: sources ?? this.sources,
      notes: notes ?? this.notes,
      profiles: profiles ?? this.profiles,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'display_name': displayName,
      'search_key': '$_normalizedHaystack $acronym $phoneDigits',
      'phone_number': phoneNumber,
      'email': email,
      'phones_json': jsonEncode(phones),
      'emails_json': jsonEncode(emails),
      'department': department,
      'job_title': jobTitle,
      'office_location': officeLocation,
      'photo_url': photoUrl,
      'sources_json': jsonEncode(sources),
      'notes': notes,
      if (profiles.isNotEmpty) 'profiles_json': jsonEncode(profiles),
      'updated_at': updatedAt.millisecondsSinceEpoch,
    };
  }

  factory AppContact.fromMap(Map<String, dynamic> map) {
    final rawSources = map['sources_json'] as String? ?? '[]';
    final decoded = (jsonDecode(rawSources) as List).cast<String>();
    return AppContact(
      id: map['id'] as String,
      displayName: map['display_name'] as String,
      phoneNumber: map['phone_number'] as String?,
      email: map['email'] as String?,
      phones: _decodeList(map['phones_json']),
      emails: _decodeList(map['emails_json']),
      department: map['department'] as String?,
      jobTitle: map['job_title'] as String?,
      officeLocation: map['office_location'] as String?,
      photoUrl: map['photo_url'] as String?,
      sources: decoded,
      notes: map['notes'] as String?,
      profiles: map['profiles_json'] == null
          ? const []
          : knownProfiles(
              (jsonDecode(map['profiles_json'] as String) as List)
                  .cast<String>(),
            ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['updated_at'] as int?) ?? DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  static List<String> _decodeList(Object? raw) =>
      raw is String ? (jsonDecode(raw) as List).cast<String>() : const [];

  static String removeVietnameseDiacritics(String input) {
    const withDia =
        'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ'
        'ÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴÈÉẸẺẼÊỀẾỆỂỄÌÍỊỈĨÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠÙÚỤỦŨƯỪỨỰỬỮỲÝỴỶỸĐ';
    const withoutDia =
        'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd'
        'AAAAAAAAAAAAAAAAAEEEEEEEEEEEIIIIIOOOOOOOOOOOOOOOOOUUUUUUUUUUUYYYYYD';
    final buffer = StringBuffer();
    for (var i = 0; i < input.length; i++) {
      final char = input[i];
      final idx = withDia.indexOf(char);
      buffer.write(idx >= 0 ? withoutDia[idx] : char);
    }
    return buffer.toString().toLowerCase();
  }
}
