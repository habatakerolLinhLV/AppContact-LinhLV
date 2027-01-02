import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme/apple_theme.dart';
import '../../data/datasources/file_import_ds.dart';
import '../../domain/models/contact_model.dart';
import '../controllers/contact_controller.dart';

Future<void> showUploadSyncSheet(
  BuildContext context,
  ContactController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _UploadSyncSheet(controller: controller),
  );
}

class _UploadSyncSheet extends StatefulWidget {
  const _UploadSyncSheet({required this.controller});
  final ContactController controller;

  @override
  State<_UploadSyncSheet> createState() => _UploadSyncSheetState();
}

class _UploadSyncSheetState extends State<_UploadSyncSheet> {
  UploadDedupeResult? _result;
  bool _loadingFile = false;
  bool _syncing = false;
  int _doneCount = 0;
  int _totalCount = 0;
  int _previewTab = 0; // 0: new, 1: duplicates
  String? _statusMessage;
  String? _errorMessage;

  Future<void> _downloadSample() async {
    setState(() {
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final msg = await widget.controller.exportSampleUploadCsv();
      if (!mounted) return;
      setState(() => _statusMessage = msg);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Không thể tạo file mẫu: $e');
    }
  }

  Future<void> _pickFile() async {
    setState(() {
      _loadingFile = true;
      _errorMessage = null;
      _statusMessage = null;
    });
    try {
      final res = await widget.controller.pickAndAnalyzeUploadFile();
      if (!mounted) return;
      setState(() {
        _loadingFile = false;
        if (res != null) {
          _result = res;
          _previewTab = 0;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingFile = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _syncToGoogle() async {
    final res = _result;
    if (res == null || res.newContacts.isEmpty) return;

    setState(() {
      _syncing = true;
      _doneCount = 0;
      _totalCount = res.newContacts.length;
      _errorMessage = null;
      _statusMessage = null;
    });

    try {
      final count = await widget.controller.syncUploadedContactsToGoogle(
        res.newContacts,
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _doneCount = done;
            _totalCount = total;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _statusMessage =
            'Đã đẩy $count liên hệ mới lên Google Contacts (bỏ qua ${res.duplicates.length} liên hệ trùng).';
        _result = UploadDedupeResult(
          newContacts: const [],
          duplicates: res.duplicates,
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _errorMessage = e.toString().replaceFirst('Bad state: ', '');
      });
    }
  }

  Future<void> _saveLocalOnly() async {
    final res = _result;
    if (res == null || res.newContacts.isEmpty) return;
    setState(() {
      _syncing = true;
      _errorMessage = null;
    });
    try {
      await FileImportDataSource().saveImportedContacts(res.newContacts);
      await widget.controller.syncNow(silent: true);
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _statusMessage =
            'Đã lưu ${res.newContacts.length} liên hệ mới vào máy (bỏ qua ${res.duplicates.length} trùng).';
        _result = UploadDedupeResult(
          newContacts: const [],
          duplicates: res.duplicates,
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _errorMessage = 'Lỗi lưu danh bạ: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final res = _result;
    final googleEmail = widget.controller.session.googleEmail;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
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
              padding: const EdgeInsets.fromLTRB(18, 12, 14, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Upload & Đồng bộ Google',
                          style: TextStyle(
                            color: p.text,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          googleEmail != null
                              ? 'Google: $googleEmail'
                              : 'Chưa đăng nhập Google (vẫn xem lọc trùng & lưu máy được)',
                          style: TextStyle(color: p.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    onPressed: _syncing ? null : () => Navigator.of(context).pop(),
                    child: Text(
                      'Đóng',
                      style: TextStyle(
                        color: p.blue,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 0.5, color: p.border),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Step 1: Sample + Pick File
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: p.background,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: p.border, width: 0.5),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '1. TẢI FILE MẪU & CHỌN FILE (.CSV / .VCF)',
                            style: TextStyle(
                              color: p.muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: CupertinoButton(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 11,
                                  ),
                                  color: p.blueSoft,
                                  borderRadius: BorderRadius.circular(12),
                                  onPressed: _syncing ? null : _downloadSample,
                                  child: Text(
                                    'Tải file mẫu (.csv)',
                                    style: TextStyle(
                                      color: p.blue,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: CupertinoButton(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 11,
                                  ),
                                  color: p.blue,
                                  borderRadius: BorderRadius.circular(12),
                                  onPressed:
                                      (_loadingFile || _syncing) ? null : _pickFile,
                                  child: _loadingFile
                                      ? const CupertinoActivityIndicator(
                                          color: Colors.white,
                                          radius: 8,
                                        )
                                      : const Text(
                                          'Chọn file Upload',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '10 trường chuẩn Excel UTF-8: Họ tên · SĐT 1 · SĐT 2 · Email 1 · Email 2 · Công ty · Phòng ban · Chức vụ · Địa chỉ · Ghi chú.',
                            style: TextStyle(
                              color: p.muted,
                              fontSize: 11.5,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),

                    if (_statusMessage != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.green.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _statusMessage!,
                          style: TextStyle(
                            color: p.green,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],

                    if (_errorMessage != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.red.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _errorMessage!,
                          style: TextStyle(
                            color: p.red,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],

                    if (res != null) ...[
                      const SizedBox(height: 12),
                      // Step 2: Dedupe Stats
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: p.background,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: p.border, width: 0.5),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '2. KẾT QUẢ LỌC TRÙNG TỰ ĐỘNG',
                              style: TextStyle(
                                color: p.muted,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.4,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                _StatBox(
                                  label: 'Trong file',
                                  value: '${res.total}',
                                  color: p.text,
                                  palette: p,
                                ),
                                const SizedBox(width: 8),
                                _StatBox(
                                  label: 'Mới (Sẽ đẩy)',
                                  value: '${res.newContacts.length}',
                                  color: p.green,
                                  palette: p,
                                ),
                                const SizedBox(width: 8),
                                _StatBox(
                                  label: 'Trùng (Bỏ qua)',
                                  value: '${res.duplicates.length}',
                                  color: const Color(0xFFFF9500),
                                  palette: p,
                                ),
                              ],
                            ),
                            if (_syncing && _totalCount > 0) ...[
                              const SizedBox(height: 12),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value: _doneCount / _totalCount,
                                  minHeight: 6,
                                  color: p.blue,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Đang đẩy lên Google... $_doneCount/$_totalCount',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: p.blue,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                            if (res.newContacts.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: CupertinoButton.filled(
                                  onPressed: _syncing ? null : _syncToGoogle,
                                  child: Text(
                                    'Đẩy ${res.newContacts.length} liên hệ mới lên Google',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Center(
                                child: CupertinoButton(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  minimumSize: Size.zero,
                                  onPressed: _syncing ? null : _saveLocalOnly,
                                  child: Text(
                                    'Hoặc chỉ lưu offline vào máy',
                                    style: TextStyle(
                                      color: p.muted,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      const SizedBox(height: 12),
                      // Step 3: Preview Tabs
                      Row(
                        children: [
                          _PreviewTabChip(
                            label: 'Liên hệ mới (${res.newContacts.length})',
                            selected: _previewTab == 0,
                            palette: p,
                            onTap: () => setState(() => _previewTab = 0),
                          ),
                          const SizedBox(width: 8),
                          _PreviewTabChip(
                            label: 'Đã trùng · Bỏ qua (${res.duplicates.length})',
                            selected: _previewTab == 1,
                            palette: p,
                            onTap: () => setState(() => _previewTab = 1),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_previewTab == 0)
                        ...res.newContacts
                            .take(40)
                            .map((c) => _NewContactCard(contact: c, palette: p))
                      else
                        ...res.duplicates
                            .take(40)
                            .map((d) => _DuplicateCard(item: d, palette: p)),
                    ],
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

class _StatBox extends StatelessWidget {
  const _StatBox({
    required this.label,
    required this.value,
    required this.color,
    required this.palette,
  });

  final String label;
  final String value;
  final Color color;
  final ApplePalette palette;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.border, width: 0.5),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                color: color,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(color: palette.muted, fontSize: 11),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewTabChip extends StatelessWidget {
  const _PreviewTabChip({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final ApplePalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? palette.blue : palette.background,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: selected ? palette.blue : palette.border,
            width: 0.5,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : palette.muted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _NewContactCard extends StatelessWidget {
  const _NewContactCard({required this.contact, required this.palette});
  final AppContact contact;
  final ApplePalette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final org = [
      if (contact.department != null) contact.department!,
      if (contact.jobTitle != null) contact.jobTitle!,
    ].join(' · ');

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: p.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  contact.displayName,
                  style: TextStyle(
                    color: p.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: p.green.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  'Mới',
                  style: TextStyle(
                    color: p.green,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (contact.phones.isNotEmpty)
            Text(
              'SĐT: ${contact.phones.join(' · ')}',
              style: TextStyle(color: p.muted, fontSize: 12),
            ),
          if (contact.emails.isNotEmpty)
            Text(
              'Email: ${contact.emails.join(' · ')}',
              style: TextStyle(color: p.muted, fontSize: 12),
            ),
          if (org.isNotEmpty)
            Text(
              org,
              style: TextStyle(color: p.muted, fontSize: 12),
            ),
          if (contact.officeLocation != null)
            Text(
              'Địa chỉ: ${contact.officeLocation}',
              style: TextStyle(color: p.muted, fontSize: 12),
            ),
        ],
      ),
    );
  }
}

class _DuplicateCard extends StatelessWidget {
  const _DuplicateCard({required this.item, required this.palette});
  final DuplicateUploadItem item;
  final ApplePalette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: p.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.contact.displayName,
                  style: TextStyle(
                    color: p.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFFF9500).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: const Text(
                  'Bỏ qua',
                  style: TextStyle(
                    color: Color(0xFFFF9500),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            item.reason,
            style: TextStyle(color: p.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
