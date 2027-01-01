import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/oauth_service.dart';
import '../../core/theme/apple_theme.dart';
import '../../core/update/update_service.dart';
import '../controllers/contact_controller.dart';
import 'update_dialog.dart';

Future<void> showAccountSignInSheet(
  BuildContext context,
  ContactController controller,
) {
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
  bool _showOAuthSetup = false;
  bool _showCustomOidc = false;
  bool _autoCheckUpdate = true;
  bool _checkingUpdate = false;

  late final TextEditingController _workEmailCtrl;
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

  Future<void> _checkForUpdateNow() async {
    setState(() => _checkingUpdate = true);
    try {
      final info = await UpdateService.instance.checkForUpdate();
      if (!mounted) return;
      if (info != null) {
        await showAppUpdateDialog(context, info);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Bạn đang dùng phiên bản mới nhất (v${UpdateService.currentVersion})',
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

  @override
  void dispose() {
    _workEmailCtrl.dispose();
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

  Future<void> _handleMicrosoftRealSignIn() async {
    await _saveCurrentConfig();
    if (_msClientCtrl.text.trim().isEmpty) {
      setState(() => _showOAuthSetup = true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Vui lòng dán Microsoft Application (Client) ID bên dưới để mở trang đăng nhập Microsoft 365 + 2FA.',
            ),
          ),
        );
      }
      return;
    }

    try {
      final msg = await widget.controller.signInMicrosoft(
        demo: false,
        emailHint: _workEmailCtrl.text.trim(),
      );
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Đăng nhập Microsoft 365 thất bại: $e')),
        );
      }
    }
  }

  Future<void> _handleGoogleRealSignIn() async {
    await _saveCurrentConfig();
    if (_googleClientCtrl.text.trim().isEmpty) {
      setState(() => _showOAuthSetup = true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Vui lòng dán Google OAuth Client ID bên dưới để mở trang đăng nhập Google + 2FA.',
            ),
          ),
        );
      }
      return;
    }

    try {
      final msg = await widget.controller.signInGoogle(
        demo: false,
        emailHint: _workEmailCtrl.text.trim(),
      );
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Đăng nhập Google thất bại: $e')),
        );
      }
    }
  }

  Future<void> _handleCustomDomainSignIn() async {
    await _saveCurrentConfig();
    if (_customAuthCtrl.text.trim().isEmpty ||
        _customTokenCtrl.text.trim().isEmpty ||
        _customClientCtrl.text.trim().isEmpty) {
      setState(() => _showCustomOidc = true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Vui lòng nhập Auth URL, Token URL và Client ID của hệ thống Domain (OIDC) bên dưới.',
            ),
          ),
        );
      }
      return;
    }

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
                              'Tài khoản cơ quan (Hỗ trợ 2FA)',
                              style: TextStyle(
                                color: p.text,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Microsoft 365 · Google Workspace · Domain OIDC (tự gia hạn phiên)',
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
                  const SizedBox(height: 16),

                  // Corporate Email Hint
                  Text(
                    'Email cơ quan của bạn (tự điền khi đăng nhập 2FA)',
                    style: TextStyle(
                      color: p.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  CupertinoTextField(
                    controller: _workEmailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    placeholder: 'vd: linh.lv4@seabank.com.vn hoặc ten@gmail.com',
                    style: TextStyle(color: p.text, fontSize: 14),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    onChanged: (val) {
                      final trimmed = val.trim();
                      if (trimmed.contains('@') &&
                          (_msTenantCtrl.text.isEmpty ||
                              _msTenantCtrl.text == 'common')) {
                        final domain = trimmed.split('@').last;
                        if (domain.contains('.') && domain != 'gmail.com') {
                          _msTenantCtrl.text = domain;
                        }
                      }
                    },
                  ),
                  const SizedBox(height: 14),

                  // 1. Microsoft 365
                  _ProviderCard(
                    title: 'Microsoft 365 / Entra ID',
                    subtitle: session.isMicrosoftSignedIn
                        ? '${session.microsoftEmail}${session.microsoftDemoMode ? " (Demo)" : " (Đã xác thực 2FA)"}'
                        : 'Đăng nhập Email + Mật khẩu + 2FA/MFA',
                    accentColor: const Color(0xFF0A84FF),
                    icon: CupertinoIcons.building_2_fill,
                    isSignedIn: session.isMicrosoftSignedIn,
                    onSignIn: _handleMicrosoftRealSignIn,
                    onSignOut: () => widget.controller.signOutMicrosoft(),
                  ),
                  const SizedBox(height: 10),

                  // 2. Google Workspace & Gmail
                  _ProviderCard(
                    title: 'Google Workspace & Gmail',
                    subtitle: session.isGoogleSignedIn
                        ? '${session.googleEmail}${session.googleDemoMode ? " (Demo)" : " (Đã xác thực 2FA)"}'
                        : 'Danh bạ cơ quan + Cá nhân + Gmail (2FA)',
                    accentColor: const Color(0xFF34C759),
                    icon: CupertinoIcons.globe,
                    isSignedIn: session.isGoogleSignedIn,
                    onSignIn: _handleGoogleRealSignIn,
                    onSignOut: () => widget.controller.signOutGoogle(),
                  ),
                  const SizedBox(height: 10),

                  // 3. Other Corporate Domain (OIDC / SSO)
                  _ProviderCard(
                    title: 'Tài khoản Domain khác (OIDC / SSO)',
                    subtitle: session.isCustomDomainSignedIn
                        ? '${session.customDomainEmail} (Đã xác thực 2FA)'
                        : 'Okta, Keycloak, Zoho, cổng nội bộ có 2FA',
                    accentColor: const Color(0xFFAF52DE),
                    icon: CupertinoIcons.lock_shield_fill,
                    isSignedIn: session.isCustomDomainSignedIn,
                    onSignIn: _handleCustomDomainSignIn,
                    onSignOut: () => widget.controller.signOutCustomDomain(),
                  ),
                  const SizedBox(height: 14),

                  // OAuth Client ID Setup Accordion (Microsoft & Google)
                  InkWell(
                    onTap: () =>
                        setState(() => _showOAuthSetup = !_showOAuthSetup),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Icon(
                            _showOAuthSetup
                                ? CupertinoIcons.chevron_down
                                : CupertinoIcons.chevron_right,
                            size: 15,
                            color: p.blue,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Cấu hình Client ID (Microsoft 365 & Google)',
                            style: TextStyle(
                              color: p.blue,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showOAuthSetup) ...[
                    const SizedBox(height: 8),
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
                            'Microsoft Entra ID (Redirect URI: http://localhost)',
                            style: TextStyle(
                              color: p.muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          CupertinoTextField(
                            controller: _msClientCtrl,
                            placeholder: 'Microsoft Application (Client) ID',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 8),
                          CupertinoTextField(
                            controller: _msTenantCtrl,
                            placeholder:
                                'Microsoft Tenant ID (vd: seabank.com.vn hoặc common)',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Google Cloud Console (Desktop OAuth Client ID)',
                            style: TextStyle(
                              color: p.muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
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
                            placeholder:
                                'Google Client Secret (tùy chọn, nếu tạo loại Desktop)',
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
                        ],
                      ),
                    ),
                  ],

                  // Custom OIDC Domain Setup Accordion
                  InkWell(
                    onTap: () =>
                        setState(() => _showCustomOidc = !_showCustomOidc),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Icon(
                            _showCustomOidc
                                ? CupertinoIcons.chevron_down
                                : CupertinoIcons.chevron_right,
                            size: 15,
                            color: p.muted,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Cấu hình Domain khác (OIDC / Okta / Keycloak / API nội bộ)',
                            style: TextStyle(color: p.muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showCustomOidc) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.background,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        children: [
                          CupertinoTextField(
                            controller: _customAuthCtrl,
                            placeholder: 'OIDC Authorization Endpoint URL',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 8),
                          CupertinoTextField(
                            controller: _customTokenCtrl,
                            placeholder: 'OIDC Token Endpoint URL',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 8),
                          CupertinoTextField(
                            controller: _customApiCtrl,
                            placeholder: 'Contacts Directory JSON API URL',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 8),
                          CupertinoTextField(
                            controller: _customClientCtrl,
                            placeholder: 'OIDC Client ID',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: CupertinoButton.filled(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              onPressed: () async {
                                await _saveCurrentConfig();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Đã lưu cấu hình Domain OIDC'),
                                    ),
                                  );
                                }
                              },
                              child: const Text(
                                'Lưu cấu hình Domain OIDC',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 14),
                  // Software Update Card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: p.background,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.border),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Cập nhật phần mềm (v${UpdateService.currentVersion})',
                                    style: TextStyle(
                                      color: p.text,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Tải & cài đặt bản mới tự động theo lựa chọn',
                                    style: TextStyle(color: p.muted, fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            CupertinoButton(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              color: p.elevated,
                              minimumSize: const Size(0, 32),
                              onPressed:
                                  _checkingUpdate ? null : _checkForUpdateNow,
                              child: _checkingUpdate
                                  ? const CupertinoActivityIndicator(radius: 8)
                                  : Text(
                                      'Kiểm tra',
                                      style: TextStyle(
                                        color: p.blue,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Divider(height: 1, color: p.border),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Tự động kiểm tra bản mới khi mở app',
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
                      ],
                    ),
                  ),

                  const SizedBox(height: 10),
                  Center(
                    child: CupertinoButton(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      onPressed: _enableDemoMode,
                      child: Text(
                        'Chưa có Client ID? Dùng thử dữ liệu mẫu (Demo)',
                        style: TextStyle(color: p.muted, fontSize: 12),
                      ),
                    ),
                  ),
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
    required this.isSignedIn,
    required this.onSignIn,
    required this.onSignOut,
  });

  final String title;
  final String subtitle;
  final Color accentColor;
  final IconData icon;
  final bool isSignedIn;
  final VoidCallback onSignIn;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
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
                Text(
                  title,
                  style: TextStyle(
                    color: p.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (isSignedIn)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              onPressed: onSignOut,
              child: Text(
                'Đăng xuất',
                style: TextStyle(color: p.red, fontSize: 13),
              ),
            )
          else
            CupertinoButton.filled(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: const Size(0, 32),
              onPressed: onSignIn,
              child: const Text('Đăng nhập', style: TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }
}
