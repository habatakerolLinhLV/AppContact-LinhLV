import 'dart:io' show Platform;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/update/update_service.dart';

Future<void> showAppUpdateDialog(
  BuildContext context,
  AppUpdateInfo info,
) {
  return showCupertinoDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _AppUpdateDialog(info: info),
  );
}

class _AppUpdateDialog extends StatefulWidget {
  const _AppUpdateDialog({required this.info});
  final AppUpdateInfo info;

  @override
  State<_AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<_AppUpdateDialog> {
  bool _isDownloading = false;
  double _progress = 0;
  String? _error;

  Future<void> _startUpdate() async {
    setState(() {
      _isDownloading = true;
      _progress = 0;
      _error = null;
    });

    try {
      await UpdateService.instance.downloadAndInstall(
        widget.info,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _error = 'Không thể tải bản cập nhật: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final supportsInAppDownload =
        !kIsWeb && (Platform.isAndroid || Platform.isWindows);

    return CupertinoAlertDialog(
      title: Text('Có bản cập nhật mới (${widget.info.latestVersion})'),
      content: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Phiên bản hiện tại: v${UpdateService.currentVersion}\n\n${widget.info.releaseNotes}',
              textAlign: TextAlign.left,
              style: const TextStyle(fontSize: 13),
            ),
            if (_isDownloading && supportsInAppDownload) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: _progress > 0 ? _progress : null,
                  minHeight: 6,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _progress > 0
                    ? 'Đang tải xuống... ${(_progress * 100).round()}%'
                    : 'Đang kết nối máy chủ tải về...',
                style: const TextStyle(fontSize: 12),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(
                  color: CupertinoColors.systemRed,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (!_isDownloading)
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Để sau'),
          ),
        if (!_isDownloading)
          CupertinoDialogAction(
            onPressed: () {
              launchUrl(
                Uri.parse(widget.info.releasePageUrl),
                mode: LaunchMode.externalApplication,
              );
            },
            child: const Text('Mở GitHub'),
          ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: _isDownloading ? null : _startUpdate,
          child: Text(_isDownloading ? 'Đang tải...' : 'Cập nhật ngay'),
        ),
      ],
    );
  }
}
