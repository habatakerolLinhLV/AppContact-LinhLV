import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/models/contact_model.dart';

/// Launches native Phone, SMS, Mail, Zalo, and WhatsApp deep links
/// with automatic Vietnamese phone number normalization.
class OttLauncher {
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

  static Future<bool> callPhone(String phone) async {
    HapticFeedback.mediumImpact();
    final cleaned = phone.replaceAll(RegExp(r'\s+'), '');
    return launchUrl(Uri(scheme: 'tel', path: cleaned));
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

  static Future<bool> openZalo(String phone) async {
    HapticFeedback.lightImpact();
    final zaloNumber = toZaloPhone(phone);
    if (zaloNumber.isEmpty) return false;
    final uri = Uri.parse('https://zalo.me/$zaloNumber');
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<bool> openWhatsApp(String phone) async {
    HapticFeedback.lightImpact();
    final waNumber = toWhatsAppPhone(phone);
    if (waNumber.isEmpty) return false;
    final uri = Uri.parse('https://wa.me/$waNumber');
    return launchUrl(uri, mode: LaunchMode.externalApplication);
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
    if (c.phoneNumber != null && c.phoneNumber!.isNotEmpty) {
      lines.add('SĐT: ${c.phoneNumber}');
    }
    if (c.email != null && c.email!.isNotEmpty) {
      lines.add('Email: ${c.email}');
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
