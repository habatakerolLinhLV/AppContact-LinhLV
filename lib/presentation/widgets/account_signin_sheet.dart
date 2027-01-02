import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/oauth_service.dart';
import '../../core/theme/apple_theme.dart';
import '../../core/update/update_service.dart';
import '../../data/datasources/android_accounts_ds.dart';
import '../controllers/contact_controller.dart';
import 'phone_normalizer_sheet.dart';
import 'update_dialog.dart';
import 'upload_sync_sheet.dart';

part 'windows_settings.dart';

Future<void> showAccountSignInSheet(
  BuildContext context,
  ContactController controller,
) {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => _AccountSignInSheet(controller: controller),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _AccountSignInSheet(controller: controller),
  );
}

class _AccountSignInSheet extends StatefulWidget {
  const _AccountSignInSheet({required this.controller});
  final ContactController controller;

  @override
  State<_AccountSignInSheet> createState() => _AccountSignInSheetState();
}

class _AccountSignInSheetState extends State<_AccountSignInSheet> {
  int _tab = 0;
  int _provider = 0;
  String? _notice;
  bool _help = false;
  void _redraw(VoidCallback update) => setState(update);
  bool _showDevSettings = false;
  bool _autoCheckUpdate = true;
  bool _checkingUpdate = false;

  late final TextEditingController _workEmailCtrl;
  late final TextEditingController _portalUrlCtrl;
  late final TextEditingController _googleClientCtrl;
  late final TextEditingController _googleSecretCtrl;
  late final TextEditingController _msClientCtrl;
  late final TextEditingController _msTenantCtrl;

  late final TextEditingController _customAuthCtrl;
  late final TextEditingController _customTokenCtrl;
  late final TextEditingController _customApiCtrl;
  late final TextEditingController _customClientCtrl;

  @override
  void initState() {
    super.initState();
    final cfg = widget.controller.oauthConfig;
    _workEmailCtrl = TextEditingController(text: cfg.workEmailHint);
    _portalUrlCtrl = TextEditingController(text: widget.controller.portalUrl);
    _googleClientCtrl = TextEditingController(text: cfg.googleClientId);
    _googleSecretCtrl = TextEditingController(text: cfg.googleClientSecret);
    _msClientCtrl = TextEditingController(text: cfg.microsoftClientId);
    _msTenantCtrl = TextEditingController(text: cfg.microsoftTenantId);

    _customAuthCtrl = TextEditingController(text: cfg.customAuthEndpoint);
    _customTokenCtrl = TextEditingController(text: cfg.customTokenEndpoint);
    _customApiCtrl = TextEditingController(text: cfg.customContactsApiUrl);
    _customClientCtrl = TextEditingController(text: cfg.customClientId);

    UpdateService.instance.isAutoCheckEnabled().then((enabled) {
      if (mounted) setState(() => _autoCheckUpdate = enabled);
    });
  }

