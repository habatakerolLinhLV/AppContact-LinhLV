import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/apple_theme.dart';
import '../../core/utils/ott_launcher.dart';
import '../../domain/models/contact_model.dart';
import 'contact_avatar.dart';
import 'contact_sharing.dart';
import 'ott_icons.dart';

class ContactDetailView extends StatelessWidget {
  const ContactDetailView({
    super.key,
    required this.contact,
    this.isFavorite = false,
    this.onToggleFavorite,
    this.onEdit,
    this.enableHero = false,
  });

  final AppContact contact;
  final bool isFavorite;
  final VoidCallback? onToggleFavorite;
  final VoidCallback? onEdit;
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
        content: Text('Đã chép $label: $text'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// Lets the user pick which app to use for a specific number.
  Future<void> _showPhoneActions(BuildContext context, String number) async {
    final choice = await showCupertinoModalPopup<String>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: Text(number),
        actions: [
          for (final label in ['Gọi', 'Zalo', 'WhatsApp', 'Chép số'])
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(sheet, label),
              child: Text(label),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(sheet),
          child: const Text('Huỷ'),
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case 'Gọi':
        await _tryLaunch(
          context,
          () => OttLauncher.callPhone(number),
          'ứng dụng gọi',
        );
      case 'Zalo':
        await _tryLaunch(context, () => OttLauncher.openZalo(number), 'Zalo');
      case 'WhatsApp':
        await _tryLaunch(
          context,
          () => OttLauncher.openWhatsApp(number),
          'WhatsApp',
        );
      default:
        _copy(context, number, 'SĐT');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final phone = contact.phoneNumber;
    final email = contact.email;
    final hasPhone = phone != null && phone.isNotEmpty;
    final hasEmail = email != null && email.isNotEmpty;

    final zaloColor = isDark
        ? const Color(0xFF4DA3FF)
        : const Color(0xFF0068FF);
    final waColor = isDark ? const Color(0xFF30D158) : const Color(0xFF15803D);

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      child: Column(
        children: [
          ContactAvatar(contact: contact, radius: 42, enableHero: enableHero),
          const SizedBox(height: 12),
          Text(
            contact.displayName,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: p.text,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
          if (contact.jobTitle != null || contact.department != null) ...[
            const SizedBox(height: 4),
            Text(
              [
                contact.jobTitle,
                contact.department,
              ].where((e) => e != null && e.isNotEmpty).join(' — '),
              textAlign: TextAlign.center,
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
          ],
          const SizedBox(height: 18),

          // 4 Direct 1-Tap Actions: Gọi · Zalo · WhatsApp · Mail (Zero nested menus!)
          Row(
            children: [
              _ActionPill(
                label: 'Gọi',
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
              const SizedBox(width: 8),
              _ActionPill(
                label: 'Nhắn SMS',
                labelColor: hasPhone ? const Color(0xFF34C759) : p.muted,
                enabled: hasPhone,
                iconWidget: Icon(
                  CupertinoIcons.chat_bubble_fill,
                  size: 19,
                  color: hasPhone ? const Color(0xFF34C759) : p.muted,
                ),
                onTap: () => _tryLaunch(
                  context,
                  () => OttLauncher.sendSms(phone!),
                  'ứng dụng Tin nhắn',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Single Clean Apple Grouped Info Card (1-tap copy phone, 1-tap mail)
          Container(
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border, width: 0.5),
            ),
            child: Column(
              children: [
                for (final (i, number) in contact.phones.indexed)
                  _InfoRow(
                    label: AppContact.isMobile(number) ? 'di động' : 'số khác',
                    value: number,
                    valueColor: p.blue,
                    showTopDivider: i > 0,
                    trailingText: 'Tuỳ chọn',
                    onTap: () => _copy(context, number, 'SĐT'),
                    onMore: () => _showPhoneActions(context, number),
                  ),
                for (final (i, address) in contact.emails.indexed)
                  _InfoRow(
                    label: 'email',
                    value: address,
                    valueColor: p.blue,
                    showTopDivider: hasPhone || i > 0,
                    onTap: () => _copy(context, address, 'email'),
                    onMore: () => _tryLaunch(
                      context,
                      () => OttLauncher.sendEmail(address),
                      'ứng dụng Mail',
                    ),
                  ),
                if ((contact.jobTitle != null && contact.jobTitle!.isNotEmpty) ||
                    (contact.department != null &&
                        contact.department!.isNotEmpty))
                  _InfoRow(
                    label: 'công việc',
                    value: [
                      contact.jobTitle,
                      contact.department,
                    ].where((e) => e != null && e.isNotEmpty).join(' — '),
                    showTopDivider: hasPhone || hasEmail,
                  ),
                if (contact.officeLocation != null &&
                    contact.officeLocation!.isNotEmpty)
                  _InfoRow(
                    label: 'địa chỉ / nơi làm việc',
                    value: contact.officeLocation!,
                    showTopDivider: true,
                  ),
                ...() {
                  final rawNotes = contact.notes?.trim() ?? '';
                  if (rawNotes.isEmpty) return <Widget>[];
                  String? birthday;
                  final hiddenLines = <String>[];
                  for (final line in rawNotes.split('\n')) {
                    final trimmed = line.trim();
                    if (trimmed.isEmpty) continue;
                    if (birthday == null &&
                        trimmed.toLowerCase().startsWith('ngày sinh:')) {
                      birthday = trimmed.substring('ngày sinh:'.length).trim();
                    } else {
                      hiddenLines.add(line);
                    }
                  }
                  final hiddenText = hiddenLines.join('\n').trim();
                  return <Widget>[
                    if (birthday != null && birthday.isNotEmpty)
                      _InfoRow(
                        label: 'ngày sinh',
                        value: birthday,
                        showTopDivider: true,
                      ),
                    if (hiddenText.isNotEmpty)
                      _SensitiveNotesRow(
                        notesText: hiddenText,
                        onCopy: () => _copy(context, hiddenText, 'ghi chú'),
                      ),
                  ];
                }(),
              ],
            ),
          ),

          // 1-Tap Copy Contact Card & Pin VIP
          const SizedBox(height: 14),
          Container(
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border, width: 0.5),
            ),
            child: Column(
              children: [
                InkWell(
                  onTap: () => _copy(
                    context,
                    OttLauncher.formatContactCardText(contact),
                    'danh thiếp',
                  ),
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 13,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Chép danh thiếp',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.blue, fontSize: 14),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          CupertinoIcons.doc_on_doc,
                          size: 16,
                          color: p.blue,
                        ),
                      ],
                    ),
                  ),
                ),
                if (onEdit != null) ...[
                  Divider(height: 1, color: p.border),
                  Material(
                    color: Colors.transparent,
                    child: ListTile(
                      title: Text(
                        'Sửa liên hệ',
                        style: TextStyle(color: p.blue, fontSize: 14),
                      ),
                      trailing: Icon(
                        CupertinoIcons.pencil,
                        size: 16,
                        color: p.blue,
                      ),
                      onTap: onEdit,
                    ),
                  ),
                ],
                Divider(height: 1, color: p.border),
                Material(
                  color: Colors.transparent,
                  child: ListTile(
                    title: Text(
                      'Chia sẻ',
                      style: TextStyle(color: p.blue, fontSize: 14),
                    ),
                    trailing: Icon(
                      CupertinoIcons.share,
                      color: p.blue,
                      size: 18,
                    ),
                    onTap: () => shareContact(context, contact),
                  ),
                ),
                if (onToggleFavorite != null) ...[
                  Divider(height: 1, color: p.border),
                  InkWell(
                    onTap: onToggleFavorite,
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              isFavorite ? 'Bỏ ghim VIP' : 'Ghim vào hàng VIP',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: p.blue, fontSize: 14),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            isFavorite
                                ? CupertinoIcons.star_fill
                                : CupertinoIcons.star,
                            size: 16,
                            color: isFavorite
                                ? const Color(0xFFFF9500)
                                : p.blue,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          ConnectedApps(contact),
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
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: p.border, width: 0.5),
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

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.trailingText,
    this.showTopDivider = false,
    this.onTap,
    this.onMore,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final String? trailingText;
  final bool showTopDivider;
  final VoidCallback? onTap;
  final VoidCallback? onMore;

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
                      Text(
                        label,
                        style: TextStyle(color: p.muted, fontSize: 12),
                      ),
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
                if (onTap != null)
                  IconButton(
                    tooltip: 'Sao chép',
                    onPressed: onTap,
                    icon: Icon(
                      CupertinoIcons.doc_on_doc,
                      color: p.blue,
                      size: 18,
                    ),
                  ),
                if (onMore != null)
                  IconButton(
                    tooltip: trailingText ?? 'Gửi email',
                    onPressed: onMore,
                    icon: Icon(
                      trailingText == null
                          ? CupertinoIcons.mail
                          : CupertinoIcons.ellipsis,
                      color: p.blue,
                      size: 18,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SensitiveNotesRow extends StatefulWidget {
  const _SensitiveNotesRow({
    required this.notesText,
    required this.onCopy,
  });

  final String notesText;
  final VoidCallback onCopy;

  @override
  State<_SensitiveNotesRow> createState() => _SensitiveNotesRowState();
}

class _SensitiveNotesRowState extends State<_SensitiveNotesRow> {
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant _SensitiveNotesRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.notesText != widget.notesText) {
      _expanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: 1, color: p.border),
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'mã nv, nhãn & ghi chú',
                        style: TextStyle(color: p.muted, fontSize: 12),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: p.blueSoft,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _expanded
                                ? CupertinoIcons.eye_slash
                                : CupertinoIcons.eye,
                            size: 13,
                            color: p.blue,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _expanded ? 'Ẩn' : 'Hiện',
                            style: TextStyle(
                              color: p.blue,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (_expanded) ...[
                  const SizedBox(height: 8),
                  SelectableText(
                    widget.notesText,
                    style: TextStyle(
                      color: p.text,
                      fontSize: 13.5,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      minimumSize: Size.zero,
                      onPressed: widget.onCopy,
                      child: Text(
                        'Sao chép chi tiết',
                        style: TextStyle(
                          color: p.blue,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

