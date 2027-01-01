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
        return 'Google Domain';
      case googlePersonal:
        return 'Google Cá nhân';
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
  final String? phoneNumber;
  final String? email;
  final String? department;
  final String? jobTitle;
  final String? officeLocation;
  final String? photoUrl;
  final List<String> sources;
  final String? notes;
  final DateTime updatedAt;

  const AppContact({
    required this.id,
    required this.displayName,
    this.phoneNumber,
    this.email,
    this.department,
    this.jobTitle,
    this.officeLocation,
    this.photoUrl,
    required this.sources,
    this.notes,
    required this.updatedAt,
  });

  bool get isDomainContact =>
      sources.contains(ContactSource.googleWorkspace) ||
      sources.contains(ContactSource.microsoft365);

  String get initials {
    final parts = displayName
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

  /// Acronym from every word in the name (e.g. "Nguyễn Minh Quân" -> "nmq").
  String get acronym {
    final norm = removeVietnameseDiacritics(displayName).trim();
    if (norm.isEmpty) return '';
    return norm
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w[0])
        .join();
  }

  /// Digits-only phone number for instant 4-digit suffix search (e.g. "5678").
  String get phoneDigits =>
      (phoneNumber ?? '').replaceAll(RegExp(r'[^\d]'), '');

  /// Ultra-fast multi-mode matcher: diacritic-free text, acronym ("nmq"),
  /// or continuous phone digits ("5678").
  bool matchesQuery(String rawQuery) {
    final q = removeVietnameseDiacritics(rawQuery.trim());
    if (q.isEmpty) return true;

    final hay = removeVietnameseDiacritics(
      '$displayName ${phoneNumber ?? ''} ${email ?? ''} ${department ?? ''} ${jobTitle ?? ''}',
    );
    if (hay.contains(q)) return true;
    if (acronym.contains(q)) return true;

    final qDigits = q.replaceAll(RegExp(r'[^\d]'), '');
    if (qDigits.length >= 3 && phoneDigits.contains(qDigits)) return true;

    return false;
  }

  Color get avatarColor {
    const palette = [
      Color(0xFF007AFF),
      Color(0xFF34C759),
      Color(0xFF5856D6),
      Color(0xFFFF9500),
      Color(0xFFAF52DE),
      Color(0xFFFF2D55),
      Color(0xFF30B0C7),
    ];
    final hash = displayName.codeUnits.fold<int>(0, (a, b) => a + b);
    return palette[hash % palette.length];
  }

  LinearGradient get avatarGradient {
    final base = avatarColor;
    final hsl = HSLColor.fromColor(base);
    final lighter = hsl.withLightness((hsl.lightness + 0.12).clamp(0.0, 1.0)).toColor();
    final darker = hsl.withLightness((hsl.lightness - 0.08).clamp(0.0, 1.0)).toColor();
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [lighter, darker],
    );
  }

  String get groupLetter {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) return '#';
    final first = removeVietnameseDiacritics(trimmed[0]).toUpperCase();
    return RegExp(r'[A-Z]').hasMatch(first) ? first : '#';
  }

  AppContact copyWith({
    String? id,
    String? displayName,
    String? phoneNumber,
    String? email,
    String? department,
    String? jobTitle,
    String? officeLocation,
    String? photoUrl,
    List<String>? sources,
    String? notes,
    DateTime? updatedAt,
  }) {
    return AppContact(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      email: email ?? this.email,
      department: department ?? this.department,
      jobTitle: jobTitle ?? this.jobTitle,
      officeLocation: officeLocation ?? this.officeLocation,
      photoUrl: photoUrl ?? this.photoUrl,
      sources: sources ?? this.sources,
      notes: notes ?? this.notes,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'display_name': displayName,
      'search_key': removeVietnameseDiacritics(
        '$displayName $acronym $phoneDigits ${phoneNumber ?? ''} ${email ?? ''} ${department ?? ''} ${jobTitle ?? ''}',
      ),
      'phone_number': phoneNumber,
      'email': email,
      'department': department,
      'job_title': jobTitle,
      'office_location': officeLocation,
      'photo_url': photoUrl,
      'sources_json': jsonEncode(sources),
      'notes': notes,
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
      department: map['department'] as String?,
      jobTitle: map['job_title'] as String?,
      officeLocation: map['office_location'] as String?,
      photoUrl: map['photo_url'] as String?,
      sources: decoded,
      notes: map['notes'] as String?,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['updated_at'] as int?) ?? DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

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
