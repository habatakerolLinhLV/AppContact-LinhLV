part of 'account_signin_sheet.dart';

extension _WindowsSettings on _AccountSignInSheetState {
  ContactController get _ctrl => widget.controller;

  void _selectTab(int index) => _redraw(() {
    _tab = index;
    _help = false;
    _notice = null;
    _inlineError = null;
  });

  Future<void> _desktopAction(
    Future<void> Function() run,
    String message,
  ) async {
    if (_connecting) return;
    _redraw(() {
      _connecting = true;
      _help = false;
      _inlineError = null;
      _notice = message;
    });
    try {
      await run();
    } on CloudAuthNotConfigured catch (e) {
      _inlineError =
          'Chưa có Client ID cho ${e.provider}. Mở Nhà phát triển để cấu hình ứng dụng Windows.';
    } catch (e) {
      _inlineError = desktopAuthMessage(e);
    } finally {
      if (mounted)
        _redraw(() {
          _connecting = false;
          if (_inlineError != null) _notice = null;
        });
    }
  }

  void _login(int i) {
    _provider = i;
    _desktopAction(
      () async {
        if (i == 0) {
          await _ctrl.connectGoogle(emailHint: '');
        } else {
          await _ctrl.connectMicrosoft(
            emailHint: _ctrl.oauthConfig.workEmailHint.trim(),
          );
        }
        _notice =
            'Đã lưu tài khoản. ${_ctrl.syncWarning ?? "Đã đồng bộ danh bạ."}';
      },
      'Chọn tài khoản và cấp quyền trong trình duyệt. Sau đó quay lại AppContact.',
    );
  }

