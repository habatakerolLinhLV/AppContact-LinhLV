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
  int _uploadMode = 1; // 0: Upload mới, 1: Upload bổ sung (Mới + Cập nhật thay đổi)
  int _doneCount = 0;
  int _totalCount = 0;
  int _previewTab = 0; // 0: new, 1: updates, 2: unchanged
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
          _previewTab = res.newContacts.isNotEmpty
              ? 0
              : (res.toUpdate.isNotEmpty ? 1 : 2);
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
    if (res == null) return;
    final updates =
        _uploadMode == 1 ? res.toUpdate : const <UpdateUploadItem>[];
    final total = res.newContacts.length + updates.length;
    if (total == 0) return;

    setState(() {
      _syncing = true;
      _doneCount = 0;
      _totalCount = total;
      _errorMessage = null;
      _statusMessage = null;
    });

    try {
      final summary = await widget.controller.syncUploadedContactsToGoogle(
        newContacts: res.newContacts,
        toUpdate: updates,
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
            'Đã đồng bộ Google: thêm mới ${summary.created}, bổ sung/cập nhật ${summary.updated} (bỏ qua ${res.duplicates.length} giống hệt).';
        _result = UploadDedupeResult(
          newContacts: const [],
          toUpdate: _uploadMode == 1 ? const [] : res.toUpdate,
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
    if (res == null) return;
    final updates =
        _uploadMode == 1 ? res.toUpdate : const <UpdateUploadItem>[];
    final toSave = [
      ...res.newContacts,
      ...updates.map((u) => u.mergedContact),
    ];
    if (toSave.isEmpty) return;
    setState(() {
      _syncing = true;
      _errorMessage = null;
    });
    try {
      await FileImportDataSource().saveImportedContacts(toSave);
      await widget.controller.syncNow(silent: true);
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _statusMessage =
            'Đã lưu ${toSave.length} liên hệ vào máy (bỏ qua ${res.duplicates.length} giống hệt).';
        _result = UploadDedupeResult(
          newContacts: const [],
          toUpdate: _uploadMode == 1 ? const [] : res.toUpdate,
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
    final updateCount =
        (res != null && _uploadMode == 1) ? res.toUpdate.length : 0;
    final actionTotal = (res?.newContacts.length ?? 0) + updateCount;

    String actionLabel() {
      final n = res?.newContacts.length ?? 0;
      final u = updateCount;
      if (n > 0 && u > 0) return 'Upload mới $n & Bổ sung $u lên Google';
      if (u > 0) return 'Upload bổ sung $u liên hệ lên Google';
      return 'Upload mới $n liên hệ lên Google';
    }

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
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
                          'Upload & Cập nhật Google',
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
                            '1. CHỌN CHẾ ĐỘ & FILE (.CSV / .XLSX / .VCF)',
                            style: TextStyle(
                              color: p.muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: CupertinoSlidingSegmentedControl<int>(
                              groupValue: _uploadMode,
                              children: const {
                                0: Padding(
                                  padding: EdgeInsets.symmetric(vertical: 6),
                                  child: Text(
                                    'Upload mới',
                                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                1: Padding(
                                  padding: EdgeInsets.symmetric(vertical: 6),
                                  child: Text(
                                    'Upload bổ sung',
                                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                                  ),
                                ),
                              },
                              onValueChanged: _syncing
                                  ? (_) {}
                                  : (v) {
                                      if (v != null) setState(() => _uploadMode = v);
                                    },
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
                            'Hỗ trợ file xuất từ Google (contacts.csv), Excel (.xlsx) và .vcf với đầy đủ: Họ tên, Biệt danh, SĐT, Email, Công ty, Phòng ban, Chức vụ, Địa chỉ, Ngày sinh, Mã NV, Nhãn & Ghi chú.',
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
                      // Step 2: 3-Way Dedupe & Diff Stats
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
                              '2. PHÂN TÍCH MỚI & THAY ĐỔI THÔNG TIN',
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
                                  label: 'Mới hoàn toàn',
                                  value: '${res.newContacts.length}',
                                  color: p.green,
                                  palette: p,
                                ),
                                const SizedBox(width: 8),
                                _StatBox(
                                  label: 'Có thay đổi',
                                  value: '${res.toUpdate.length}',
                                  color: p.blue,
                                  palette: p,
                                ),
                                const SizedBox(width: 8),
                                _StatBox(
                                  label: 'Giống hệt',
                                  value: '${res.duplicates.length}',
                                  color: const Color(0xFFFF9500),
                                  palette: p,
                                ),
                              ],
                            ),
                            if (res.toUpdate.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text(
                                _uploadMode == 1
                                    ? 'Chế độ Upload bổ sung: sẽ cập nhật ${res.toUpdate.length} CBNV có thay đổi chức danh / phòng ban / thông tin.'
                                    : 'Chế độ Upload mới: đang bỏ qua ${res.toUpdate.length} liên hệ đã có (chuyển sang "Upload bổ sung" để cập nhật).',
                                style: TextStyle(
                                  color: _uploadMode == 1 ? p.blue : p.muted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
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
                                'Đang đồng bộ lên Google... $_doneCount/$_totalCount',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: p.blue,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                            if (actionTotal > 0) ...[
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: CupertinoButton.filled(
                                  onPressed: _syncing ? null : _syncToGoogle,
                                  child: Text(
                                    actionLabel(),
                                    style: const TextStyle(
                                      fontSize: 13.5,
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
                      // Step 3: 3 Preview Tabs
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _PreviewTabChip(
                              label: 'Mới (${res.newContacts.length})',
                              selected: _previewTab == 0,
                              palette: p,
                              onTap: () => setState(() => _previewTab = 0),
                            ),
                            const SizedBox(width: 8),
                            _PreviewTabChip(
                              label: 'Thay đổi (${res.toUpdate.length})',
                              selected: _previewTab == 1,
                              palette: p,
                              onTap: () => setState(() => _previewTab = 1),
                            ),
                            const SizedBox(width: 8),
                            _PreviewTabChip(
                              label: 'Giống hệt (${res.duplicates.length})',
                              selected: _previewTab == 2,
                              palette: p,
                              onTap: () => setState(() => _previewTab = 2),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_previewTab == 0)
                        ...res.newContacts
                            .take(40)
                            .map((c) => _NewContactCard(contact: c, palette: p))
                      else if (_previewTab == 1)
                        ...res.toUpdate
                            .take(40)
                            .map((u) => _UpdateContactCard(item: u, palette: p))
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

class _UpdateContactCard extends StatelessWidget {
  const _UpdateContactCard({required this.item, required this.palette});
  final UpdateUploadItem item;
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
        border: Border.all(color: p.blue.withValues(alpha: 0.35), width: 0.7),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.mergedContact.displayName,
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
                  color: p.blueSoft,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  'Cập nhật',
                  style: TextStyle(
                    color: p.blue,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          for (final ch in item.changes)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                '• $ch',
                style: TextStyle(
                  color: p.blue,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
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
