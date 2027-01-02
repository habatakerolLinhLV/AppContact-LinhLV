import 'package:app_contact/domain/models/contact_model.dart';

enum PhoneFormatMode { keepCurrent, toZeroLocal, toPlus84 }

class PhoneNormalizeOptions {
  const PhoneNormalizeOptions({
    this.formatMode = PhoneFormatMode.toZeroLocal,
    this.convertVn11To10 = true,
    this.cleanWhitespace = true,
    this.deduplicateWithinContact = true,
  });

  final PhoneFormatMode formatMode;
  final bool convertVn11To10;
  final bool cleanWhitespace;
  final bool deduplicateWithinContact;
}

class PhoneNormalizeChange {
  const PhoneNormalizeChange({
    required this.contact,
    required this.oldPhones,
    required this.newPhones,
    required this.converted11To10Count,
    required this.dedupedCount,
    required this.formatChangedCount,
  });

  final AppContact contact;
  final List<String> oldPhones;
  final List<String> newPhones;
  final int converted11To10Count;
  final int dedupedCount;
  final int formatChangedCount;
}

class PhoneNormalizePreview {
  const PhoneNormalizePreview({
    required this.changes,
    required this.totalConverted11To10,
    required this.totalDeduped,
    required this.totalFormatChanged,
  });

  final List<PhoneNormalizeChange> changes;
  final int totalConverted11To10;
  final int totalDeduped;
  final int totalFormatChanged;

  bool get isEmpty => changes.isEmpty;
  int get totalContacts => changes.length;
}

class PhoneNormalizer {
  PhoneNormalizer._();

  static const Map<String, String> _vn11To10Map = {
    // Viettel
    '0162': '032',
    '0163': '033',
    '0164': '034',
    '0165': '035',
    '0166': '036',
    '0167': '037',
    '0168': '038',
    '0169': '039',
    // MobiFone
    '0120': '070',
    '0121': '079',
    '0122': '077',
    '0126': '076',
    '0128': '078',
    // VinaPhone
    '0123': '083',
    '0124': '084',
    '0125': '085',
    '0127': '081',
    '0129': '082',
    // Vietnamobile
    '0186': '056',
    '0188': '058',
    // Gmobile
    '0199': '059',
  };

  static String _stripNonDialChars(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final buf = StringBuffer();
    for (var i = 0; i < trimmed.length; i++) {
      final ch = trimmed[i];
      final code = ch.codeUnitAt(0);
      if (code >= 48 && code <= 57) {
        buf.write(ch);
      } else if (ch == '+' && buf.isEmpty) {
        buf.write('+');
      }
    }
    return buf.toString();
  }

  /// Normalizes a single phone number and returns `(normalized, converted11To10)`.
  static ({String value, bool converted11To10}) normalizeSingleDetailed(
    String raw,
    PhoneNormalizeOptions options,
  ) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return (value: '', converted11To10: false);

    final compact = _stripNonDialChars(trimmed);
    if (compact.isEmpty) return (value: trimmed, converted11To10: false);

    final wasPlus84 = compact.startsWith('+84');
    final was84NoPlus = !wasPlus84 && compact.startsWith('84') && compact.length >= 11;
    final hadLeadingPlus84Style = wasPlus84 || was84NoPlus;

    // Convert to canonical 0-prefixed local representation if it looks like VN (+84 / 84 / 0)
    String local = compact;
    if (wasPlus84) {
      local = '0${compact.substring(3)}';
    } else if (was84NoPlus) {
      local = '0${compact.substring(2)}';
    }

    var converted11To10 = false;
    if (options.convertVn11To10 && local.length == 11 && local.startsWith('01')) {
      final prefix4 = local.substring(0, 4);
      final newPrefix3 = _vn11To10Map[prefix4];
      if (newPrefix3 != null) {
        local = '$newPrefix3${local.substring(4)}';
        converted11To10 = true;
      }
    }

    // Apply target format
    String result;
    final isVnLocal = local.startsWith('0') && local.length >= 9 && local.length <= 11;
    switch (options.formatMode) {
      case PhoneFormatMode.toZeroLocal:
        if (hadLeadingPlus84Style || isVnLocal) {
          result = local;
        } else {
          result = options.cleanWhitespace ? compact : trimmed;
        }
        break;
      case PhoneFormatMode.toPlus84:
        if (isVnLocal) {
          result = '+84${local.substring(1)}';
        } else if (hadLeadingPlus84Style) {
          result = local.startsWith('0') ? '+84${local.substring(1)}' : compact;
        } else {
          result = options.cleanWhitespace ? compact : trimmed;
        }
        break;
      case PhoneFormatMode.keepCurrent:
        if (converted11To10) {
          result = hadLeadingPlus84Style ? '+84${local.substring(1)}' : local;
        } else if (options.cleanWhitespace) {
          result = compact;
        } else {
          result = trimmed;
        }
        break;
    }

    if (!options.cleanWhitespace && result == compact && !converted11To10 && options.formatMode == PhoneFormatMode.keepCurrent) {
      result = trimmed;
    }

    return (value: result, converted11To10: converted11To10);
  }

  static String normalizeSingle(String raw, PhoneNormalizeOptions options) {
    return normalizeSingleDetailed(raw, options).value;
  }

  static String _dedupeKey(String phone) {
    final compact = _stripNonDialChars(phone);
    if (compact.startsWith('+84')) return '0${compact.substring(3)}';
    if (compact.startsWith('84') && compact.length >= 11) {
      return '0${compact.substring(2)}';
    }
    return compact;
  }

  static PhoneNormalizePreview preview(
    List<AppContact> contacts,
    PhoneNormalizeOptions options,
  ) {
    final changes = <PhoneNormalizeChange>[];
    var total11To10 = 0;
    var totalDeduped = 0;
    var totalFormatChanged = 0;

    for (final c in contacts) {
      final oldPhones = c.phones;
      if (oldPhones.isEmpty) continue;

      final newPhones = <String>[];
      final seenKeys = <String>{};
      var convertedCount = 0;
      var dedupedCount = 0;
      var formatChangedCount = 0;

      for (final p in oldPhones) {
        final res = normalizeSingleDetailed(p, options);
        if (res.value.isEmpty) continue;
        if (res.converted11To10) convertedCount++;
        if (res.value != p) formatChangedCount++;

        if (options.deduplicateWithinContact) {
          final key = _dedupeKey(res.value);
          if (seenKeys.contains(key)) {
            dedupedCount++;
            continue;
          }
          seenKeys.add(key);
        }
        newPhones.add(res.value);
      }

      if (newPhones.isEmpty) continue;

      var identical = newPhones.length == oldPhones.length;
      if (identical) {
        for (var i = 0; i < newPhones.length; i++) {
          if (newPhones[i] != oldPhones[i]) {
            identical = false;
            break;
          }
        }
      }

      if (!identical) {
        changes.add(
          PhoneNormalizeChange(
            contact: c,
            oldPhones: oldPhones,
            newPhones: newPhones,
            converted11To10Count: convertedCount,
            dedupedCount: dedupedCount,
            formatChangedCount: formatChangedCount,
          ),
        );
        total11To10 += convertedCount;
        totalDeduped += dedupedCount;
        totalFormatChanged += formatChangedCount;
      }
    }

    return PhoneNormalizePreview(
      changes: changes,
      totalConverted11To10: total11To10,
      totalDeduped: totalDeduped,
      totalFormatChanged: totalFormatChanged,
    );
  }
}
