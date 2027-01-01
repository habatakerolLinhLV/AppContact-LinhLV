import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/apple_theme.dart';
import '../../domain/models/contact_model.dart';

class ContactDetailView extends StatelessWidget {
  const ContactDetailView({
    super.key,
    required this.contact,
  });

  final AppContact contact;

  Future<void> _launchAction(BuildContext context, Uri uri, String label) async {
    if (!await launchUrl(uri)) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không thể mở $label trên thiết bị này')),
        );
      }
    }
  }

  void _copy(BuildContext context, String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Đã sao chép $label: $text'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final phone = contact.phoneNumber;
    final email = contact.email;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          // Avatar & Name Header
          CircleAvatar(
            radius: 42,
            backgroundColor: contact.avatarColor,
            child: Text(
              contact.initials,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            contact.displayName,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: p.text,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
          if (contact.jobTitle != null || contact.department != null) ...[
            const SizedBox(height: 4),
            Text(
              [contact.jobTitle, contact.department]
                  .where((e) => e != null && e.isNotEmpty)
                  .join(' · '),
              textAlign: TextAlign.center,
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: contact.sources.map((src) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: ContactSource.color(src),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      ContactSource.shortLabel(src),
                      style: TextStyle(color: p.text, fontSize: 12),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 20),

          // Apple 4-Button Action Bar
          Row(
            children: [
              _ActionPill(
                icon: CupertinoIcons.phone_fill,
                label: 'Gọi',
                enabled: phone != null && phone.isNotEmpty,
                onTap: () => _launchAction(
                  context,
                  Uri(scheme: 'tel', path: phone),
                  'cuộc gọi',
                ),
              ),
              const SizedBox(width: 8),
              _ActionPill(
                icon: CupertinoIcons.chat_bubble_fill,
                label: 'Nhắn tin',
                enabled: phone != null && phone.isNotEmpty,
                onTap: () => _launchAction(
                  context,
                  Uri(scheme: 'sms', path: phone),
                  'tin nhắn',
                ),
              ),
              const SizedBox(width: 8),
              _ActionPill(
                icon: CupertinoIcons.mail_solid,
                label: 'Mail',
                enabled: email != null && email.isNotEmpty,
                onTap: () => _launchAction(
                  context,
                  Uri(scheme: 'mailto', path: email),
                  'ứng dụng Mail',
                ),
              ),
              const SizedBox(width: 8),
              _ActionPill(
                icon: CupertinoIcons.doc_on_doc_fill,
                label: 'Chép SĐT',
                enabled: phone != null && phone.isNotEmpty,
                onTap: () => _copy(context, phone!, 'SĐT'),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Grouped Info Card
          Container(
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: [
                if (phone != null && phone.isNotEmpty)
                  _InfoRow(
                    label: 'di động',
                    value: phone,
                    valueColor: p.blue,
                    onCopy: () => _copy(context, phone, 'SĐT'),
                  ),
                if (email != null && email.isNotEmpty)
                  _InfoRow(
                    label: 'email',
                    value: email,
                    valueColor: p.blue,
                    showTopDivider: phone != null && phone.isNotEmpty,
                    onCopy: () => _copy(context, email, 'Email'),
                  ),
                if (contact.department != null && contact.department!.isNotEmpty)
                  _InfoRow(
                    label: 'phòng ban & chức vụ',
                    value: [contact.jobTitle, contact.department]
                        .where((e) => e != null && e.isNotEmpty)
                        .join(' — '),
                    showTopDivider: true,
                  ),
                if (contact.officeLocation != null &&
                    contact.officeLocation!.isNotEmpty)
                  _InfoRow(
                    label: 'nơi làm việc',
                    value: contact.officeLocation!,
                    showTopDivider: true,
                  ),
              ],
            ),
          ),

          if (contact.notes != null && contact.notes!.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ghi chú đồng bộ', style: TextStyle(color: p.muted, fontSize: 12)),
                  const SizedBox(height: 4),
                  Text(contact.notes!, style: TextStyle(color: p.text, fontSize: 13)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return Expanded(
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.border),
          ),
          child: Column(
            children: [
              Icon(icon, size: 19, color: enabled ? p.blue : p.muted),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: enabled ? p.blue : p.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.showTopDivider = false,
    this.onCopy,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool showTopDivider;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return Column(
      children: [
        if (showTopDivider) Divider(height: 1, color: p.border),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: TextStyle(color: p.muted, fontSize: 12)),
                    const SizedBox(height: 2),
                    Text(
                      value,
                      style: TextStyle(
                        color: valueColor ?? p.text,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (onCopy != null)
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(32, 32),
                  onPressed: onCopy,
                  child: Text('Chép', style: TextStyle(color: p.muted, fontSize: 12)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
