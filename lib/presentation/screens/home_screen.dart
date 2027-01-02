import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../core/theme/apple_theme.dart';
import '../../core/update/update_service.dart';
import '../../core/utils/ott_launcher.dart';
import '../../domain/models/contact_model.dart';
import '../controllers/contact_controller.dart';
import '../widgets/account_signin_sheet.dart';
import '../widgets/contact_avatar.dart';
import '../widgets/contact_entry.dart';
import '../widgets/contact_detail_view.dart';
import '../widgets/ott_icons.dart';
import '../widgets/phone_normalizer_sheet.dart';
import '../widgets/update_dialog.dart';
import '../widgets/upload_sync_sheet.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});
  final ContactController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ScrollController _mobileScrollCtrl = ScrollController();
  int _mobileTabIndex = 0;
  Future<void> _dial() async {
    FocusScope.of(context).unfocus();
    final c = await Navigator.push<AppContact>(
      context,
      CupertinoPageRoute(builder: (_) => DialPad(widget.controller)),
    );
    if (!mounted || c == null) return;
    if (MediaQuery.sizeOf(context).width < 840) {
      _openMobileDetail(context, c);
    } else {
      widget.controller.selectContact(c.id);
    }
  }

  final ValueNotifier<bool> _azGridOpen = ValueNotifier<bool>(false);
  final GlobalKey _listSliverKey = GlobalKey();
  Timer? _warningTimer;
  String? _lastShownWarning;
  bool _warningVisible = false;

  void _onSearchFocus() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(_onSearchFocus);
    _checkUpdateSilently();
  }

  Future<void> _checkUpdateSilently() async {
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    try {
      final enabled = await UpdateService.instance.isAutoCheckEnabled();
      if (!enabled || !mounted) return;
      final info = await UpdateService.instance.checkForUpdate();
      if (info != null && mounted) {
        await showAppUpdateDialog(context, info);
      }
    } catch (_) {
      // Silent background check never disrupts offline startup
    }
  }

  @override
  void dispose() {
    _warningTimer?.cancel();
    _azGridOpen.dispose();
    _searchFocusNode.removeListener(_onSearchFocus);
    _searchFocusNode.dispose();
    _searchCtrl.dispose();
    _mobileScrollCtrl.dispose();
    super.dispose();
  }

  /// O(1) jump to any A-Z section. The height above the list is read from the
  /// laid-out sliver, so banner, favourites and text size are all accounted for.
  void _jumpToLetter(String letter, FlatContactView view) {
    HapticFeedback.selectionClick();
    final scaler = MediaQuery.textScalerOf(context);
    final sectionOffset = view.letterOffset(
      letter,
      headerHeight: ContactController.headerHeightFor(scaler),
      rowHeight: ContactController.rowHeightFor(scaler),
    );
    final sliver = _listSliverKey.currentContext?.findRenderObject();
    if (sectionOffset == null ||
        sliver is! RenderSliver ||
        !_mobileScrollCtrl.hasClients) {
      return;
    }
    // Keep the section header below the pinned navigation bar.
    final pinnedBar =
        kMinInteractiveDimensionCupertino + MediaQuery.paddingOf(context).top;
    final target =
        (sliver.constraints.precedingScrollExtent +
                _listTopPadding +
                sectionOffset -
                pinnedBar)
            .clamp(0.0, _mobileScrollCtrl.position.maxScrollExtent);
    _mobileScrollCtrl.jumpTo(target);
  }

  static const double _listTopPadding = 4;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return ListenableBuilder(
      listenable: widget.controller,
      child: width < 840 ? _buildSearchBar(context) : null,
      builder: (context, searchBar) {
        final layout = width >= 840
            ? _buildDesktopLayout(context)
            : _buildMobileLayout(context, searchBar!);
        final warning = widget.controller.syncWarning;
        if (warning != null && warning != _lastShownWarning) {
          _lastShownWarning = warning;
          _warningVisible = true;
          _warningTimer?.cancel();
          _warningTimer = Timer(const Duration(seconds: 3), () {
            if (mounted) setState(() => _warningVisible = false);
          });
        } else if (warning == null && _lastShownWarning != null) {
          _lastShownWarning = null;
          _warningVisible = false;
          _warningTimer?.cancel();
        }
        if (!_warningVisible || warning == null) return layout;
        final p = ApplePalette.of(context);
        return Stack(
          children: [
            layout,
            Positioned(
              left: 16,
              right: 16,
              bottom: 74 + MediaQuery.paddingOf(context).bottom,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: GestureDetector(
                    onTap: () => setState(() => _warningVisible = false),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: p.elevated.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: p.border, width: 0.7),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x22000000),
                            blurRadius: 18,
                            offset: Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: Color(0xFFFF9500),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              warning,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: p.text,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            CupertinoIcons.xmark,
                            size: 13,
                            color: p.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  // ===================== macOS / DESKTOP 3-COLUMN LAYOUT =====================
  Widget _buildDesktopLayout(BuildContext context) {
    final p = ApplePalette.of(context);
    final ctrl = widget.controller;
    final list = ctrl.filteredContacts();
    final selected = ctrl.selectedContact;

    const sources = [
      'all',
      ContactSource.googleWorkspace,
      ContactSource.microsoft365,
      ContactSource.googlePersonal,
      ContactSource.device,
    ];

    return Scaffold(
      backgroundColor: p.window,
      body: Column(
        children: [
          // Crisp macOS Unified Toolbar (opaque for zero GPU blur overhead)
          Container(
            height: 54,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: p.sidebar,
              border: Border(bottom: BorderSide(color: p.border)),
            ),
            child: Row(
              children: [
                Text(
                  'AppContact',
                  style: TextStyle(
                    color: p.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '· ${list.length} liên hệ',
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
                const Spacer(),
                SizedBox(
                  width: 280,
                  height: 34,
                  child: CupertinoSearchTextField(
                    controller: _searchCtrl,
                    placeholder: 'Tìm tên, viết tắt (nmq), 4 số cuối...',
                    style: TextStyle(color: p.text, fontSize: 13),
                    onChanged: ctrl.setSearchQuery,
                  ),
                ),
                const SizedBox(width: 10),
                IconButton(
                  tooltip: 'Đổi Sáng / Tối',
                  icon: Icon(
                    Theme.of(context).brightness == Brightness.dark
                        ? CupertinoIcons.sun_max_fill
                        : CupertinoIcons.moon_fill,
                    size: 18,
                    color: p.muted,
                  ),
                  onPressed: () {
                    final isDark =
                        Theme.of(context).brightness == Brightness.dark;
                    ctrl.setThemeMode(
                      isDark ? ThemeMode.light : ThemeMode.dark,
                    );
                  },
                ),
                IconButton(
                  tooltip: 'Đồng bộ ngay',
                  icon: ctrl.isLoading
                      ? const CupertinoActivityIndicator(radius: 9)
                      : Icon(CupertinoIcons.refresh, size: 18, color: p.muted),
                  onPressed: ctrl.isLoading ? null : () => ctrl.syncNow(),
                ),
                const SizedBox(width: 4),
                CupertinoButton.filled(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 32),
                  onPressed: () => showAccountSignInSheet(context, ctrl),
                  child: Text(
                    (ctrl.session.hasAnyDomain || ctrl.isGoogleConnected || ctrl.isMicrosoftConnected)
                        ? 'Tài khoản'
                        : 'Đăng nhập Domain',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),

          // 3-Column Split View
          Expanded(
            child: Row(
              children: [
                // Column 1: macOS Sidebar
                Container(
                  width: 240,
                  decoration: BoxDecoration(
                    color: p.sidebar,
                    border: Border(right: BorderSide(color: p.border)),
                  ),
                  child: ListView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.all(12),
                    children: [
                      Material(
                        color: Colors.transparent,
                        child: ListTile(
                          leading: Icon(
                            CupertinoIcons.cloud_upload,
                            color: p.blue,
                          ),
                          title: Text(
                            'Upload & Đồng bộ',
                            style: TextStyle(
                              color: p.blue,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onTap: () => showUploadSyncSheet(context, ctrl),
                        ),
                      ),
                      Material(
                        color: Colors.transparent,
                        child: ListTile(
                          leading: const Icon(CupertinoIcons.doc_text),
                          title: const Text('Tải file mẫu (.csv)'),
                          onTap: () async {
                            final msg = await ctrl.exportSampleUploadCsv();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(msg)),
                              );
                            }
                          },
                        ),
                      ),
                      Material(
                        color: Colors.transparent,
                        child: ListTile(
                          leading: const Icon(CupertinoIcons.phone_badge_plus),
                          title: const Text('Chuẩn hoá SĐT (+84 / 10 số)'),
                          onTap: () => showPhoneNormalizerSheet(context, ctrl),
                        ),
                      ),
                      Material(
                        color: Colors.transparent,
                        child: ListTile(
                          leading: const Icon(Icons.person_add_outlined),
                          title: const Text('Thêm liên hệ'),
                          onTap: () => addPerson(context, ctrl),
                        ),
                      ),
                      Material(
                        color: Colors.transparent,
                        child: ListTile(
                          leading: const Icon(Icons.dialpad),
                          title: const Text('Bàn phím'),
                          onTap: _dial,
                        ),
                      ),
                      Material(
                        color: Colors.transparent,
                        child: ListTile(
                          leading: const Icon(CupertinoIcons.gear_solid),
                          title: const Text('Cài đặt & Cập nhật'),
                          onTap: () => showAccountSignInSheet(context, ctrl),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                        child: Text(
                          'DANH SÁCH',
                          style: TextStyle(
                            color: p.muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      ...sources.map((src) {
                        final active =
                            ctrl.sourceFilter == src &&
                            ctrl.departmentFilter == null;
                        return _SidebarItem(
                          label: ContactSource.label(src),
                          count: ctrl.countBySource(src),
                          dotColor: ContactSource.color(src),
                          active: active,
                          onTap: () => ctrl.setSourceFilter(src),
                        );
                      }),
                      if (ctrl.departments.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                          child: Text(
                            'PHÒNG BAN CƠ QUAN',
                            style: TextStyle(
                              color: p.muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        ...ctrl.departments.map((dept) {
                          return _SidebarItem(
                            label: dept,
                            count: ctrl.countByDepartment(dept),
                            active: ctrl.departmentFilter == dept,
                            onTap: () => ctrl.setDepartmentFilter(dept),
                          );
                        }),
                      ],
                    ],
                  ),
                ),

                // Column 2: Virtualized Contact List with fixed itemExtent
                Container(
                  width: 340,
                  decoration: BoxDecoration(
                    color: p.window,
                    border: Border(right: BorderSide(color: p.border)),
                  ),
                  child: Column(
                    children: [
                      if (ctrl.isBackgroundSyncing || ctrl.isLoading)
                        LinearProgressIndicator(
                          minHeight: 2,
                          color: p.blue,
                          backgroundColor: p.blueSoft,
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${list.length} liên hệ',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.muted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: GestureDetector(
                                onTap: () => ctrl.setSortByFirstName(
                                  !ctrl.sortByFirstName,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.blueSoft,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    ctrl.sortByFirstName
                                        ? 'Tên A–Z ⇄'
                                        : 'Họ A–Z ⇄',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: p.blue,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: list.isEmpty
                            ? _EmptyContactsView(
                                hasDomain:
                                    (ctrl.session.hasAnyDomain ||
                                    ctrl.isGoogleConnected ||
                                    ctrl.isMicrosoftConnected),
                                onSignIn: () =>
                                    showAccountSignInSheet(context, ctrl),
                              )
                            : ListView.builder(
                                physics: const BouncingScrollPhysics(),
                                padding: const EdgeInsets.all(8),
                                itemExtent: ContactController.rowHeightFor(
                                  MediaQuery.textScalerOf(context),
                                ),
                                addAutomaticKeepAlives: false,
                                cacheExtent: 900,
                                itemCount: list.length,
                                itemBuilder: (context, index) {
                                  final c = list[index];
                                  final active = selected?.id == c.id;
                                  return _DesktopContactRow(
                                    contact: c,
                                    selected: active,
                                    isFavorite: ctrl.isFavorite(c.id),
                                    onTap: () => ctrl.selectContact(c.id),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),

                // Column 3: Contact Detail Pane
                Expanded(
                  child: Container(
                    color: p.background,
                    child: selected == null
                        ? Center(
                            child: Text(
                              'Chọn một liên hệ để xem chi tiết',
                              style: TextStyle(color: p.muted, fontSize: 13),
                            ),
                          )
                        : ContactDetailView(
                            contact: selected,
                            isFavorite: ctrl.isFavorite(selected.id),
                            onToggleFavorite: () =>
                                ctrl.toggleFavorite(selected.id),
                            onEdit: () => editPerson(context, ctrl, selected),
                            enableHero: false,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ===================== iOS / MOBILE 120Hz ZERO-JANK LAYOUT =====================
  Widget _buildSearchBar(BuildContext context) {
    final p = ApplePalette.of(context);
    final ctrl = widget.controller;
    return SafeArea(
      top: false,
      bottom: false,
      minimum: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: CupertinoSearchTextField(
        controller: _searchCtrl,
        focusNode: _searchFocusNode,
        backgroundColor: p.card,
        borderRadius: BorderRadius.circular(24),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 13),
        placeholder: 'Tìm tên, viết tắt (tth, nmq), 4 số cuối...',
        style: TextStyle(color: p.text, fontSize: 16),
        onSubmitted: (value) => ctrl.recordRecentSearch(value),
        onSuffixTap: () {
          _searchCtrl.clear();
          ctrl.setSearchQuery('');
          _searchFocusNode.unfocus();
        },
        onChanged: (value) {
          if (_mobileScrollCtrl.hasClients && _mobileScrollCtrl.offset > 0) {
            _mobileScrollCtrl.jumpTo(0);
          }
          ctrl.setSearchQuery(value);
        },
      ),
    );
  }

  Widget _buildMobileLayout(BuildContext context, Widget searchBar) {
    final p = ApplePalette.of(context);
    final ctrl = widget.controller;
    final view = ctrl.flatView(domainOnly: _mobileTabIndex == 1);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final favorites = ctrl.searchQuery.isEmpty
        ? ctrl.favoriteContacts
        : const <AppContact>[];
    final showBanner = !(ctrl.session.hasAnyDomain || ctrl.isGoogleConnected || ctrl.isMicrosoftConnected) && ctrl.searchQuery.isEmpty;
    final showFavorites = favorites.isNotEmpty;

    final scaler = MediaQuery.textScalerOf(context);
    final headerHeight = ContactController.headerHeightFor(scaler);

    const pills = [
      'all',
      ContactSource.googleWorkspace,
      ContactSource.microsoft365,
      ContactSource.device,
    ];

    return Scaffold(
      backgroundColor: p.background,
      resizeToAvoidBottomInset: true,
      body: Column(
        children: [
          Expanded(
            child: (ctrl.searchQuery.isNotEmpty || _searchFocusNode.hasFocus)
                ? _buildMobileSearchStage(context, ctrl, scaler)
                : Stack(
              children: [
                CustomScrollView(
                  controller: _mobileScrollCtrl,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  cacheExtent: 900,
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  slivers: [
                    // Opaque Apple Sliver Navigation Bar (zero per-frame BackdropFilter GPU lag!)
                    CupertinoSliverNavigationBar(
                      backgroundColor: p.card,
                      border: Border(
                        bottom: BorderSide(color: p.border, width: 0.5),
                      ),
                      leading: CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => showAccountSignInSheet(context, ctrl),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              CupertinoIcons.gear_solid,
                              size: 18,
                              color: p.blue,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Cài đặt',
                              style: TextStyle(color: p.blue, fontSize: 15),
                            ),
                          ],
                        ),
                      ),
                      largeTitle: Text(
                        _mobileTabIndex == 1 ? 'Cơ quan Online' : 'Danh bạ',
                        style: TextStyle(color: p.text),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(34, 36),
                            onPressed: () => addPerson(context, ctrl),
                            child: Icon(
                              CupertinoIcons.add,
                              color: p.blue,
                              semanticLabel: 'Thêm liên hệ',
                            ),
                          ),
                          CupertinoButton(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: const Size(0, 30),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              final isDark =
                                  Theme.of(context).brightness ==
                                  Brightness.dark;
                              ctrl.setThemeMode(
                                isDark ? ThemeMode.light : ThemeMode.dark,
                              );
                            },
                            child: Icon(
                              Theme.of(context).brightness == Brightness.dark
                                  ? CupertinoIcons.sun_max_fill
                                  : CupertinoIcons.moon_fill,
                              size: 19,
                              color: p.blue,
                            ),
                          ),
                          CupertinoButton(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 30),
                            onPressed: ctrl.isLoading
                                ? null
                                : () => ctrl.syncNow(),
                            child: ctrl.isLoading
                                ? const CupertinoActivityIndicator(radius: 9)
                                : Text(
                                    'Đồng bộ',
                                    style: TextStyle(
                                      color: p.blue,
                                      fontSize: 15,
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),

                    if (ctrl.isBackgroundSyncing)
                      SliverToBoxAdapter(
                        child: LinearProgressIndicator(
                          minHeight: 2,
                          color: p.blue,
                          backgroundColor: p.blueSoft,
                        ),
                      ),

                    CupertinoSliverRefreshControl(
                      onRefresh: () => ctrl.syncNow(),
                    ),

                    if (_mobileTabIndex == 1)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                          child: CupertinoButton(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            color: p.blue,
                            borderRadius: BorderRadius.circular(13),
                            onPressed: () => ctrl.openCorporatePortal(),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  CupertinoIcons.globe,
                                  color: Colors.white,
                                  size: 17,
                                ),
                                SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    'Mở Cổng Cơ quan Online (Outlook / Portal)',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                    // Source filters + 1-tap Tên / Họ toggle
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                        child: SizedBox(
                          height: math.max(32.0, scaler.scale(12) * 1.5 + 14),
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            itemCount: pills.length + 1,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 6),
                            itemBuilder: (context, idx) {
                              if (idx == pills.length) {
                                return GestureDetector(
                                  onTap: () => ctrl.setSortByFirstName(
                                    !ctrl.sortByFirstName,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.blueSoft,
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        color: p.blue.withValues(alpha: 0.3),
                                      ),
                                    ),
                                    child: Text(
                                      ctrl.sortByFirstName
                                          ? 'Tên A–Z ⇄'
                                          : 'Họ A–Z ⇄',
                                      style: TextStyle(
                                        color: p.blue,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                );
                              }
                              final src = pills[idx];
                              final active = ctrl.sourceFilter == src;
                              return GestureDetector(
                                onTap: () => ctrl.setSourceFilter(src),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 13,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: active ? p.blue : p.card,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: active ? p.blue : p.border,
                                    ),
                                  ),
                                  child: Text(
                                    ContactSource.shortLabel(src),
                                    style: TextStyle(
                                      color: active ? Colors.white : p.text,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),

                    // Domain Sign-in Banner
                    if (showBanner)
                      SliverToBoxAdapter(
                        child: Container(
                          margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: p.card,
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(color: p.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Chưa kết nối danh bạ cơ quan',
                                      style: TextStyle(
                                        color: p.text,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Đăng nhập Microsoft 365 / Google có 2FA',
                                      style: TextStyle(
                                        color: p.muted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              CupertinoButton.filled(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                minimumSize: const Size(0, 32),
                                onPressed: () =>
                                    showAccountSignInSheet(context, ctrl),
                                child: const Text(
                                  'Đăng nhập',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // VIP / Pinned Favorites Quick-Call Strip
                    if (showFavorites)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 0, 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: 4,
                                  bottom: 8,
                                ),
                                child: Text(
                                  'GHIM · CHẠM GỌI NGAY',
                                  style: TextStyle(
                                    color: p.muted,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                              SizedBox(
                                height: math.max(
                                  82.0,
                                  scaler.scale(11) * 1.5 + 66,
                                ),
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  physics: const BouncingScrollPhysics(),
                                  padding: const EdgeInsets.only(right: 16),
                                  itemCount: favorites.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(width: 14),
                                  itemBuilder: (context, idx) {
                                    final fav = favorites[idx];
                                    return GestureDetector(
                                      onTap: () => ctrl.callContact(fav),
                                      onLongPress: () =>
                                          _openMobileDetail(context, fav),
                                      child: SizedBox(
                                        width: 62,
                                        child: Column(
                                          children: [
                                            ContactAvatar(
                                              contact: fav,
                                              radius: 26,
                                            ),
                                            const SizedBox(height: 5),
                                            Text(
                                              fav.displayName.split(' ').last,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: p.text,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // 100% Flat Virtualized SliverList (builds ONLY visible rows!)
                    if (view.entries.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: _EmptyContactsView(
                          hasDomain: (ctrl.session.hasAnyDomain || ctrl.isGoogleConnected || ctrl.isMicrosoftConnected),
                          onSignIn: () => showAccountSignInSheet(context, ctrl),
                        ),
                      )
                    else
                      SliverPadding(
                        key: _listSliverKey,
                        padding: const EdgeInsets.fromLTRB(
                          16,
                          _listTopPadding,
                          16,
                          76,
                        ),
                        sliver: SliverList.builder(
                          itemCount: view.entries.length,
                          addAutomaticKeepAlives: false,
                          addRepaintBoundaries: true,
                          itemBuilder: (context, index) {
                            final entry = view.entries[index];
                            return switch (entry) {
                              ContactSectionHeaderEntry(:final letter) =>
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: view.letters.length > 1
                                      ? () {
                                          HapticFeedback.selectionClick();
                                          _azGridOpen.value = true;
                                        }
                                      : null,
                                  child: SizedBox(
                                    height: headerHeight,
                                    child: Padding(
                                      padding: const EdgeInsets.only(
                                        left: 8,
                                        right: 8,
                                        bottom: 5,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            letter,
                                            style: TextStyle(
                                              height: ContactController
                                                  .textLineHeight,
                                              color: view.letters.length > 1
                                                  ? p.blue
                                                  : p.muted,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          if (view.letters.length > 1) ...[
                                            const SizedBox(width: 6),
                                            Icon(
                                              CupertinoIcons
                                                  .chevron_up_chevron_down,
                                              size: 11,
                                              color: p.muted,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ContactRowEntry(
                                :final contact,
                                :final isFirstInGroup,
                                :final isLastInGroup,
                              ) =>
                                _MobileFlatContactRow(
                                  contact: contact,
                                  controller: ctrl,
                                  isFavorite: ctrl.isFavorite(contact.id),
                                  isFirstInGroup: isFirstInGroup,
                                  isLastInGroup: isLastInGroup,
                                  onTap: () =>
                                      _openMobileDetail(context, contact),
                                ),
                            };
                          },
                        ),
                      ),
                  ],
                ),

                // 1-Tap Thumb-Friendly A-Z Floating Pill + Grid Overlay (replaces cramped vertical strip)
                if (!keyboardOpen && view.letters.length > 1) ...[
                  Positioned(
                    right: 16,
                    bottom: 14,
                    child: CupertinoButton(
                      key: const Key('az_grid_trigger'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      minimumSize: const Size(48, 44),
                      color: p.blue,
                      borderRadius: BorderRadius.circular(22),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        _azGridOpen.value = true;
                      },
                      child: const Text(
                        'A–Z',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: _azGridOpen,
                    builder: (context, isOpen, _) {
                      if (!isOpen) return const SizedBox.shrink();
                      return _AzGridOverlay(
                        palette: p,
                        availableLetters: view.letters,
                        onSelect: (letter) {
                          _azGridOpen.value = false;
                          _jumpToLetter(letter, view);
                        },
                        onClose: () => _azGridOpen.value = false,
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          searchBar,
        ],
      ),

      // Crisp Opaque Cupertino Tab Bar (zero GPU blur lag!)
      bottomNavigationBar: keyboardOpen
          ? null
          : CupertinoTabBar(
              currentIndex: _mobileTabIndex,
              backgroundColor: p.card,
              activeColor: p.blue,
              inactiveColor: p.muted,
              border: Border(top: BorderSide(color: p.border, width: 0.5)),
              onTap: (index) {
                HapticFeedback.selectionClick();
                if (index == 2) {
                  _dial();
                } else if (index == 3) {
                  OttLauncher.sendSms('');
                } else {
                  setState(() => _mobileTabIndex = index);
                }
              },
              items: const [
                BottomNavigationBarItem(
                  icon: Icon(CupertinoIcons.person_2_fill),
                  label: 'Tất cả',
                ),
                BottomNavigationBarItem(
                  icon: Icon(CupertinoIcons.globe),
                  label: 'Cơ quan Online',
                ),
                BottomNavigationBarItem(
                  icon: Icon(CupertinoIcons.circle_grid_3x3_fill),
                  label: 'Bàn phím',
                ),
                BottomNavigationBarItem(
                  icon: Icon(CupertinoIcons.chat_bubble_fill),
                  label: 'Nhắn SMS',
                ),
              ],
            ),
    );
  }

  Widget _buildMobileSearchStage(
    BuildContext context,
    ContactController ctrl,
    TextScaler scaler,
  ) {
    final p = ApplePalette.of(context);
    final query = ctrl.searchQuery.trim();

    if (query.isEmpty) {
      final recents = ctrl.recentContacts;
      final queries = ctrl.recentSearchQueries;
      return SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SingleChildScrollView(
            reverse: true,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (recents.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Liên hệ gần đây',
                          style: TextStyle(
                            color: p.muted,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        GestureDetector(
                          onTap: () => _searchFocusNode.unfocus(),
                          child: Text(
                            'Đóng',
                            style: TextStyle(
                              color: p.blue,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (var i = 0; i < recents.length; i++)
                    _MobileFlatContactRow(
                      contact: recents[i],
                      controller: ctrl,
                      isFavorite: ctrl.isFavorite(recents[i].id),
                      isFirstInGroup: i == 0,
                      isLastInGroup: i == recents.length - 1,
                      onTap: () {
                        ctrl.recordRecentContact(recents[i].id);
                        _openMobileDetail(context, recents[i]);
                      },
                    ),
                  const SizedBox(height: 12),
                ],
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Tìm kiếm gần đây',
                        style: TextStyle(
                          color: p.muted,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (queries.isNotEmpty)
                        GestureDetector(
                          onTap: () => ctrl.clearRecentSearches(),
                          child: Text(
                            'Xoá lịch sử',
                            style: TextStyle(
                              color: p.blue,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      else if (recents.isEmpty)
                        GestureDetector(
                          onTap: () => _searchFocusNode.unfocus(),
                          child: Text(
                            'Đóng',
                            style: TextStyle(
                              color: p.blue,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (queries.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 6),
                    child: Text(
                      'Gõ tên, chữ cái viết tắt (tth, nmq) hoặc 4 số cuối.',
                      style: TextStyle(color: p.muted, fontSize: 13),
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final q in queries)
                        GestureDetector(
                          onTap: () {
                            _searchCtrl.text = q;
                            _searchCtrl.selection = TextSelection.collapsed(
                              offset: q.length,
                            );
                            ctrl.setSearchQuery(q);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: p.card,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: p.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  CupertinoIcons.clock,
                                  size: 13,
                                  color: p.muted,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  q,
                                  style: TextStyle(
                                    color: p.text,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      );
    }

    final hits = ctrl.rankedSearchResults(domainOnly: _mobileTabIndex == 1);
    if (hits.isEmpty) {
      return SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Không tìm thấy "$query"',
              style: TextStyle(color: p.muted, fontSize: 14),
            ),
          ),
        ),
      );
    }

    // reverse: true puts index 0 (exact/highest-ranked match) at the VERY BOTTOM
    // right above the search bar, and stays anchored there even when the
    // soft keyboard is dismissed.
    return SafeArea(
      bottom: false,
      child: ListView.builder(
        reverse: true,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        itemExtent: ContactController.rowHeightFor(scaler),
        itemCount: hits.length,
        itemBuilder: (context, index) {
          final c = hits[index];
          return _MobileFlatContactRow(
            contact: c,
            controller: ctrl,
            isFavorite: ctrl.isFavorite(c.id),
            isFirstInGroup: index == hits.length - 1,
            isLastInGroup: index == 0,
            onTap: () {
              ctrl.recordRecentSearch(query);
              ctrl.recordRecentContact(c.id);
              _openMobileDetail(context, c);
            },
          );
        },
      ),
    );
  }

  void _openMobileDetail(BuildContext context, AppContact contact) {
    Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => _MobileContactDetailPage(
          contact: contact,
          controller: widget.controller,
        ),
      ),
    );
  }
}

/// Ultra-fast flat-virtualized Apple inset grouped card row (fixed 60px height).
class _MobileFlatContactRow extends StatelessWidget {
  const _MobileFlatContactRow({
    required this.contact,
    required this.controller,
    required this.isFavorite,
    required this.isFirstInGroup,
    required this.isLastInGroup,
    required this.onTap,
  });

  final AppContact contact;
  final ContactController controller;
  final bool isFavorite;
  final bool isFirstInGroup;
  final bool isLastInGroup;
  final VoidCallback onTap;

  void _runSwipeAction(BuildContext context, String action) {
    final phone = contact.phoneNumber ?? '';
    switch (action) {
      case 'call':
        if (phone.isNotEmpty) {
          controller.recordRecentContact(contact.id);
          OttLauncher.callPhone(
            phone,
            simIndex: controller.defaultSimIndex,
            direct: controller.directCallEnabled,
          );
        }
      case 'zalo':
        if (phone.isNotEmpty) {
          controller.recordRecentContact(contact.id);
          OttLauncher.openZalo(phone);
        }
      case 'whatsapp':
        if (phone.isNotEmpty) {
          controller.recordRecentContact(contact.id);
          OttLauncher.openWhatsApp(phone);
        }
      case 'sms':
        if (phone.isNotEmpty) {
          controller.recordRecentContact(contact.id);
          OttLauncher.sendSms(phone);
        }
      case 'email':
        final mail = contact.email ?? '';
        if (mail.isNotEmpty) {
          controller.recordRecentContact(contact.id);
          OttLauncher.sendEmail(mail);
        }
      case 'favorite':
        controller.toggleFavorite(contact.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final radius = BorderRadius.vertical(
      top: isFirstInGroup ? const Radius.circular(14) : Radius.zero,
      bottom: isLastInGroup ? const Radius.circular(14) : Radius.zero,
    );

    final rightLabel = switch (controller.swipeRightAction) {
      'zalo' => 'Nhắn Zalo',
      'whatsapp' => 'WhatsApp',
      'sms' => 'Nhắn SMS',
      'email' => 'Gửi Email',
      _ => 'Gọi điện',
    };
    final rightColor = switch (controller.swipeRightAction) {
      'zalo' => const Color(0xFF0068FF),
      'whatsapp' => const Color(0xFF25D366),
      'sms' => const Color(0xFF30B0C7),
      'email' => const Color(0xFF5856D6),
      _ => const Color(0xFF34C759),
    };
    final leftLabel = switch (controller.swipeLeftAction) {
      'zalo' => 'Nhắn Zalo',
      'whatsapp' => 'WhatsApp',
      'sms' => 'Nhắn SMS',
      'email' => 'Gửi Email',
      _ => 'Ghim VIP ★',
    };
    final leftColor = switch (controller.swipeLeftAction) {
      'zalo' => const Color(0xFF0068FF),
      'whatsapp' => const Color(0xFF25D366),
      'sms' => const Color(0xFF30B0C7),
      'email' => const Color(0xFF5856D6),
      _ => const Color(0xFFFF9500),
    };

    return _FastSwipeRow(
      radius: radius,
      rightLabel: rightLabel,
      rightColor: rightColor,
      leftLabel: leftLabel,
      leftColor: leftColor,
      onSwipeRight: () => _runSwipeAction(context, controller.swipeRightAction),
      onSwipeLeft: () => _runSwipeAction(context, controller.swipeLeftAction),
      child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: radius,
          border: Border(
            left: BorderSide(color: p.border, width: 0.5),
            right: BorderSide(color: p.border, width: 0.5),
            top: isFirstInGroup
                ? BorderSide(color: p.border, width: 0.5)
                : BorderSide.none,
            bottom: BorderSide(color: p.border, width: 0.5),
          ),
        ),
        child: SizedBox(
          height: ContactController.rowHeightFor(
            MediaQuery.textScalerOf(context),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11),
            child: Row(
              children: [
                ContactAvatar(contact: contact, radius: 19),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              contact.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: p.text,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                height: ContactController.textLineHeight,
                              ),
                            ),
                          ),
                          if (isFavorite) ...[
                            const SizedBox(width: 4),
                            const Icon(
                              CupertinoIcons.star_fill,
                              size: 12,
                              color: Color(0xFFFF9500),
                            ),
                          ],
                        ],
                      ),
                      if (contact.subtitle.isNotEmpty)
                        Text(
                          contact.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.muted,
                            fontSize: 12,
                            height: ContactController.textLineHeight,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                if (contact.phoneNumber != null &&
                    contact.phoneNumber!.isNotEmpty)
                  AppleQuickOttBar(
                    onCall: () {
                      if (controller.searchQuery.isNotEmpty) {
                        controller.recordRecentSearch(controller.searchQuery);
                      }
                      controller.recordRecentContact(contact.id);
                      OttLauncher.callPhone(
                        contact.phoneNumber!,
                        simIndex: controller.defaultSimIndex,
                        direct: controller.directCallEnabled,
                      );
                    },
                    onCallLongPress: () => OttLauncher.showSimPickerAndCall(
                      context,
                      contact.phoneNumber!,
                    ),
                    onZalo: () {
                      if (controller.searchQuery.isNotEmpty) {
                        controller.recordRecentSearch(controller.searchQuery);
                      }
                      controller.recordRecentContact(contact.id);
                      OttLauncher.openZalo(contact.phoneNumber!);
                    },
                    onWhatsApp: () {
                      if (controller.searchQuery.isNotEmpty) {
                        controller.recordRecentSearch(controller.searchQuery);
                      }
                      controller.recordRecentContact(contact.id);
                      OttLauncher.openWhatsApp(contact.phoneNumber!);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

class _DesktopContactRow extends StatelessWidget {
  const _DesktopContactRow({
    required this.contact,
    required this.selected,
    required this.isFavorite,
    required this.onTap,
  });

  final AppContact contact;
  final bool selected;
  final bool isFavorite;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? p.blue : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              ContactAvatar(contact: contact, radius: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            contact.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: selected ? Colors.white : p.text,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              height: ContactController.textLineHeight,
                            ),
                          ),
                        ),
                        if (isFavorite) ...[
                          const SizedBox(width: 4),
                          Icon(
                            CupertinoIcons.star_fill,
                            size: 11,
                            color: selected
                                ? Colors.white
                                : const Color(0xFFFF9500),
                          ),
                        ],
                      ],
                    ),
                    if (contact.subtitle.isNotEmpty)
                      Text(
                        contact.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: selected ? Colors.white70 : p.muted,
                          fontSize: 12,
                          height: ContactController.textLineHeight,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (contact.phoneNumber != null &&
                  contact.phoneNumber!.isNotEmpty)
                AppleQuickOttBar(
                  onSelectedBlueBackground: selected,
                  onCall: () => OttLauncher.callPhone(contact.phoneNumber!),
                    onCallLongPress: () => OttLauncher.showSimPickerAndCall(context, contact.phoneNumber!),
                  onZalo: () => OttLauncher.openZalo(contact.phoneNumber!),
                  onWhatsApp: () =>
                      OttLauncher.openWhatsApp(contact.phoneNumber!),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MobileContactDetailPage extends StatelessWidget {
  const _MobileContactDetailPage({
    required this.contact,
    required this.controller,
  });

  final AppContact contact;
  final ContactController controller;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final current = controller.allContacts
                .where((c) => c.id == contact.id)
                .firstOrNull ??
            contact;
        return Scaffold(
          backgroundColor: p.background,
          appBar: CupertinoNavigationBar(
            backgroundColor: p.card,
            middle: const Text('Chi tiết'),
            previousPageTitle: 'Danh bạ',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CupertinoButton(
                  padding: const EdgeInsets.only(right: 10),
                  onPressed: () => controller.toggleFavorite(current.id),
                  child: Text(
                    controller.isFavorite(current.id) ? 'Bỏ ghim' : 'Ghim',
                    style: TextStyle(color: p.blue, fontSize: 15),
                  ),
                ),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: () => editPerson(context, controller, current),
                  child: Text(
                    'Sửa',
                    style: TextStyle(
                      color: p.blue,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          body: ContactDetailView(
            contact: current,
            isFavorite: controller.isFavorite(current.id),
            onToggleFavorite: () => controller.toggleFavorite(current.id),
            enableHero: false,
          ),
        );
      },
    );
  }
}

/// Zero-Ticker GPU-only horizontal swipe row (no per-row AnimationController
/// overhead during fast 120Hz vertical scrolling).
class _FastSwipeRow extends StatefulWidget {
  const _FastSwipeRow({
    required this.radius,
    required this.rightLabel,
    required this.rightColor,
    required this.leftLabel,
    required this.leftColor,
    required this.onSwipeRight,
    required this.onSwipeLeft,
    required this.child,
  });

  final BorderRadius radius;
  final String rightLabel;
  final Color rightColor;
  final String leftLabel;
  final Color leftColor;
  final VoidCallback onSwipeRight;
  final VoidCallback onSwipeLeft;
  final Widget child;

  @override
  State<_FastSwipeRow> createState() => _FastSwipeRowState();
}

class _FastSwipeRowState extends State<_FastSwipeRow> {
  final ValueNotifier<double> _dx = ValueNotifier(0.0);

  @override
  void dispose() {
    _dx.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: (d) {
        _dx.value = (_dx.value + d.delta.dx).clamp(-100.0, 100.0);
      },
      onHorizontalDragEnd: (_) {
        final v = _dx.value;
        _dx.value = 0.0;
        if (v >= 56) {
          HapticFeedback.mediumImpact();
          widget.onSwipeRight();
        } else if (v <= -56) {
          HapticFeedback.lightImpact();
          widget.onSwipeLeft();
        }
      },
      onHorizontalDragCancel: () => _dx.value = 0.0,
      child: ValueListenableBuilder<double>(
        valueListenable: _dx,
        child: widget.child,
        builder: (context, dx, child) {
          if (dx == 0.0) return child!;
          final isRight = dx > 0;
          return ClipRRect(
            borderRadius: widget.radius,
            child: Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: isRight ? widget.rightColor : widget.leftColor,
                    ),
                    child: Align(
                      alignment:
                          isRight ? Alignment.centerLeft : Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          isRight ? widget.rightLabel : widget.leftLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Transform.translate(offset: Offset(dx, 0), child: child),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.label,
    required this.count,
    required this.active,
    required this.onTap,
    this.dotColor,
  });

  final String label;
  final int count;
  final bool active;
  final VoidCallback onTap;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: active ? p.blue : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            if (dotColor != null) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: active ? Colors.white : dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? Colors.white : p.text,
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            Text(
              '$count',
              style: TextStyle(
                color: active ? Colors.white70 : p.muted,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyContactsView extends StatelessWidget {
  const _EmptyContactsView({required this.hasDomain, required this.onSignIn});

  final bool hasDomain;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.person_2, size: 42, color: p.muted),
            const SizedBox(height: 10),
            Text(
              hasDomain
                  ? 'Không tìm thấy liên hệ phù hợp'
                  : 'Chưa có danh bạ nào',
              style: TextStyle(
                color: p.text,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hasDomain
                  ? 'Thử gõ tên không dấu, viết tắt (vd: nmq) hoặc 4 số cuối.'
                  : 'Đăng nhập tài khoản Microsoft 365 hoặc Google Workspace để tự động tải danh bạ cơ quan.',
              textAlign: TextAlign.center,
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
            if (!hasDomain) ...[
              const SizedBox(height: 14),
              CupertinoButton.filled(
                onPressed: onSignIn,
                child: const Text('Đăng nhập tài khoản cơ quan'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AzGridOverlay extends StatelessWidget {
  const _AzGridOverlay({
    required this.palette,
    required this.availableLetters,
    required this.onSelect,
    required this.onClose,
  });

  final ApplePalette palette;
  final List<String> availableLetters;
  final ValueChanged<String> onSelect;
  final VoidCallback onClose;

  static const List<String> _allLetters = [
    'A', 'B', 'C', 'D', 'E',
    'F', 'G', 'H', 'I', 'J',
    'K', 'L', 'M', 'N', 'O',
    'P', 'Q', 'R', 'S', 'T',
    'U', 'V', 'W', 'X', 'Y',
    'Z', '#',
  ];

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final available = availableLetters.toSet();
    final ordered = <String>[
      ..._allLetters,
      for (final l in availableLetters)
        if (!_allLetters.contains(l)) l,
    ];

    return Positioned.fill(
      key: const Key('az_grid_overlay'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onClose,
        child: Container(
          color: p.background.withValues(alpha: 0.94),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: GestureDetector(
                onTap: () {},
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Chạm chữ cái để nhảy nhanh',
                      style: TextStyle(
                        color: p.muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 14),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: ordered.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 5,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 1.12,
                      ),
                      itemBuilder: (context, index) {
                        final ch = ordered[index];
                        final enabled = available.contains(ch);
                        return GestureDetector(
                          onTap: enabled ? () => onSelect(ch) : null,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: enabled
                                  ? p.card
                                  : p.card.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: enabled
                                    ? p.border
                                    : p.border.withValues(alpha: 0.4),
                                width: 0.5,
                              ),
                              boxShadow: enabled
                                  ? const [
                                      BoxShadow(
                                        color: Color(0x0A000000),
                                        blurRadius: 6,
                                        offset: Offset(0, 2),
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Center(
                              child: Text(
                                ch,
                                style: TextStyle(
                                  color: enabled
                                      ? p.blue
                                      : p.muted.withValues(alpha: 0.4),
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 10,
                      ),
                      color: p.muted.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                      onPressed: onClose,
                      child: Text(
                        'Đóng',
                        style: TextStyle(
                          color: p.text,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