  Widget _windowsSettings(ApplePalette p) {
    const names = [
      'Tài khoản',
      'Danh bạ',
      'Đồng bộ',
      'Cập nhật',
      'Nhà phát triển',
    ];
    const glyphs = [
      CupertinoIcons.person_crop_circle,
      CupertinoIcons.book,
      CupertinoIcons.arrow_2_circlepath,
      CupertinoIcons.arrow_down_circle,
      CupertinoIcons.gear,
    ];
    final session = _ctrl.session;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final busy = _ctrl.isBackgroundSyncing || _ctrl.isLoading;
    final emails = [session.googleEmail, session.microsoftEmail];
    const services = ['Google', 'Microsoft 365'];
    Widget action(String title, VoidCallback? tap, {bool primary = false}) {
      final enabled = _connecting ? null : tap;
      return primary
          ? FilledButton(
              onPressed: enabled,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xff066ada),
                foregroundColor: Colors.white,
              ),
              child: Text(title),
            )
          : TextButton(onPressed: enabled, child: Text(title));
    }

    Widget row(
      String title,
      String subtitle,
      Widget trailing, {
      Widget? leading,
    }) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          if (leading != null) ...[leading, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: p.text,
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: TextStyle(color: p.muted, fontSize: 13),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          trailing,
        ],
      ),
    );
    Widget card(List<Widget> items) => Container(
      decoration: BoxDecoration(
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(16),
        color: p.card,
      ),
      child: Column(
        children: [
          for (int i = 0; i < items.length; i++) ...[
            if (i > 0) Divider(height: 1, color: p.border),
            items[i],
          ],
        ],
      ),
    );
    Widget note(String text, {bool error = false}) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: error ? p.red.withValues(alpha: .09) : p.sidebar,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: TextStyle(color: error ? p.red : p.text, height: 1.35),
      ),
    );
    Widget mark(int i) => Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(11),
      ),
      child: i == 0
          ? const Text(
              'G',
              style: TextStyle(
                fontSize: 25,
                fontWeight: FontWeight.w800,
                color: Color(0xff2563eb),
              ),
            )
          : SizedBox(
              width: 22,
              child: Wrap(
                spacing: 2,
                runSpacing: 2,
                children: [
                  for (final color in [
                    0xfff25022,
                    0xff7fba00,
                    0xff00a4ef,
                    0xffffb900,
                  ])
                    Container(width: 10, height: 10, color: Color(color)),
                ],
              ),
            ),
    );
    Widget provider(int i) {
      final email = emails[i];
      final demo = i == 0 ? session.googleDemoMode : session.microsoftDemoMode;
      return row(
        services[i],
        email == null
            ? (i == 0
                  ? 'Gmail · Google Workspace'
                  : 'Outlook · Tài khoản cơ quan')
            : '$email${demo ? " · Demo" : ""}',
        email == null
            ? action('Đăng nhập', () => _login(i), primary: true)
            : action(
                'Đăng xuất',
                () => _desktopAction(() async {
                  if (i == 0) {
                    await _ctrl.signOutGoogle();
                  } else {
                    await _ctrl.signOutMicrosoft();
                  }
                  _notice = 'Đã đăng xuất ${services[i]}.';
                }, 'Đang đăng xuất…'),
              ),
        leading: mark(i),
      );
    }

    void sync() => _desktopAction(() async {
      await _ctrl.syncNow();
      _notice = _ctrl.syncWarning ?? 'Đã đồng bộ danh bạ.';
    }, 'Đang đồng bộ…');
    Widget field(
      TextEditingController ctrl,
      String label, {
      bool secret = false,
    }) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: TextField(
        controller: ctrl,
        obscureText: secret,
        enableSuggestions: false,
        autocorrect: false,
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
      ),
    );
    Widget choices<T extends Object>(
      T selected,
      Map<T, String> labels,
      ValueChanged<T> change,
    ) => CupertinoSlidingSegmentedControl<T>(
      groupValue: selected,
      children: labels.map(
        (k, v) => MapEntry(
          k,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            child: Text(v, style: TextStyle(fontSize: 13, color: p.text)),
          ),
        ),
      ),
      onValueChanged: (v) {
        if (v != null) change(v);
      },
    );
    final contents = <Widget>[];
    switch (_tab) {
      case 0:
        contents.addAll([
          card([provider(0), provider(1)]),
          if (!_connecting && _inlineError == null && _notice == null)
            note(
              _help
                  ? 'Nếu trình duyệt đã xác thực, hãy quay lại đây để kiểm tra email. Nếu đã thấy email, mở Đồng bộ và thử lại. Nếu chưa có email, kiểm tra thông báo của ứng dụng và cấu hình Windows.'
                  : 'Đăng nhập qua trình duyệt mặc định. AppContact sẽ báo khi đã lưu tài khoản trên máy.',
            ),
          if (!_connecting && _inlineError == null && _notice == null)
            Align(
              alignment: Alignment.centerLeft,
              child: action(
                _help ? 'Thu gọn' : 'Đăng nhập xong nhưng chưa thấy tài khoản?',
                () => _redraw(() => _help = !_help),
              ),
            ),
        ]);
      case 1:
        contents.addAll([
          card([
            row(
              'Sắp xếp',
              'Nhóm theo chữ cái',
              choices(_ctrl.sortByFirstName, {
                true: 'Tên',
                false: 'Họ',
              }, _ctrl.setSortByFirstName),
            ),
            row(
              'Cỡ chữ',
              '',
              choices(_nearestFontStep(_ctrl.fontScale), {
                .9: 'Nhỏ',
                1.0: 'Vừa',
                1.15: 'Lớn',
                1.3: 'Rất lớn',
              }, _ctrl.setFontScale),
            ),
            row(
              'Ẩn số chưa lưu tên',
              '',
              Switch(
                value: _ctrl.hideUnnamedContacts,
                onChanged: _ctrl.setHideUnnamedContacts,
              ),
            ),
          ]),
          action(
            'Chuẩn hóa số điện thoại',
            () => showPhoneNormalizerSheet(context, _ctrl),
          ),
        ]);
      case 2:
        contents.addAll([
          card([
            for (int i = 0; i < 2; i++)
              row(
                services[i],
                emails[i] ?? 'Chưa kết nối',
                emails[i] == null
                    ? action('Kết nối', () => _login(i))
                    : const Icon(
                        CupertinoIcons.check_mark_circled_solid,
                        color: Colors.green,
                      ),
                leading: mark(i),
              ),
          ]),
          if (!_connecting)
            note(
              _ctrl.syncWarning ??
                  (busy
                      ? 'Đang xử lý…'
                      : _ctrl.lastSyncedAt == null
                      ? 'Chưa đồng bộ trong phiên này.'
                      : 'Lần đồng bộ gần nhất · ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(_ctrl.lastSyncedAt!))}'),
            ),
          Wrap(
            spacing: 10,
            children: [
              action('Đồng bộ ngay', busy ? null : sync, primary: true),
              action('Nhập tệp', () => showUploadSyncSheet(context, _ctrl)),
            ],
          ),
        ]);
      case 3:
        contents.add(
          card([
            row(
              'AppContact cho Windows',
              'Phiên bản ${UpdateService.currentVersion}',
              action(
                _checkingUpdate ? 'Đang kiểm tra…' : 'Kiểm tra',
                _checkingUpdate ? null : _checkForUpdateNow,
                primary: true,
              ),
            ),
            row(
              'Tự kiểm tra khi mở ứng dụng',
              '',
              Switch(
                value: _autoCheckUpdate,
                onChanged: (v) async {
                  await UpdateService.instance.setAutoCheckEnabled(v);
                  if (mounted) _redraw(() => _autoCheckUpdate = v);
                },
              ),
            ),
            row(
              'GitHub Releases',
              '',
              action(
                'Mở GitHub',
                () => launchUrl(
                  Uri.parse(
                    'https://github.com/${UpdateService.releasesRepo}/releases/latest',
                  ),
                  mode: LaunchMode.externalApplication,
                ),
              ),
            ),
          ]),
        );
      case 4:
        contents.addAll([
          choices(_provider, {
            0: 'Google',
            1: 'Microsoft 365',
            2: 'OIDC',
            3: 'Khác',
          }, (v) => _redraw(() => _provider = v)),
          Column(
            children: switch (_provider) {
              0 => [
                field(_googleClientCtrl, 'Google Desktop Client ID'),
                field(
                  _googleSecretCtrl,
                  'Client secret của ứng dụng Desktop',
                  secret: true,
                ),
              ],
              1 => [
                field(_msClientCtrl, 'Microsoft Application (client) ID'),
                field(_msTenantCtrl, 'Tenant ID · common'),
                field(_workEmailCtrl, 'Email cơ quan (tùy chọn)'),
              ],
              2 => [
                field(_customClientCtrl, 'Client ID'),
                field(_customAuthCtrl, 'Authorization URL'),
                field(_customTokenCtrl, 'Token URL'),
                field(_customApiCtrl, 'Contacts API URL'),
              ],
              _ => [
                field(_portalUrlCtrl, 'Cổng cơ quan'),
                action('Dữ liệu mẫu', _enableDemoMode),
              ],
            },
          ),
          Wrap(
            spacing: 8,
            children: [
              action(
                'Lưu cấu hình',
                () => _desktopAction(() async {
                  await _saveCurrentConfig();
                  await _ctrl.setPortalUrl(_portalUrlCtrl.text.trim());
                  if (mounted) _selectTab(0);
                  _notice = 'Đã lưu cấu hình. Chọn Đăng nhập để tiếp tục.';
                }, 'Đang lưu…'),
                primary: true,
              ),
              if (_provider == 2)
                action(
                  session.isCustomDomainSignedIn ? 'Đăng xuất' : 'Kết nối OIDC',
                  session.isCustomDomainSignedIn
                      ? _ctrl.signOutCustomDomain
                      : _handleCustomDomainSignIn,
                ),
            ],
          ),
        ]);
    }

    if (_connecting) contents.add(const LinearProgressIndicator());
    if (_inlineError != null) {
      contents.add(note(_inlineError!, error: true));
      if (_tab == 0 || _tab == 2)
        contents.add(
          Wrap(
            children: [
              action('Thử đăng nhập lại', () => _login(_provider)),
              action('Nhà phát triển', () => _selectTab(4)),
            ],
          ),
        );
    } else if (_notice != null) {
      contents.add(note(_notice!));
      if (!_connecting && _ctrl.syncWarning != null && _tab == 0)
        contents.add(action('Thử đồng bộ lại', sync));
    }
    return Dialog(
      backgroundColor: p.window,
      insetPadding: const EdgeInsets.all(12),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: SizedBox(
        width: 980,
        height: 560,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Icon(CupertinoIcons.person_2_fill, color: p.blue),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'AppContact',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: dark ? 'Sáng' : 'Tối',
                    icon: Icon(
                      dark ? CupertinoIcons.sun_max : CupertinoIcons.moon,
                    ),
                    onPressed: () => _ctrl.setThemeMode(
                      dark ? ThemeMode.light : ThemeMode.dark,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    icon: const Icon(CupertinoIcons.xmark),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.border),
            Expanded(
              child: LayoutBuilder(
                builder: (context, size) {
                  final compact = size.maxWidth < 850;
                  return Row(
                    children: [
                      Container(
                        width: compact ? 60 : 202,
                        color: p.sidebar,
                        padding: const EdgeInsets.all(8),
                        child: SingleChildScrollView(
                          child: Column(
                            children: [
                              for (int i = 0; i < names.length; i++)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 3,
                                  ),
                                  child: Tooltip(
                                    message: names[i],
                                    child: Material(
                                      color: i == _tab
                                          ? p.blueSoft
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(10),
                                        onTap: _connecting
                                            ? null
                                            : () => _selectTab(i),
                                        child: Padding(
                                          padding: const EdgeInsets.all(11),
                                          child: Row(
                                            children: [
                                              Icon(
                                                glyphs[i],
                                                size: 20,
                                                color: i == _tab
                                                    ? p.blue
                                                    : p.text,
                                              ),
                                              if (!compact) ...[
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Text(
                                                    names[i],
                                                    style: TextStyle(
                                                      color: i == _tab
                                                          ? p.blue
                                                          : p.text,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          key: ValueKey(_tab),
                          padding: EdgeInsets.all(
                            compact || size.maxHeight < 430 ? 14 : 24,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                names[_tab],
                                style: TextStyle(
                                  fontSize: 25,
                                  fontWeight: FontWeight.bold,
                                  color: p.text,
                                ),
                              ),
                              for (final item in contents) ...[
                                const SizedBox(height: 12),
                                item,
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
