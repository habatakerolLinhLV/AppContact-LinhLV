import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/apple_theme.dart';
import '../../core/utils/ott_launcher.dart';
import '../../domain/models/contact_model.dart';
import '../controllers/contact_controller.dart';
import '../widgets/account_signin_sheet.dart';
import '../widgets/contact_avatar.dart';
import '../widgets/contact_detail_view.dart';
import '../widgets/ott_icons.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});
  final ContactController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _mobileScrollCtrl = ScrollController();
  final Map<String, GlobalKey> _sectionKeys = {};
  int _mobileTabIndex = 0; // 0 = Tất cả, 1 = Cơ quan
  String? _activeIndexLetter;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _mobileScrollCtrl.dispose();
    super.dispose();
  }

  void _jumpToLetter(String letter) {
    if (_activeIndexLetter != letter) {
      HapticFeedback.selectionClick();
      setState(() => _activeIndexLetter = letter);
    }
    final key = _sectionKeys[letter];
    final ctx = key?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final width = MediaQuery.of(context).size.width;
        if (width >= 840) {
          return _buildDesktopLayout(context);
        }
        return _buildMobileLayout(context);
      },
    );
  }

  // ===================== macOS / DESKTOP 3-COLUMN LAYOUT =====================
  Widget _buildDesktopLayout(BuildContext context) {
    final p = ApplePalette.of(context);
    final ctrl = widget.controller;
    final list = ctrl.filteredContacts();
    final selected = ctrl.selectedContact;

    final sources = [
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
          // macOS Frosted Glass Unified Toolbar
          ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Container(
                height: 54,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: p.sidebar.withValues(alpha: 0.88),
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
                        ctrl.session.hasAnyDomain
                            ? 'Tài khoản'
                            : 'Đăng nhập Domain',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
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
                        final active = ctrl.sourceFilter == src &&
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

                // Column 2: Contact List
                Container(
                  width: 320,
                  decoration: BoxDecoration(
                    color: p.window,
                    border: Border(right: BorderSide(color: p.border)),
                  ),
                  child: list.isEmpty
                      ? _EmptyContactsView(
                          hasDomain: ctrl.session.hasAnyDomain,
                          onSignIn: () => showAccountSignInSheet(context, ctrl),
                        )
                      : ListView.builder(
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.all(8),
                          itemCount: list.length,
                          itemBuilder: (context, index) {
                            final c = list[index];
                            final active = selected?.id == c.id;
                            return _ContactRow(
                              contact: c,
                              selected: active,
                              isFavorite: ctrl.isFavorite(c.id),
                              enableHero: false,
                              onTap: () => ctrl.selectContact(c.id),
                            );
                          },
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

  // ===================== iOS / MOBILE CUPERTINO LAYOUT =====================
  Widget _buildMobileLayout(BuildContext context) {
    final p = ApplePalette.of(context);
    final ctrl = widget.controller;
    final list = ctrl.filteredContacts(domainOnly: _mobileTabIndex == 1);
    final favorites = ctrl.favoriteContacts;

    final pills = [
      'all',
      ContactSource.googleWorkspace,
      ContactSource.microsoft365,
      ContactSource.device,
    ];

    final grouped = <String, List<AppContact>>{};
    for (final c in list) {
      grouped.putIfAbsent(c.groupLetter, () => []).add(c);
    }
    final letters = grouped.keys.toList()..sort();
    for (final l in letters) {
      _sectionKeys.putIfAbsent(l, () => GlobalKey());
    }

    return Scaffold(
      backgroundColor: p.background,
      extendBody: true,
      body: Stack(
        children: [
          CustomScrollView(
            controller: _mobileScrollCtrl,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              // Apple Collapsing Frosted-Glass Sliver Navigation Bar
              CupertinoSliverNavigationBar(
                backgroundColor: p.card.withValues(alpha: 0.85),
                border: Border(bottom: BorderSide(color: p.border, width: 0.5)),
                leading: CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: () => showAccountSignInSheet(context, ctrl),
                  child: Text(
                    'Tài khoản',
                    style: TextStyle(color: p.blue, fontSize: 15),
                  ),
                ),
                largeTitle: Text(
                  _mobileTabIndex == 1 ? 'Cơ quan' : 'Danh bạ',
                  style: TextStyle(color: p.text),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 30),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        final isDark =
                            Theme.of(context).brightness == Brightness.dark;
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
                      onPressed: ctrl.isLoading ? null : () => ctrl.syncNow(),
                      child: ctrl.isLoading
                          ? const CupertinoActivityIndicator(radius: 9)
                          : Text(
                              'Đồng bộ',
                              style: TextStyle(color: p.blue, fontSize: 15),
                            ),
                    ),
                  ],
                ),
              ),

              CupertinoSliverRefreshControl(
                onRefresh: () => ctrl.syncNow(),
              ),

              // Search Bar + Source Filter Pills
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Column(
                    children: [
                      CupertinoSearchTextField(
                        controller: _searchCtrl,
                        placeholder: 'Tìm tên, viết tắt (nmq), 4 số cuối...',
                        style: TextStyle(color: p.text, fontSize: 15),
                        onChanged: ctrl.setSearchQuery,
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 32,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          itemCount: pills.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 6),
                          itemBuilder: (context, idx) {
                            final src = pills[idx];
                            final active = ctrl.sourceFilter == src;
                            return GestureDetector(
                              onTap: () => ctrl.setSourceFilter(src),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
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
                    ],
                  ),
                ),
              ),

              // One-click Domain Sign-in Banner
              if (!ctrl.session.hasAnyDomain)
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
                                'Đăng nhập Google / Microsoft để tự động tải về',
                                style: TextStyle(color: p.muted, fontSize: 12),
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
              if (favorites.isNotEmpty && ctrl.searchQuery.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 0, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(left: 4, bottom: 8),
                          child: Text(
                            'GHIM YÊU THÍCH',
                            style: TextStyle(
                              color: p.muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 82,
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
                                onTap: () => _openMobileDetail(context, fav),
                                onLongPress: () => ctrl.callContact(fav),
                                child: SizedBox(
                                  width: 62,
                                  child: Column(
                                    children: [
                                      ContactAvatar(
                                        contact: fav,
                                        radius: 26,
                                        enableHero: false,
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

              // Empty or Grouped A-Z Contact Cards with Swipe Actions
              if (list.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _EmptyContactsView(
                    hasDomain: ctrl.session.hasAnyDomain,
                    onSignIn: () => showAccountSignInSheet(context, ctrl),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 28, 96),
                  sliver: SliverList.builder(
                    itemCount: letters.length,
                    itemBuilder: (context, idx) {
                      final letter = letters[idx];
                      final items = grouped[letter]!;
                      return Column(
                        key: _sectionKeys[letter],
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
                            child: Text(
                              letter,
                              style: TextStyle(
                                color: p.muted,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Container(
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              color: p.card,
                              borderRadius: BorderRadius.circular(15),
                              border: Border.all(color: p.border),
                            ),
                            child: Column(
                              children: [
                                for (var i = 0; i < items.length; i++) ...[
                                  if (i > 0)
                                    Divider(
                                      height: 1,
                                      indent: 62,
                                      color: p.border,
                                    ),
                                  _SwipeableContactRow(
                                    contact: items[i],
                                    isFavorite: ctrl.isFavorite(items[i].id),
                                    onTap: () =>
                                        _openMobileDetail(context, items[i]),
                                    onSwipeCall: () =>
                                        ctrl.callContact(items[i]),
                                    onSwipeFavorite: () =>
                                        ctrl.toggleFavorite(items[i].id),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
            ],
          ),

          // Apple A-Z Alphabet Index Scrubber on Right Edge
          if (letters.length > 1)
            Positioned(
              right: 2,
              top: 170,
              bottom: 92,
              child: Center(
                child: GestureDetector(
                  onVerticalDragUpdate: (details) {
                    final box = context.findRenderObject() as RenderBox?;
                    if (box == null) return;
                    final idx = (details.localPosition.dy / 16)
                        .floor()
                        .clamp(0, letters.length - 1);
                    _jumpToLetter(letters[idx]);
                  },
                  onVerticalDragEnd: (_) =>
                      setState(() => _activeIndexLetter = null),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 6,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: letters.map((l) {
                        final active = _activeIndexLetter == l;
                        return GestureDetector(
                          onTap: () => _jumpToLetter(l),
                          child: SizedBox(
                            height: 16,
                            width: 18,
                            child: Center(
                              child: Text(
                                l,
                                style: TextStyle(
                                  color: active ? p.text : p.blue,
                                  fontSize: active ? 12 : 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),

      // Frosted-Glass Cupertino Bottom Tab Bar
      bottomNavigationBar: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: CupertinoTabBar(
            currentIndex: _mobileTabIndex,
            backgroundColor: p.card.withValues(alpha: 0.82),
            activeColor: p.blue,
            inactiveColor: p.muted,
            border: Border(top: BorderSide(color: p.border, width: 0.5)),
            onTap: (index) {
              HapticFeedback.selectionClick();
              if (index == 2) {
                showAccountSignInSheet(context, ctrl);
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
                icon: Icon(CupertinoIcons.building_2_fill),
                label: 'Cơ quan',
              ),
              BottomNavigationBarItem(
                icon: Icon(CupertinoIcons.person_crop_circle),
                label: 'Tài khoản',
              ),
            ],
          ),
        ),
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

class _SwipeableContactRow extends StatelessWidget {
  const _SwipeableContactRow({
    required this.contact,
    required this.isFavorite,
    required this.onTap,
    required this.onSwipeCall,
    required this.onSwipeFavorite,
  });

  final AppContact contact;
  final bool isFavorite;
  final VoidCallback onTap;
  final Future<bool> Function() onSwipeCall;
  final Future<void> Function() onSwipeFavorite;

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: ValueKey('swipe_${contact.id}'),
      dismissThresholds: const {
        DismissDirection.startToEnd: 0.25,
        DismissDirection.endToStart: 0.25,
      },
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          await onSwipeCall();
        } else {
          await onSwipeFavorite();
        }
        return false; // Snap back smoothly after triggering action
      },
      background: Container(
        color: const Color(0xFF34C759),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: const Row(
          children: [
            Icon(CupertinoIcons.phone_fill, color: Colors.white, size: 18),
            SizedBox(width: 6),
            Text(
              'Gọi ngay',
              style: TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      secondaryBackground: Container(
        color: const Color(0xFFFF9500),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(
              isFavorite ? 'Bỏ ghim' : 'Ghim VIP',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              isFavorite ? CupertinoIcons.star_slash_fill : CupertinoIcons.star_fill,
              color: Colors.white,
              size: 18,
            ),
          ],
        ),
      ),
      child: _ContactRow(
        contact: contact,
        selected: false,
        isFavorite: isFavorite,
        enableHero: true,
        onTap: onTap,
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
        return Scaffold(
          backgroundColor: p.background,
          appBar: CupertinoNavigationBar(
            backgroundColor: p.card.withValues(alpha: 0.85),
            middle: const Text('Chi tiết liên hệ'),
            previousPageTitle: 'Danh bạ',
          ),
          body: ContactDetailView(
            contact: contact,
            isFavorite: controller.isFavorite(contact.id),
            onToggleFavorite: () => controller.toggleFavorite(contact.id),
            enableHero: true,
          ),
        );
      },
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
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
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

class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.contact,
    required this.selected,
    required this.isFavorite,
    required this.enableHero,
    required this.onTap,
  });

  final AppContact contact;
  final bool selected;
  final bool isFavorite;
  final bool enableHero;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    final subtitle = contact.department != null
        ? [contact.jobTitle, contact.department]
            .where((e) => e != null && e.isNotEmpty)
            .join(' · ')
        : (contact.phoneNumber ?? contact.email ?? '');

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? p.blueSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            ContactAvatar(
              contact: contact,
              radius: 19,
              enableHero: enableHero,
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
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
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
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
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (contact.phoneNumber != null && contact.phoneNumber!.isNotEmpty)
              AppleQuickOttBar(
                onSelectedBlueBackground: false,
                onCall: () => OttLauncher.callPhone(contact.phoneNumber!),
                onZalo: () => OttLauncher.openZalo(contact.phoneNumber!),
                onWhatsApp: () => OttLauncher.openWhatsApp(contact.phoneNumber!),
              )
            else
              Row(
                mainAxisSize: MainAxisSize.min,
                children: contact.sources.map((src) {
                  return Container(
                    width: 7,
                    height: 7,
                    margin: const EdgeInsets.only(left: 3),
                    decoration: BoxDecoration(
                      color: ContactSource.color(src),
                      shape: BoxShape.circle,
                    ),
                  );
                }).toList(),
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyContactsView extends StatelessWidget {
  const _EmptyContactsView({
    required this.hasDomain,
    required this.onSignIn,
  });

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
                  : 'Đăng nhập tài khoản Google Workspace hoặc Microsoft 365 để tự động tải danh bạ cơ quan.',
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
