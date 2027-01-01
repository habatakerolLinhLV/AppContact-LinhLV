import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme/apple_theme.dart';
import '../../domain/models/contact_model.dart';
import '../controllers/contact_controller.dart';
import '../widgets/account_signin_sheet.dart';
import '../widgets/contact_detail_view.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});
  final ContactController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  int _mobileTabIndex = 0; // 0 = Tất cả, 1 = Cơ quan

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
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
          // macOS Unified Toolbar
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
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '· ${list.length} liên hệ',
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
                const Spacer(),
                SizedBox(
                  width: 260,
                  height: 34,
                  child: CupertinoSearchTextField(
                    controller: _searchCtrl,
                    placeholder: 'Tìm tên, SĐT, email, phòng ban...',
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
                    ctrl.setThemeMode(isDark ? ThemeMode.light : ThemeMode.dark);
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
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  minimumSize: const Size(0, 32),
                  onPressed: () => showAccountSignInSheet(context, ctrl),
                  child: Text(
                    ctrl.session.hasAnyDomain ? 'Tài khoản' : 'Đăng nhập Domain',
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
                          padding: const EdgeInsets.all(8),
                          itemCount: list.length,
                          itemBuilder: (context, index) {
                            final c = list[index];
                            final active = selected?.id == c.id;
                            return _ContactRow(
                              contact: c,
                              selected: active,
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
                        : ContactDetailView(contact: selected),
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

    final pills = [
      'all',
      ContactSource.googleWorkspace,
      ContactSource.microsoft365,
      ContactSource.device,
    ];

    // Group A-Z
    final grouped = <String, List<AppContact>>{};
    for (final c in list) {
      grouped.putIfAbsent(c.groupLetter, () => []).add(c);
    }
    final letters = grouped.keys.toList()..sort();

    return Scaffold(
      backgroundColor: p.background,
      body: SafeArea(
        child: Column(
          children: [
            // Cupertino Top Bar + Large Title + Search
            Container(
              color: p.card,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 30),
                        onPressed: () => showAccountSignInSheet(context, ctrl),
                        child: Text(
                          'Tài khoản',
                          style: TextStyle(color: p.blue, fontSize: 15),
                        ),
                      ),
                      Row(
                        children: [
                          CupertinoButton(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: const Size(0, 30),
                            onPressed: () {
                              final isDark = Theme.of(context).brightness ==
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
                            onPressed:
                                ctrl.isLoading ? null : () => ctrl.syncNow(),
                            child: ctrl.isLoading
                                ? const CupertinoActivityIndicator(radius: 9)
                                : Text(
                                    'Đồng bộ',
                                    style: TextStyle(color: p.blue, fontSize: 15),
                                  ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _mobileTabIndex == 1 ? 'Danh bạ cơ quan' : 'Danh bạ',
                    style: TextStyle(
                      color: p.text,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  CupertinoSearchTextField(
                    controller: _searchCtrl,
                    placeholder: 'Tìm tên, SĐT, email, phòng ban...',
                    style: TextStyle(color: p.text, fontSize: 15),
                    onChanged: ctrl.setSearchQuery,
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 32,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: pills.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (context, idx) {
                        final src = pills[idx];
                        final active = ctrl.sourceFilter == src;
                        return GestureDetector(
                          onTap: () => ctrl.setSourceFilter(src),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: active ? p.blue : p.elevated,
                              borderRadius: BorderRadius.circular(18),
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
            Divider(height: 1, color: p.border),

            // One-click Domain Sign-in Banner when not yet signed in
            if (!ctrl.session.hasAnyDomain)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(14),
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
                      onPressed: () => showAccountSignInSheet(context, ctrl),
                      child: const Text(
                        'Đăng nhập',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),

            // Contact List
            Expanded(
              child: list.isEmpty
                  ? _EmptyContactsView(
                      hasDomain: ctrl.session.hasAnyDomain,
                      onSignIn: () => showAccountSignInSheet(context, ctrl),
                    )
                  : RefreshIndicator(
                      onRefresh: () => ctrl.syncNow(),
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
                        itemCount: letters.length,
                        itemBuilder: (context, idx) {
                          final letter = letters[idx];
                          final items = grouped[letter]!;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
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
                                decoration: BoxDecoration(
                                  color: p.card,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: p.border),
                                ),
                                child: Column(
                                  children: [
                                    for (var i = 0; i < items.length; i++) ...[
                                      if (i > 0)
                                        Divider(
                                          height: 1,
                                          indent: 60,
                                          color: p.border,
                                        ),
                                      _ContactRow(
                                        contact: items[i],
                                        selected: false,
                                        onTap: () {
                                          Navigator.of(context).push(
                                            CupertinoPageRoute(
                                              builder: (_) =>
                                                  _MobileContactDetailPage(
                                                contact: items[i],
                                              ),
                                            ),
                                          );
                                        },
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
            ),
          ],
        ),
      ),
      bottomNavigationBar: CupertinoTabBar(
        currentIndex: _mobileTabIndex,
        backgroundColor: p.card,
        activeColor: p.blue,
        inactiveColor: p.muted,
        onTap: (index) {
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
    );
  }
}

class _MobileContactDetailPage extends StatelessWidget {
  const _MobileContactDetailPage({required this.contact});
  final AppContact contact;

  @override
  Widget build(BuildContext context) {
    final p = ApplePalette.of(context);
    return Scaffold(
      backgroundColor: p.background,
      appBar: CupertinoNavigationBar(
        backgroundColor: p.card,
        middle: const Text('Chi tiết liên hệ'),
        previousPageTitle: 'Danh bạ',
      ),
      body: ContactDetailView(contact: contact),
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
    required this.onTap,
  });

  final AppContact contact;
  final bool selected;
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? p.blueSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: contact.avatarColor,
              child: Text(
                contact.initials,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    contact.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.text,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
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
                  ? 'Thử từ khóa khác hoặc bấm Đồng bộ.'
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
