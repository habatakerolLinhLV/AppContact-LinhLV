import 'dart:io' show Platform;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/models/contact_model.dart';

class SimSlotInfo {
  const SimSlotInfo({required this.index, required this.label});
  final int index;
  final String label;
}

/// Launches native Phone, SMS, Mail, Zalo, and WhatsApp deep links
/// with automatic Vietnamese phone number normalization and direct native app routing.
class OttLauncher {
  static const _channel = MethodChannel('app_contact/updater');

  /// Normalizes Vietnamese phone to local format `0xxxxxxxxx` for Zalo (`zalo.me/0...`).
  static String toZaloPhone(String raw) {
    var digits = raw.replaceAll(RegExp(r'[^\d]'), '');
    if (digits.startsWith('84') && digits.length >= 11) {
      digits = '0${digits.substring(2)}';
    }
    return digits;
  }

  /// Normalizes Vietnamese phone to E.164 digits `84xxxxxxxxx` for WhatsApp (`wa.me/84...`).
  static String toWhatsAppPhone(String raw) {
    var digits = raw.replaceAll(RegExp(r'[^\d]'), '');
    if (digits.startsWith('0') && digits.length >= 10) {
      digits = '84${digits.substring(1)}';
    }
    return digits;
  }

  /// Calls immediately on Android via `ACTION_CALL` (falls back to `tel:` dialer
  /// if permission is denied or on iOS/macOS/Desktop). Optionally targets a specific
  /// SIM slot (`simIndex`) on Dual SIM phones.
  static Future<bool> callPhone(
    String phone, {
    int? simIndex,
    bool direct = true,
  }) async {
    HapticFeedback.mediumImpact();
    final cleaned = phone.replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) return false;
    if (direct && !kIsWeb && Platform.isAndroid) {
      try {
        final ok = await _channel.invokeMethod<bool>('callDirect', {
          'phone': cleaned,
          if (simIndex != null) 'simIndex': simIndex,
        });
        if (ok == true) return true;
      } catch (_) {}
    }
    return launchUrl(Uri(scheme: 'tel', path: cleaned));
  }

  static Future<List<SimSlotInfo>> getAvailableSims() async {
    if (kIsWeb || !Platform.isAndroid) return const [];
    try {
      final raw =
          await _channel.invokeListMethod<dynamic>('getAvailableSims') ?? [];
      return raw.map((item) {
        final m = Map<String, dynamic>.from(item as Map);
        return SimSlotInfo(
          index: (m['index'] as num?)?.toInt() ?? 0,
          label: (m['label'] as String?) ?? 'SIM',
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Long-press handler for Dual SIM phones: shows an Apple-style CupertinoActionSheet
  /// to pick SIM 1 / SIM 2, or places the call directly if single-SIM.
  static Future<bool> showSimPickerAndCall(
    BuildContext context,
    String phone,
  ) async {
    final sims = await getAvailableSims();
    if (sims.length < 2 || !context.mounted) {
      return callPhone(phone);
    }
    HapticFeedback.selectionClick();
    final selected = await showCupertinoModalPopup<int?>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: Text(phone),
        message: const Text('Chọn đường dây gọi (2 SIM)'),
        actions: [
          for (final sim in sims)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(sheet, sim.index),
              child: Text('Gọi bằng ${sim.label}'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(sheet, -1),
          child: const Text('Huỷ'),
        ),
      ),
    );
    if (selected == null || selected < 0) return false;
    return callPhone(phone, simIndex: selected);
  }

  static Future<bool> sendSms(String phone) async {
    HapticFeedback.lightImpact();
    final cleaned = phone.replaceAll(RegExp(r'\s+'), '');
    return launchUrl(Uri(scheme: 'sms', path: cleaned));
  }

  static Future<bool> sendEmail(String email) async {
    HapticFeedback.lightImpact();
    return launchUrl(Uri(scheme: 'mailto', path: email.trim()));
  }

  /// Opens Zalo app directly (targeting `com.zing.zalo` on Android) instead of webview,
  /// and copies the normalized number to clipboard for instant fallback if user hid phone search.
  static Future<bool> openZalo(String phone) async {
    HapticFeedback.lightImpact();
    final zaloNumber = toZaloPhone(phone);
    if (zaloNumber.isEmpty) return false;

    // Copy phone number silently so user can paste immediately if recipient disabled phone lookup
    Clipboard.setData(ClipboardData(text: zaloNumber));

    if (!kIsWeb && Platform.isAndroid) {
      try {
        final opened = await _channel.invokeMethod<bool>(
          'openZaloDirect',
          {'phone': zaloNumber},
        );
        if (opened == true) return true;
      } catch (_) {}
    }

    final uri = Uri.parse('https://zalo.me/$zaloNumber');
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Opens native WhatsApp app directly via `whatsapp://send?phone=...`,
  /// falling back to `https://wa.me/...` if needed.
  static Future<bool> openWhatsApp(String phone) async {
    HapticFeedback.lightImpact();
    final waNumber = toWhatsAppPhone(phone);
    if (waNumber.isEmpty) return false;

    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      final nativeUri = Uri.parse('whatsapp://send?phone=$waNumber');
      if (await launchUrl(nativeUri, mode: LaunchMode.externalApplication)) {
        return true;
      }
    }

    final webUri = Uri.parse('https://wa.me/$waNumber');
    return launchUrl(webUri, mode: LaunchMode.externalApplication);
  }

  static String formatContactCardText(AppContact c) {
    final lines = <String>[c.displayName];
    if (c.jobTitle != null || c.department != null) {
      lines.add(
        [c.jobTitle, c.department]
            .where((e) => e != null && e.isNotEmpty)
            .join(' — '),
      );
    }
    if (c.phones.isNotEmpty) {
      lines.add('SĐT: ${c.phones.join(', ')}');
    }
    if (c.emails.isNotEmpty) {
      lines.add('Email: ${c.emails.join(', ')}');
    }
    return lines.join('\n');
  }

  static Future<bool> shareCardViaWhatsApp(AppContact c) async {
    HapticFeedback.lightImpact();
    final text = Uri.encodeComponent(formatContactCardText(c));
    return launchUrl(
      Uri.parse('https://wa.me/?text=$text'),
      mode: LaunchMode.externalApplication,
    );
  }
}
