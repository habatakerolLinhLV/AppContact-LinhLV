import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/auth/oauth_service.dart';
import '../../core/theme/apple_theme.dart';
import '../controllers/contact_controller.dart';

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
  bool _showAdvanced = false;
  late final TextEditingController _googleClientCtrl;
  late final TextEditingController _msClientCtrl;
  late final TextEditingController _msTenantCtrl;

  @override
  void initState() {
    super.initState();
    final cfg = widget.controller.oauthConfig;
    _googleClientCtrl = TextEditingController(text: cfg.googleClientId);
    _msClientCtrl = TextEditingController(text: cfg.microsoftClientId);
    _msTenantCtrl = TextEditingController(text: cfg.microsoftTenantId);
  }

  @override
  void dispose() {
    _googleClientCtrl.dispose();
    _msClientCtrl.dispose();
    _msTenantCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleGoogleSignIn() async {
    try {
      final msg = await widget.controller.signInGoogle();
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

  Future<void> _handleMicrosoftSignIn() async {
    try {
      final msg = await widget.controller.signInMicrosoft();
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Đăng nhập Microsoft thất bại: $e')),
        );
      }
    }
  }

  Future<void> _saveAdvanced() async {
    await widget.controller.saveOAuthConfig(
      OAuthConfig(
        googleClientId: _googleClientCtrl.text,
        microsoftClientId: _msClientCtrl.text,
        microsoftTenantId: _msTenantCtrl.text,
      ),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã lưu cấu hình OAuth Client ID')),
      );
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
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Tài khoản cơ quan & Giao diện',
                            style: TextStyle(
                              color: p.text,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Đăng nhập 1 chạm để tự động tải danh bạ domain',
                            style: TextStyle(color: p.muted, fontSize: 12),
                          ),
                        ],
                      ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text('Xong', style: TextStyle(color: p.blue)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Theme Switcher (System / Light / Dark)
                  Text(
                    'Giao diện (Sáng / Tối)',
                    style: TextStyle(
                      color: p.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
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
                  const SizedBox(height: 18),

                  // Google Workspace Card
                  _ProviderCard(
                    title: 'Google Workspace & Gmail',
                    subtitle: session.isGoogleSignedIn
                        ? '${session.googleEmail}${session.googleDemoMode ? " (Demo)" : ""}'
                        : 'Đăng nhập bằng tài khoản Google cơ quan',
                    accentColor: const Color(0xFF34C759),
                    icon: CupertinoIcons.globe,
                    isSignedIn: session.isGoogleSignedIn,
                    onSignIn: _handleGoogleSignIn,
                    onSignOut: () => widget.controller.signOutGoogle(),
                  ),
                  const SizedBox(height: 10),

                  // Microsoft 365 Card
                  _ProviderCard(
                    title: 'Microsoft 365 / Entra ID',
                    subtitle: session.isMicrosoftSignedIn
                        ? '${session.microsoftEmail}${session.microsoftDemoMode ? " (Demo)" : ""}'
                        : 'Đăng nhập bằng tài khoản Microsoft cơ quan',
                    accentColor: const Color(0xFF0A84FF),
                    icon: CupertinoIcons.building_2_fill,
                    isSignedIn: session.isMicrosoftSignedIn,
                    onSignIn: _handleMicrosoftSignIn,
                    onSignOut: () => widget.controller.signOutMicrosoft(),
                  ),
                  const SizedBox(height: 14),

                  // Collapsible Advanced OAuth Client ID
                  InkWell(
                    onTap: () => setState(() => _showAdvanced = !_showAdvanced),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Icon(
                            _showAdvanced
                                ? CupertinoIcons.chevron_down
                                : CupertinoIcons.chevron_right,
                            size: 15,
                            color: p.muted,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Cấu hình OAuth Client ID thực tế (Tùy chọn)',
                            style: TextStyle(color: p.muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showAdvanced) ...[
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
                            'Để trống nếu muốn dùng Chế độ Demo. Nhập Client ID từ Google Cloud / Azure Entra ID để kết nối danh bạ thật của cơ quan.',
                            style: TextStyle(color: p.muted, fontSize: 12),
                          ),
                          const SizedBox(height: 10),
                          CupertinoTextField(
                            controller: _googleClientCtrl,
                            placeholder: 'Google OAuth Client ID',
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
                            placeholder: 'Microsoft Tenant ID (mặc định: common)',
                            style: TextStyle(color: p.text, fontSize: 13),
                            padding: const EdgeInsets.all(10),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: CupertinoButton.filled(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              onPressed: _saveAdvanced,
                              child: const Text(
                                'Lưu Client ID',
                                style: TextStyle(fontSize: 13),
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
