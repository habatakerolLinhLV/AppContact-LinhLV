import 'dart:io' show Platform, Process;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.latestVersion,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.releasePageUrl,
    this.assetName,
  });

  final String latestVersion;
  final String releaseNotes;
  final String downloadUrl;
  final String releasePageUrl;
  final String? assetName;
}

class UpdateService {
  UpdateService._();
  static final UpdateService instance = UpdateService._();

  static const String currentVersion = '5.7.0';
  static const String releasesRepo = 'habatakerolLinhLV/app_contact_releases';
  static const String updateJsonUrl =
      'https://raw.githubusercontent.com/$releasesRepo/main/update.json';
  static const String latestReleaseApi =
      'https://api.github.com/repos/$releasesRepo/releases/latest';

  static const _kAutoCheckUpdate = 'app_auto_check_update';
  static const _updaterChannel = MethodChannel('app_contact/updater');

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(minutes: 3),
      headers: const {'Accept': 'application/vnd.github+json'},
    ),
  );

  Future<bool> isAutoCheckEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kAutoCheckUpdate) ?? true;
  }

  Future<void> setAutoCheckEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kAutoCheckUpdate, enabled);
  }

  /// Compares semantic versions like "4.2.0" vs "v4.3.0".
  static bool isNewerVersion(String current, String latest) {
    final curParts = _parseVersion(current);
    final latParts = _parseVersion(latest);
    final len = curParts.length > latParts.length
        ? curParts.length
        : latParts.length;
    for (var i = 0; i < len; i++) {
      final c = i < curParts.length ? curParts[i] : 0;
      final l = i < latParts.length ? latParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }

  static List<int> _parseVersion(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
    return cleaned
        .split('.')
        .map((part) => int.tryParse(part.replaceAll(RegExp(r'[^\d]'), '')) ?? 0)
        .toList();
  }

  /// Checks `update.json` (for direct in-app APK download with % progress) first,
  /// falling back to GitHub Releases API. Returns `null` if already up to date.
  Future<AppUpdateInfo?> checkForUpdate() async {
    try {
      final jsonResp = await _dio.get(
        updateJsonUrl,
        options: Options(responseType: ResponseType.json),
      );
      final data = jsonResp.data is Map
          ? Map<String, dynamic>.from(jsonResp.data as Map)
          : null;
      if (data != null) {
        final version = (data['version'] as String? ?? '').trim();
        final apkUrl = (data['android_apk_url'] as String? ?? '').trim();
        final windowsZipUrl = (data['windows_zip_url'] as String? ?? '').trim();
        if (version.isNotEmpty) {
          if (!isNewerVersion(currentVersion, version)) return null;
          final releaseUrl =
              'https://github.com/$releasesRepo/releases/latest';
          String targetUrl = releaseUrl;
          String assetName = 'AppContact-v$version-arm64.apk';
          if (!kIsWeb && Platform.isAndroid && apkUrl.isNotEmpty) {
            targetUrl = apkUrl;
          } else if (!kIsWeb && Platform.isWindows && windowsZipUrl.isNotEmpty) {
            targetUrl = windowsZipUrl;
            assetName = 'AppContact-v$version-Windows.zip';
          }
          return AppUpdateInfo(
            latestVersion: version.startsWith('v') ? version : 'v$version',
            releaseNotes: (data['notes'] as String? ?? '').trim().isEmpty
                ? 'Cải thiện hiệu năng, độ ổn định và tính năng mới cho AppContact.'
                : (data['notes'] as String).trim(),
            downloadUrl: targetUrl,
            releasePageUrl: releaseUrl,
            assetName: assetName,
          );
        }
      }
    } catch (_) {
      // Fall back to GitHub Releases API below
    }

    final resp = await _dio.get(latestReleaseApi);
    final data = Map<String, dynamic>.from(resp.data as Map);

    final tagName = (data['tag_name'] as String? ?? '').trim();
    if (tagName.isEmpty || !isNewerVersion(currentVersion, tagName)) {
      return null;
    }

    final releaseUrl = (data['html_url'] as String?) ??
        'https://github.com/$releasesRepo/releases/latest';
    final notes = (data['body'] as String? ?? '').trim();
    final assets = (data['assets'] as List?) ?? const [];

    String? matchedUrl;
    String? matchedName;

    for (final raw in assets) {
      final a = Map<String, dynamic>.from(raw as Map);
      final name = (a['name'] as String? ?? '').toLowerCase();
      final url = a['browser_download_url'] as String?;
      if (url == null) continue;

      if (!kIsWeb && Platform.isAndroid && name.endsWith('.apk')) {
        if (name.contains('arm64')) {
          matchedUrl = url;
          matchedName = a['name'] as String?;
          break;
        }
        matchedUrl ??= url;
        matchedName ??= a['name'] as String?;
      } else if (!kIsWeb && Platform.isWindows && name.contains('windows')) {
        matchedUrl = url;
        matchedName = a['name'] as String?;
        break;
      } else if (!kIsWeb && Platform.isMacOS && name.contains('macos')) {
        matchedUrl = url;
        matchedName = a['name'] as String?;
        break;
      }
    }

    return AppUpdateInfo(
      latestVersion: tagName.startsWith('v') ? tagName : 'v$tagName',
      releaseNotes: notes.isEmpty
          ? 'Cải thiện hiệu năng, độ ổn định và tính năng mới cho AppContact.'
          : notes,
      downloadUrl: matchedUrl ?? releaseUrl,
      releasePageUrl: releaseUrl,
      assetName: matchedName,
    );
  }

  /// On Android: downloads the APK with live progress and launches the native Android installer.
  /// On Windows: downloads the `.zip` release with live progress and highlights it in Explorer.
  /// On other Desktop / iOS: opens the download URL in the system browser.
  Future<void> downloadAndInstall(
    AppUpdateInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    if (!kIsWeb && Platform.isAndroid && info.downloadUrl.endsWith('.apk')) {
      final cacheDir = await getTemporaryDirectory();
      final fileName = info.assetName ?? 'AppContact-update.apk';
      final savePath = p.join(cacheDir.path, fileName);

      await _dio.download(
        info.downloadUrl,
        savePath,
        onReceiveProgress: (received, total) {
          if (total > 0 && onProgress != null) {
            onProgress((received / total).clamp(0.0, 1.0));
          }
        },
      );

      await _updaterChannel.invokeMethod<bool>('installApk', {'path': savePath});
      return;
    }

    if (!kIsWeb && Platform.isWindows && info.downloadUrl.endsWith('.zip')) {
      final dir =
          await getDownloadsDirectory() ?? await getTemporaryDirectory();
      final fileName = info.assetName ?? 'AppContact-Windows-update.zip';
      final savePath = p.join(dir.path, fileName);

      await _dio.download(
        info.downloadUrl,
        savePath,
        onReceiveProgress: (received, total) {
          if (total > 0 && onProgress != null) {
            onProgress((received / total).clamp(0.0, 1.0));
          }
        },
      );

      await Process.run('explorer.exe', ['/select,', savePath]);
      return;
    }

    await launchUrl(
      Uri.parse(info.downloadUrl),
      mode: LaunchMode.externalApplication,
    );
  }
}
