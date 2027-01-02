import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme/apple_theme.dart';
import '../../core/utils/phone_normalizer.dart';
import '../controllers/contact_controller.dart';

Future<void> showPhoneNormalizerSheet(
  BuildContext context,
  ContactController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _PhoneNormalizerSheet(controller: controller),
  );
}

class _PhoneNormalizerSheet extends StatefulWidget {
  const _PhoneNormalizerSheet({required this.controller});

  final ContactController controller;

  @override
  State<_PhoneNormalizerSheet> createState() => _PhoneNormalizerSheetState();
}

class _PhoneNormalizerSheetState extends State<_PhoneNormalizerSheet> {
  PhoneFormatMode _formatMode = PhoneFormatMode.toZeroLocal;
  bool _convertVn11To10 = true;
  bool _cleanWhitespace = true;
  bool _dedupeWithin = true;
  bool _syncToGoogle = true;

  bool _applying = false;
  int _done = 0;
  int _total = 0;

  PhoneNormalizeOptions get _options => PhoneNormalizeOptions(
        formatMode: _formatMode,
        convertVn11To10: _convertVn11To10,
        cleanWhitespace: _cleanWhitespace,
        deduplicateWithinContact: _dedupeWithin,
      );

  Future<void> _apply(PhoneNormalizePreview preview) async {
    if (_applying || preview.isEmpty) return;
    setState(() {
      _applying = true;
      _done = 0;
      _total = preview.totalContacts;
    });
    final res = await widget.controller.applyPhoneNormalization(
      options: _options,
      syncToGoogle: _syncToGoogle,
      onProgress: (done, total) {
        if (!mounted) return;
        setState(() {
          _done = done;
          _total = total;
        });
      },
    );
    if (!mounted) return;
    setState(() => _applying = false);
    Navigator.of(context).pop();
    final parts = <String>['Đã chuẩn hoá ${res.localUpdated} liên hệ'];
    if (res.googleSynced > 0) {
      parts.add('đồng bộ ${res.googleSynced} lên Google');
    }
    if (res.deviceSynced > 0) {
      parts.add('cập nhật ${res.deviceSynced} trên tài khoản máy');
    }
    if (res.googleFailed > 0) {
      parts.add('${res.googleFailed} lỗi đồng bộ Google (hãy đăng nhập lại Google)');
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(parts.join(' • '))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final preview = widget.controller.previewPhoneNormalization(_options);
    final maxH = MediaQuery.of(context).size.height * 0.88;

    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: p.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Chuẩn hoá số điện thoại',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: p.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Chuyển +84 ⇄ 0, 11→10 số VN & gộp số trùng',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: p.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.of(context).pop(),
                    child: Icon(
                      CupertinoIcons.xmark_circle_fill,
                      color: p.muted,
                      size: 26,
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'ĐỊNH DẠNG MÃ QUỐC GIA',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: p.muted,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    CupertinoSlidingSegmentedControl<PhoneFormatMode>(
                      groupValue: _formatMode,
                      backgroundColor: p.background,
                      thumbColor: p.card,
                      onValueChanged: (val) {
                        if (val != null) setState(() => _formatMode = val);
                      },
                      children: {
                        PhoneFormatMode.keepCurrent: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Text(
                            'Giữ nguyên',
                            style: TextStyle(fontSize: 12.5, color: p.text),
                          ),
                        ),
                        PhoneFormatMode.toZeroLocal: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Text(
                            '0xxx (VN)',
                            style: TextStyle(fontSize: 12.5, color: p.text),
                          ),
                        ),
                        PhoneFormatMode.toPlus84: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Text(
                            '+84xxx',
                            style: TextStyle(fontSize: 12.5, color: p.text),
                          ),
                        ),
                      },
                    ),
                    const SizedBox(height: 14),
                    Container(
                      decoration: BoxDecoration(
                        color: p.background,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          _SwitchRow(
                            title: 'Đổi 11 số cũ → 10 số VN',
                            subtitle: '016x → 03x, 012x → 07x/08x, 018x → 05x',
                            value: _convertVn11To10,
                            onChanged: (v) =>
                                setState(() => _convertVn11To10 = v),
                            palette: p,
                          ),
                          Divider(height: 1, color: p.border),
                          _SwitchRow(
                            title: 'Xoá khoảng trắng & dấu gạch',
                            subtitle: '0985 035-187 → 0985035187',
                            value: _cleanWhitespace,
                            onChanged: (v) =>
                                setState(() => _cleanWhitespace = v),
                            palette: p,
                          ),
                          Divider(height: 1, color: p.border),
                          _SwitchRow(
                            title: 'Gộp số trùng trong cùng liên hệ',
                            subtitle: 'Trùng 0985... và +84985... chỉ giữ 1 số',
                            value: _dedupeWithin,
                            onChanged: (v) => setState(() => _dedupeWithin = v),
                            palette: p,
                          ),
                          if (widget.controller.session.isGoogleSignedIn &&
                              !widget.controller.session.googleDemoMode) ...[
                            Divider(height: 1, color: p.border),
                            _SwitchRow(
                              title: 'Đồng bộ trực tiếp lên Google',
                              subtitle: 'Cập nhật lại số mới lên Google Contacts',
                              value: _syncToGoogle,
                              onChanged: (v) =>
                                  setState(() => _syncToGoogle = v),
                              palette: p,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: p.background,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                preview.isEmpty
                                    ? 'Danh bạ đã chuẩn, không có thay đổi'
                                    : 'Sẽ cập nhật ${preview.totalContacts} liên hệ',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: preview.isEmpty
                                      ? p.muted
                                      : p.blue,
                                ),
                              ),
                              const Spacer(),
                              if (preview.totalConverted11To10 > 0)
                                _StatPill(
                                  label: '${preview.totalConverted11To10} số 11→10',
                                  color: CupertinoColors.activeOrange,
                                ),
                              if (preview.totalDeduped > 0) ...[
                                const SizedBox(width: 6),
                                _StatPill(
                                  label: 'Gộp ${preview.totalDeduped}',
                                  color: CupertinoColors.activeGreen,
                                ),
                              ],
                            ],
                          ),
                          if (!preview.isEmpty) ...[
                            const SizedBox(height: 10),
                            for (final item in preview.changes.take(6))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.contact.displayName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: p.text,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${item.oldPhones.join(', ')}  →  ${item.newPhones.join(', ')}',
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: p.muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (preview.changes.length > 6)
                              Text(
                                '... và ${preview.changes.length - 6} liên hệ khác',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.muted,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                    if (_applying) ...[
                      const SizedBox(height: 12),
                      LinearProgressIndicator(
                        value: _total > 0 ? _done / _total : null,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Đang chuẩn hoá $_done / $_total liên hệ...',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                    ],
                    const SizedBox(height: 16),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      color: preview.isEmpty ? p.border : p.blue,
                      borderRadius: BorderRadius.circular(14),
                      onPressed: preview.isEmpty || _applying
                          ? null
                          : () => _apply(preview),
                      child: Text(
                        preview.isEmpty
                            ? 'Không có số cần chuẩn hoá'
                            : 'Áp dụng cho ${preview.totalContacts} liên hệ',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    required this.palette,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final ApplePalette palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: palette.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12, color: palette.muted),
                ),
              ],
            ),
          ),
          CupertinoSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