  @override
  void dispose() {
    _workEmailCtrl.dispose();
    _portalUrlCtrl.dispose();
    _googleClientCtrl.dispose();
    _googleSecretCtrl.dispose();
    _msClientCtrl.dispose();
    _msTenantCtrl.dispose();
    _customAuthCtrl.dispose();
    _customTokenCtrl.dispose();
    _customApiCtrl.dispose();
    _customClientCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveCurrentConfig() async {
    await widget.controller.saveOAuthConfig(
      OAuthConfig(
        googleClientId: _googleClientCtrl.text,
        googleClientSecret: _googleSecretCtrl.text,
        microsoftClientId: _msClientCtrl.text,
        microsoftTenantId: _msTenantCtrl.text,
        workEmailHint: _workEmailCtrl.text,
        customAuthEndpoint: _customAuthCtrl.text,
        customTokenEndpoint: _customTokenCtrl.text,
        customContactsApiUrl: _customApiCtrl.text,
        customClientId: _customClientCtrl.text,
      ),
    );
  }

  bool _connecting = false;
  String? _inlineError;

  Future<void> _runConnect(Future<String> Function() action) async {
    if (_connecting) return;
    setState(() {
      _connecting = true;
      _inlineError = null;
    });
    try {
      final msg = await action();
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), duration: const Duration(seconds: 6)),
        );
      }
    } on CloudAuthNotConfigured catch (e) {
      if (mounted) {
        setState(() {
          _showDevSettings = true;
          _inlineError =
              'Trên máy tính (PC), cần nhập ${e.provider} Client ID 1 lần vào mục "Cấu hình kỹ thuật (IT Admin)" ở bên dưới rồi bấm kết nối lại. (Hoặc dùng nút Upload & Đồng bộ CSV/XLSX).';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _inlineError = 'Chưa kết nối được: $e';
        });
      }
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _handleMicrosoftSignIn() async {
    await _saveCurrentConfig();
    await _runConnect(
      () => widget.controller.connectMicrosoft(
        emailHint: _workEmailCtrl.text.trim(),
      ),
    );
  }

  Future<void> _handleGoogleSignIn() async {
    await _saveCurrentConfig();
    await _runConnect(
      () => widget.controller.connectGoogle(
        emailHint: _workEmailCtrl.text.trim(),
      ),
    );
  }

  String _accountSubtitle({
    required bool cloudSignedIn,
    required String? cloudEmail,
    required bool demo,
    required List<DeviceAccount> deviceAccs,
    required String idleText,
  }) {
    final parts = <String>[];
    if (cloudSignedIn && cloudEmail != null) {
      parts.add('$cloudEmail${demo ? " (Demo)" : ""}');
    }
    for (final a in deviceAccs) {
      if (a.name != cloudEmail) parts.add('${a.name} · ${a.contactCount}');
    }
    return parts.isEmpty ? idleText : parts.join('  ·  ');
  }

  Future<void> _handleCustomDomainSignIn() async {
    await _saveCurrentConfig();
    try {
      final msg = await widget.controller.signInCustomDomain(
        emailHint: _workEmailCtrl.text.trim(),
      );
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Đăng nhập Domain OIDC thất bại: $e')),
        );
      }
    }
  }

  Future<void> _checkForUpdateNow() async {
    setState(() => _checkingUpdate = true);
    try {
      final info = await UpdateService.instance.checkForUpdate();
      if (!mounted) return;
      if (info != null) {
        await showAppUpdateDialog(context, info);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Bạn đang dùng phiên bản mới nhất (v${UpdateService.currentVersion})',
            ),
            action: SnackBarAction(
              label: 'Mở GitHub',
              onPressed: () {
                launchUrl(
                  Uri.parse(
                    'https://github.com/${UpdateService.releasesRepo}/releases/latest',
                  ),
                  mode: LaunchMode.externalApplication,
                );
              },
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không thể kiểm tra cập nhật: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _enableDemoMode() async {
    final msg = await widget.controller.signInMicrosoft(
      demo: true,
      emailHint: _workEmailCtrl.text.trim().isNotEmpty
          ? _workEmailCtrl.text.trim()
          : 'demo@coquan.onmicrosoft.com',
    );
    if (mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final session = widget.controller.session;
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
          return _windowsSettings(p);
        }
        return Container(
          constraints: const BoxConstraints(maxWidth: 520),
          margin: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          decoration: BoxDecoration(
            color: p.window,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            border: Border.all(color: p.border),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: p.border,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tài khoản & Cài đặt',
                              style: TextStyle(
                                color: p.text,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Kết nối 1 chạm như Google Danh bạ · Mật khẩu + 2FA',
                              style: TextStyle(color: p.muted, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text('Xong', style: TextStyle(color: p.blue)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Theme Switcher
                  SizedBox(
                    width: double.infinity,
                    child: CupertinoSlidingSegmentedControl<ThemeMode>(
                      groupValue: widget.controller.themeMode,
                      children: const {
                        ThemeMode.system: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Text('Hệ thống', style: TextStyle(fontSize: 13)),
                        ),
                        ThemeMode.light: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Text('Sáng', style: TextStyle(fontSize: 13)),
                        ),
                        ThemeMode.dark: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Text('Tối', style: TextStyle(fontSize: 13)),
                        ),
                      },
                      onValueChanged: (mode) {
                        if (mode != null) widget.controller.setThemeMode(mode);
                      },
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Expanded Apple Inset Settings: Font Size, Dual SIM, Swipe, Display
                  Container(
                    decoration: BoxDecoration(
                      color: p.background,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.border, width: 0.5),
                    ),
                    child: Column(
                      children: [
                        _SettingSegmentRow<double>(
                          label: 'Cỡ chữ',
                          value: _nearestFontStep(widget.controller.fontScale),
                          options: {
                            0.9: 'Nhỏ',
                            1.0: 'Chuẩn',
                            1.15: 'Lớn',
                            1.3: 'Rất lớn',
                          },
                          onChanged: widget.controller.setFontScale,
                        ),
                        Divider(height: 0.5, color: p.border),
                        _SettingSegmentRow<int>(
                          label: 'SIM mặc định',
                          value: widget.controller.defaultSimIndex ?? -1,
                          options: const {
                            -1: 'Hỏi',
                            0: 'SIM 1',
                            1: 'SIM 2',
                          },
                          onChanged: (v) => widget.controller.setDefaultSimIndex(
                            v < 0 ? null : v,
                          ),
                        ),
                        Divider(height: 0.5, color: p.border),
                        _SettingSegmentRow<String>(
                          label: 'Vuốt Trái → Phải',
                          value: widget.controller.swipeRightAction,
                          options: const {
                            'call': 'Gọi',
                            'zalo': 'Zalo',
                            'whatsapp': 'WA',
                            'sms': 'SMS',
                            'email': 'Mail',
                          },
                          onChanged: widget.controller.setSwipeRightAction,
                        ),
                        Divider(height: 0.5, color: p.border),
                        _SettingSegmentRow<String>(
                          label: 'Vuốt Phải → Trái',
                          value: widget.controller.swipeLeftAction,
                          options: const {
                            'favorite': 'VIP ★',
                            'sms': 'SMS',
                            'zalo': 'Zalo',
                            'whatsapp': 'WA',
                            'email': 'Mail',
                          },
                          onChanged: widget.controller.setSwipeLeftAction,
                        ),
                        Divider(height: 0.5, color: p.border),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Cổng Cơ quan Online (Outlook / Portal)',
                                style: TextStyle(color: p.muted, fontSize: 12),
                              ),
                              const SizedBox(height: 6),
                              CupertinoTextField(
                                controller: _portalUrlCtrl,
                                placeholder: 'https://outlook.office.com/people',
                                keyboardType: TextInputType.url,
                                style: TextStyle(color: p.blue, fontSize: 13),
                                padding: const EdgeInsets.all(9),
                                onChanged: widget.controller.setPortalUrl,
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 0.5, color: p.border),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Gọi thẳng 1 chạm (không qua trình quay số)',
                                style: TextStyle(color: p.text, fontSize: 13),
                              ),
                              CupertinoSwitch(
                                value: widget.controller.directCallEnabled,
                                activeTrackColor: p.blue,
                                onChanged:
                                    widget.controller.setDirectCallEnabled,
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 0.5, color: p.border),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Ẩn số lạ chưa lưu tên',
                                style: TextStyle(color: p.text, fontSize: 13),
                              ),
                              CupertinoSwitch(
                                value: widget.controller.hideUnnamedContacts,
                                activeTrackColor: p.blue,
                                onChanged:
                                    widget.controller.setHideUnnamedContacts,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_inlineError != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: p.red.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: p.red.withValues(alpha: 0.35),
                          width: 0.8,
                        ),
                      ),
                      child: Text(
                        _inlineError!,
                        style: TextStyle(
                          color: p.red,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],

                  // Clean 1-Tap Connect Cards — like Google Contacts
                  _ProviderCard(
                    title: 'Microsoft 365 / Outlook',
                    subtitle: _accountSubtitle(
                      cloudSignedIn: session.isMicrosoftSignedIn,
                      cloudEmail: session.microsoftEmail,
                      demo: session.microsoftDemoMode,
                      deviceAccs: widget.controller.deviceMicrosoftAccounts,
                      idleText: 'Email cơ quan · Mật khẩu · 2FA',
                    ),
                    accentColor: const Color(0xFF0A84FF),
                    icon: CupertinoIcons.building_2_fill,
                    isCloudSignedIn: session.isMicrosoftSignedIn,
                    isDeviceLinked:
                        widget.controller.deviceMicrosoftAccounts.isNotEmpty,
                    busy: _connecting,
                    onConnect: _handleMicrosoftSignIn,
                    onResync: () => _runConnect(
                      widget.controller.resyncDeviceAccounts,
                    ),
                    onSignOut: () => widget.controller.signOutMicrosoft(),
                  ),
                  const SizedBox(height: 10),

                  _ProviderCard(
                    title: 'Google',
                    subtitle: _accountSubtitle(
                      cloudSignedIn: session.isGoogleSignedIn,
                      cloudEmail: session.googleEmail,
                      demo: session.googleDemoMode,
                      deviceAccs: widget.controller.deviceGoogleAccounts,
                      idleText: 'Gmail · Google Workspace · 2FA',
                    ),
                    accentColor: const Color(0xFF34C759),
                    icon: CupertinoIcons.globe,
                    isCloudSignedIn: session.isGoogleSignedIn,
                    isDeviceLinked:
                        widget.controller.deviceGoogleAccounts.isNotEmpty,
                    busy: _connecting,
                    onConnect: _handleGoogleSignIn,
                    onResync: () => _runConnect(
                      widget.controller.resyncDeviceAccounts,
                    ),
                    onSignOut: () => widget.controller.signOutGoogle(),
                  ),
                  if (AndroidAccountsBridge.isSupported) ...[
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          minimumSize: const Size(0, 30),
                          onPressed: () async {
                            Navigator.of(context).pop();
                            await widget.controller.openAddAnyAccount();
                          },
                          child: Text(
                            '+ Thêm tài khoản khác',
                            style: TextStyle(color: p.blue, fontSize: 12),
                          ),
                        ),
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          minimumSize: const Size(0, 30),
                          onPressed: () async {
                            Navigator.of(context).pop();
                            await widget.controller.openAccountSyncSettings();
                          },
                          child: Text(
                            'Quản lý đồng bộ',
                            style: TextStyle(color: p.muted, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),

                  // 1-Tap Import File & Check Update side-by-side
                  Row(
                    children: [
                      Expanded(
                        child: CupertinoButton(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                          color: p.background,
                          borderRadius: BorderRadius.circular(14),
                          onPressed: () =>
                              showUploadSyncSheet(context, widget.controller),
                          child: Text(
                            'Upload & Đồng bộ',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.text,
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
                            vertical: 12,
                          ),
                          color: p.background,
                          borderRadius: BorderRadius.circular(14),
                          onPressed:
                              _checkingUpdate ? null : _checkForUpdateNow,
                          child: _checkingUpdate
                              ? const CupertinoActivityIndicator(radius: 8)
                              : Text(
                                  'Cập nhật (v${UpdateService.currentVersion})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.blue,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 11,
                      ),
                      color: p.background,
                      borderRadius: BorderRadius.circular(14),
                      onPressed: () => showPhoneNormalizerSheet(
                        context,
                        widget.controller,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            CupertinoIcons.phone_badge_plus,
                            size: 16,
                            color: p.blue,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Chuẩn hoá SĐT (+84 / 11→10 số VN)',
                            style: TextStyle(
                              color: p.text,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Vietnamese Sort Mode Toggle: Tên (Anh, Bình) vs Họ (Nguyễn)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: p.background,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.border, width: 0.5),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Sắp xếp & chia chữ cái A–Z',
                            style: TextStyle(color: p.text, fontSize: 13),
                          ),
                        ),
                        CupertinoSlidingSegmentedControl<bool>(
                          groupValue: widget.controller.sortByFirstName,
                          backgroundColor: p.card,
                          thumbColor: p.blueSoft,
                          onValueChanged: (val) async {
                            if (val == null) return;
                            await widget.controller.setSortByFirstName(val);
                            if (mounted) setState(() {});
                          },
                          children: {
                            true: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              child: Text(
                                'Theo Tên',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: widget.controller.sortByFirstName
                                      ? p.blue
                                      : p.text,
                                ),
                              ),
                            ),
                            false: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              child: Text(
                                'Theo Họ',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: !widget.controller.sortByFirstName
                                      ? p.blue
                                      : p.text,
                                ),
                              ),
                            ),
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Compact 1-line Auto-Check Toggle
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: p.background,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.border, width: 0.5),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Tự kiểm tra cập nhật khi mở app',
                          style: TextStyle(color: p.text, fontSize: 13),
                        ),
                        CupertinoSwitch(
                          value: _autoCheckUpdate,
                          activeTrackColor: p.blue,
                          onChanged: (val) async {
                            setState(() => _autoCheckUpdate = val);
                            await UpdateService.instance
                                .setAutoCheckEnabled(val);
                          },
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 8),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    onPressed: () {
                      launchUrl(
                        Uri.parse(
                          'https://github.com/${UpdateService.releasesRepo}/releases/latest',
                        ),
                        mode: LaunchMode.externalApplication,
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: p.background,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.border, width: 0.5),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            CupertinoIcons.arrow_up_right_square,
                            size: 16,
                            color: p.blue,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Link tải GitHub Releases',
                              style: TextStyle(
                                color: p.blue,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          Icon(
                            CupertinoIcons.chevron_forward,
                            size: 14,
                            color: p.muted,
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),
                  // Discreet Developer / IT Admin Settings (Hidden by default)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      GestureDetector(
                        onTap: () => setState(
                          () => _showDevSettings = !_showDevSettings,
                        ),
                        child: Text(
                          _showDevSettings
                              ? 'Ẩn cài đặt nhà phát triển ▴'
                              : 'Cài đặt nhà phát triển / OIDC ▾',
                          style: TextStyle(color: p.muted, fontSize: 12),
                        ),
                      ),
                      GestureDetector(
                        onTap: _enableDemoMode,
                        child: Text(
                          'Dữ liệu mẫu (Demo)',
                          style: TextStyle(color: p.blue, fontSize: 12),
                        ),
                      ),
                    ],
                  ),

                  if (_showDevSettings) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.background,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Cấu hình OAuth Client ID (chỉ dành cho nhà phát triển / IT)',
                            style: TextStyle(
                              color: p.muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          CupertinoTextField(
                            controller: _workEmailCtrl,
                            placeholder: 'Email gợi ý (vd: linh.lv4@seabank.com.vn)',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 8),
                          CupertinoTextField(
                            controller: _msClientCtrl,
                            placeholder: 'Microsoft Application (Client) ID',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 8),
                          CupertinoTextField(
                            controller: _msTenantCtrl,
                            placeholder: 'Microsoft Tenant (mặc định: common)',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 8),
                          CupertinoTextField(
                            controller: _googleClientCtrl,
                            placeholder: 'Google OAuth Client ID',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 8),
                          CupertinoTextField(
                            controller: _googleSecretCtrl,
                            obscureText: true,
                            placeholder: 'Google Client Secret (tùy chọn)',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: CupertinoButton(
                                  padding: const EdgeInsets.symmetric(vertical: 9),
                                  color: p.elevated,
                                  onPressed: () => launchUrl(
                                    Uri.parse('https://entra.microsoft.com/'),
                                    mode: LaunchMode.externalApplication,
                                  ),
                                  child: Text(
                                    'Entra ID',
                                    style: TextStyle(color: p.text, fontSize: 12),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: CupertinoButton(
                                  padding: const EdgeInsets.symmetric(vertical: 9),
                                  color: p.elevated,
                                  onPressed: () => launchUrl(
                                    Uri.parse(
                                      'https://console.cloud.google.com/apis/credentials',
                                    ),
                                    mode: LaunchMode.externalApplication,
                                  ),
                                  child: Text(
                                    'Google Cloud',
                                    style: TextStyle(color: p.text, fontSize: 12),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: CupertinoButton.filled(
                                  padding: const EdgeInsets.symmetric(vertical: 9),
                                  onPressed: () async {
                                    await _saveCurrentConfig();
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text('Đã lưu cấu hình OAuth'),
                                        ),
                                      );
                                    }
                                  },
                                  child: const Text(
                                    'Lưu',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Divider(height: 1, color: p.border),
                          const SizedBox(height: 10),
                          Text(
                            'Domain OIDC khác (Okta / Keycloak / API nội bộ)',
                            style: TextStyle(
                              color: p.muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          CupertinoTextField(
                            controller: _customAuthCtrl,
                            placeholder: 'OIDC Authorization Endpoint URL',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 6),
                          CupertinoTextField(
                            controller: _customTokenCtrl,
                            placeholder: 'OIDC Token Endpoint URL',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 6),
                          CupertinoTextField(
                            controller: _customApiCtrl,
                            placeholder: 'Contacts Directory JSON API URL',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 6),
                          CupertinoTextField(
                            controller: _customClientCtrl,
                            placeholder: 'OIDC Client ID',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: CupertinoButton(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              color: p.elevated,
                              onPressed: session.isCustomDomainSignedIn
                                  ? () =>
                                      widget.controller.signOutCustomDomain()
                                  : _handleCustomDomainSignIn,
                              child: Text(
                                session.isCustomDomainSignedIn
                                    ? 'Đăng xuất ${session.customDomainEmail}'
                                    : 'Đăng nhập Domain OIDC',
                                style: TextStyle(color: p.blue, fontSize: 12),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.icon,
    required this.isCloudSignedIn,
    required this.isDeviceLinked,
    required this.busy,
    required this.onConnect,
    required this.onResync,
    required this.onSignOut,
  });

  final String title;
  final String subtitle;
  final Color accentColor;
  final IconData icon;
  final bool isCloudSignedIn;
  final bool isDeviceLinked;
  final bool busy;
  final VoidCallback onConnect;
  final VoidCallback onResync;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final connected = isCloudSignedIn || isDeviceLinked;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: accentColor, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.text,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (connected) ...[
                      const SizedBox(width: 6),
                      const Icon(
                        CupertinoIcons.checkmark_seal_fill,
                        size: 14,
                        color: Color(0xFF34C759),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: CupertinoActivityIndicator(radius: 9),
            )
          else if (isCloudSignedIn)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              onPressed: onSignOut,
              child: Text(
                'Đăng xuất',
                style: TextStyle(color: p.red, fontSize: 13),
              ),
            )
          else if (isDeviceLinked)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              onPressed: onResync,
              child: Text(
                'Đồng bộ',
                style: TextStyle(color: p.blue, fontSize: 13),
              ),
            )
          else
            CupertinoButton.filled(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              minimumSize: const Size(0, 32),
              onPressed: onConnect,
              child: const Text('Kết nối', style: TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }
}

double _nearestFontStep(double scale) {
  const steps = [0.9, 1.0, 1.15, 1.3];
  var best = 1.0;
  var diff = 99.0;
  for (final s in steps) {
    final d = (scale - s).abs();
    if (d < diff) {
      diff = d;
      best = s;
    }
  }
  return best;
}

class _SettingSegmentRow<T extends Object> extends StatelessWidget {
  const _SettingSegmentRow({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final control = CupertinoSlidingSegmentedControl<T>(
      groupValue: options.containsKey(value) ? value : options.keys.first,
      children: {
        for (final entry in options.entries)
          entry.key: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              entry.value,
              style: const TextStyle(fontSize: 11.5),
            ),
          ),
      },
      onValueChanged: (v) {
        if (v != null) onChanged(v);
      },
    );

    if (options.length > 3) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: TextStyle(color: p.text, fontSize: 13)),
            const SizedBox(height: 6),
            control,
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: p.text, fontSize: 13),
            ),
          ),
          control,
        ],
      ),
    );
  }
}
