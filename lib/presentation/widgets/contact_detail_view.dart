import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/apple_theme.dart';
import '../../core/utils/ott_launcher.dart';
import '../../domain/models/contact_model.dart';
import 'contact_avatar.dart';
import 'ott_icons.dart';

class ContactDetailView extends StatelessWidget {
  const ContactDetailView({
    super.key,
    required this.contact,
    this.isFavorite = false,
    this.onToggleFavorite,
    this.enableHero = true,
  });

  final AppContact contact;
  final bool isFavorite;
  final VoidCallback? onToggleFavorite;
  final bool enableHero;

  Future<void> _tryLaunch(
    BuildContext context,
    Future<bool> Function() action,
    String label,
  ) async {
    final ok = await action();
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không thể mở $label trên thiết bị này')),
      );
    }
  }

  void _copy(BuildContext context, String text, String label) {
    HapticFeedback.lightImpact();
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Đã sao chép $label: $text'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showMessagePicker(BuildContext context, String phone) {
    HapticFeedback.selectionClick();
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Chọn ứng dụng nhắn tin'),
        message: Text('${contact.displayName} · $phone'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _tryLaunch(context, () => OttLauncher.openZalo(phone), 'Zalo');
            },
            child: const Text('Zalo'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _tryLaunch(
                context,
                () => OttLauncher.openWhatsApp(phone),
                'WhatsApp',
              );
            },
            child: const Text('WhatsApp'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _tryLaunch(
                context,
                () => OttLauncher.sendSms(phone),
                'Tin nhắn (SMS)',
              );
            },
            child: const Text('Tin nhắn (SMS)'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Hủy'),
        ),
      ),
    );
  }

  void _showShareSheet(BuildContext context) {
    HapticFeedback.selectionClick();
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Chia sẻ liên hệ'),
        message: Text(OttLauncher.formatContactCardText(contact)),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _tryLaunch(
                context,
                () => OttLauncher.shareCardViaWhatsApp(contact),
                'WhatsApp',
              );
            },
            child: const Text('Gửi danh thiếp qua WhatsApp'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _copy(
                context,
                OttLauncher.formatContactCardText(contact),
                'danh thiếp (dán vào Zalo)',
              );
            },
            child: const Text('Sao chép danh thiếp (dán vào Zalo)'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Hủy'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final phone = contact.phoneNumber;
    final email = contact.email;
    final hasPhone = phone != null && phone.isNotEmpty;
    final hasEmail = email != null && email.isNotEmpty;

    final zaloColor = isDark ? const Color(0xFF4DA3FF) : const Color(0xFF0068FF);
    final waColor = isDark ? const Color(0xFF30D158) : const Color(0xFF15803D);

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          // Hero Avatar
          ContactAvatar(
            contact: contact,
            radius: 44,
            enableHero: enableHero,
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  contact.displayName,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: p.text,
                    fontSize: 23,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              if (onToggleFavorite != null) ...[
                const SizedBox(width: 6),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(30, 30),
                  onPressed: onToggleFavorite,
                  child: Icon(
                    isFavorite
                        ? CupertinoIcons.star_fill
                        : CupertinoIcons.star,
                    size: 20,
                    color: isFavorite ? const Color(0xFFFF9500) : p.muted,
                  ),
                ),
              ],
            ],
          ),
          if (contact.jobTitle != null || contact.department != null) ...[
            const SizedBox(height: 4),
            Text(
              [contact.jobTitle, contact.department]
                  .where((e) => e != null && e.isNotEmpty)
                  .join(' — '),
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

          // Apple 4-Button Action Row: nhắn tin ▾ · gọi · Zalo · WhatsApp
          Row(
            children: [
              _ActionPill(
                label: 'nhắn tin ▾',
                labelColor: hasPhone ? p.blue : p.muted,
                enabled: hasPhone,
                iconWidget: Icon(
                  CupertinoIcons.chat_bubble_fill,
                  size: 19,
                  color: hasPhone ? p.blue : p.muted,
                ),
                onTap: () => _showMessagePicker(context, phone!),
              ),
              const SizedBox(width: 8),
              _ActionPill(
                label: 'gọi',
                labelColor: hasPhone ? p.blue : p.muted,
                enabled: hasPhone,
                iconWidget: Icon(
                  CupertinoIcons.phone_fill,
                  size: 19,
                  color: hasPhone ? p.blue : p.muted,
                ),
                onTap: () => _tryLaunch(
                  context,
                  () => OttLauncher.callPhone(phone!),
                  'ứng dụng gọi mặc định',
                ),
              ),
              const SizedBox(width: 8),
              _ActionPill(
                label: 'Zalo',
                labelColor: hasPhone ? zaloColor : p.muted,
                enabled: hasPhone,
                iconWidget: ZaloSignatureIcon(
                  size: 20,
                  color: hasPhone ? zaloColor : p.muted,
                ),
                onTap: () => _tryLaunch(
                  context,
                  () => OttLauncher.openZalo(phone!),
                  'Zalo',
                ),
              ),
              const SizedBox(width: 8),
              _ActionPill(
                label: 'WhatsApp',
                labelColor: hasPhone ? waColor : p.muted,
                enabled: hasPhone,
                iconWidget: WhatsAppSignatureIcon(
                  size: 20,
                  color: hasPhone ? waColor : p.muted,
                ),
                onTap: () => _tryLaunch(
                  context,
                  () => OttLauncher.openWhatsApp(phone!),
                  'WhatsApp',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Group 1: Phone & Email
          Container(
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: [
                if (hasPhone)
                  _InfoRow(
                    label: 'di động',
                    value: phone,
                    valueColor: p.blue,
                    onTap: () => _tryLaunch(
                      context,
                      () => OttLauncher.callPhone(phone),
                      'ứng dụng gọi mặc định',
                    ),
                    onCopy: () => _copy(context, phone, 'SĐT'),
                  ),
                if (hasEmail)
                  _InfoRow(
                    label: 'cơ quan',
                    value: email,
                    valueColor: p.blue,
                    showTopDivider: hasPhone,
                    onTap: () => _tryLaunch(
                      context,
                      () => OttLauncher.sendEmail(email),
                      'ứng dụng Mail',
                    ),
                    onCopy: () => _copy(context, email, 'Email'),
                  ),
              ],
            ),
          ),

          // Group 2: Native Apple 3rd-party OTT rows (Zalo & WhatsApp)
          if (hasPhone) ...[
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Column(
                children: [
                  _OttActionRow(
                    title: 'Zalo',
                    subtitle: 'Nhắn tin hoặc gọi qua Zalo',
                    pillBg: const Color(0xFF0068FF).withValues(alpha: isDark ? 0.22 : 0.11),
                    icon: ZaloSignatureIcon(size: 19, color: zaloColor),
                    onTap: () => _tryLaunch(
                      context,
                      () => OttLauncher.openZalo(phone),
                      'Zalo',
                    ),
                  ),
                  Divider(height: 1, indent: 56, color: p.border),
                  _OttActionRow(
                    title: 'WhatsApp',
                    subtitle: 'Nhắn tin hoặc gọi qua WhatsApp',
                    pillBg: const Color(0xFF25D366).withValues(alpha: isDark ? 0.20 : 0.13),
                    icon: WhatsAppSignatureIcon(size: 19, color: waColor),
                    onTap: () => _tryLaunch(
                      context,
                      () => OttLauncher.openWhatsApp(phone),
                      'WhatsApp',
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Group 3: Department & Office
          if ((contact.department != null && contact.department!.isNotEmpty) ||
              (contact.officeLocation != null &&
                  contact.officeLocation!.isNotEmpty)) ...[
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Column(
                children: [
                  if (contact.department != null &&
                      contact.department!.isNotEmpty)
                    _InfoRow(
                      label: 'phòng ban & chức vụ',
                      value: [contact.jobTitle, contact.department]
                          .where((e) => e != null && e.isNotEmpty)
                          .join(' — '),
                    ),
                  if (contact.officeLocation != null &&
                      contact.officeLocation!.isNotEmpty)
                    _InfoRow(
                      label: 'nơi làm việc',
                      value: contact.officeLocation!,
                      showTopDivider: contact.department != null &&
                          contact.department!.isNotEmpty,
                    ),
                ],
              ),
            ),
          ],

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
                  Text(
                    'ghi chú đồng bộ',
                    style: TextStyle(color: p.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  Text(contact.notes!, style: TextStyle(color: p.text, fontSize: 13)),
                ],
              ),
            ),
          ],

          // Group 4: Native Apple Share Contact Row
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: InkWell(
              onTap: () => _showShareSheet(context),
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Text(
                  'Chia sẻ liên hệ',
                  style: TextStyle(
                    color: p.blue,
                    fontSize: 15,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.iconWidget,
    required this.label,
    required this.labelColor,
    required this.enabled,
    required this.onTap,
  });

  final Widget iconWidget;
  final String label;
  final Color labelColor;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return Expanded(
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: p.border),
          ),
          child: Column(
            children: [
              SizedBox(height: 20, child: Center(child: iconWidget)),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: labelColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OttActionRow extends StatelessWidget {
  const _OttActionRow({
    required this.title,
    required this.subtitle,
    required this.pillBg,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Color pillBg;
  final Widget icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: pillBg,
                shape: BoxShape.circle,
              ),
              child: Center(child: icon),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(color: p.text, fontSize: 15),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(color: p.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            Icon(
              CupertinoIcons.chevron_forward,
              size: 16,
              color: p.muted.withValues(alpha: 0.6),
            ),
          ],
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
    this.onTap,
    this.onCopy,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool showTopDivider;
  final VoidCallback? onTap;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return Column(
      children: [
        if (showTopDivider) Divider(height: 1, color: p.border),
        InkWell(
          onTap: onTap,
          child: Padding(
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
                          fontSize: 15,
                          fontWeight: FontWeight.w400,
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
        ),
      ],
    );
  }
}
