import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/oauth_service.dart';
import '../../data/datasources/android_accounts_ds.dart';
import '../../data/repositories/contact_repository.dart';
import '../../domain/models/contact_model.dart';

/// Flattened 1D list item so SliverList virtualizes EVERY individual row
/// (critical when 40%+ of Vietnamese contacts start with "N" — Nguyễn!).
sealed class ContactListEntry {
  const ContactListEntry();
}

class ContactSectionHeaderEntry extends ContactListEntry {
  const ContactSectionHeaderEntry(this.letter);
  final String letter;
}

class ContactRowEntry extends ContactListEntry {
  const ContactRowEntry({
    required this.contact,
    required this.isFirstInGroup,
    required this.isLastInGroup,
  });

  final AppContact contact;
  final bool isFirstInGroup;
  final bool isLastInGroup;
}

class FlatContactView {
  const FlatContactView({
    required this.contacts,
    required this.entries,
    required this.letters,
    required this.letterPositions,
  });

  static const empty = FlatContactView(
    contacts: [],
    entries: [],
    letters: [],
    letterPositions: {},
  );

  final List<AppContact> contacts;
  final List<ContactListEntry> entries;
  final List<String> letters;

  /// Headers and rows preceding each A-Z header. Stored as counts because the
  /// pixel height depends on the system text size.
  final Map<String, ({int headers, int rows})> letterPositions;

  double? letterOffset(
    String letter, {
    required double headerHeight,
    required double rowHeight,
  }) {
    final pos = letterPositions[letter];
    if (pos == null) return null;
    return pos.headers * headerHeight + pos.rows * rowHeight;
  }
}

class ContactController extends ChangeNotifier {
  ContactController({
    ContactRepository? repository,
    OAuthService? authService,
  })  : _repo = repository ?? ContactRepository(),
        _auth = authService ?? OAuthService.instance;

  final ContactRepository _repo;
  final OAuthService _auth;

  static const _kThemeMode = 'app_theme_mode';
  static const _kFavoriteIds = 'app_favorite_contact_ids';

  // Exact heights for O(1) A-Z jump, growing with the system text size.
  // Text in these widgets uses `height: textLineHeight`.
  static const double textLineHeight = 1.3;
  static double headerHeightFor(TextScaler s) =>
      math.max(32.0, (s.scale(13) * textLineHeight + 10).ceilToDouble());
  static double rowHeightFor(TextScaler s) => math.max(
        60.0,
        ((s.scale(15) + s.scale(12)) * textLineHeight + 18).ceilToDouble(),
      );

  /// Separate from [notifyListeners] so the app root only rebuilds on theme
  /// changes, not on every search keystroke.
  final ValueNotifier<ThemeMode> themeModeListenable =
      ValueNotifier(ThemeMode.system);
  ThemeMode get themeMode => themeModeListenable.value;
  set themeMode(ThemeMode mode) => themeModeListenable.value = mode;
  DomainSession session = const DomainSession();
  OAuthConfig oauthConfig = const OAuthConfig();

  List<AppContact> _allContacts = [];
  Set<String> _favoriteIds = {};
  List<String> _cachedDepartments = [];
  Map<String, int> _sourceCounts = {};
  Map<String, int> _deptCounts = {};

  FlatContactView? _cachedAllView;
  FlatContactView? _cachedDomainView;

  bool isLoading = false;
  bool _resyncQueued = false;
  bool _syncing = false;
  String? statusMessage;

  /// System accounts on the phone (Google / Exchange / Office 365 / Outlook).
  List<DeviceAccount> deviceAccounts = const [];
  AppLifecycleListener? _resumeListener;
  final AndroidAccountsBridge _bridge = AndroidAccountsBridge.instance;

  List<DeviceAccount> get deviceGoogleAccounts =>
      deviceAccounts.where((a) => a.kind == AccountKind.google).toList();
  List<DeviceAccount> get deviceMicrosoftAccounts =>
      deviceAccounts.where((a) => a.kind == AccountKind.microsoft).toList();

  bool get isGoogleConnected =>
      session.isGoogleSignedIn || deviceGoogleAccounts.isNotEmpty;
  bool get isMicrosoftConnected =>
      session.isMicrosoftSignedIn || deviceMicrosoftAccounts.isNotEmpty;
  DateTime? lastSyncedAt;

  String sourceFilter = 'all';
  String? departmentFilter;
  String searchQuery = '';
  String? selectedContactId;

  Future<void> initialize() async {
    isLoading = true;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    final savedTheme = prefs.getString(_kThemeMode);
    if (savedTheme == 'light') {
      themeMode = ThemeMode.light;
    } else if (savedTheme == 'dark') {
      themeMode = ThemeMode.dark;
    } else {
      themeMode = ThemeMode.system;
    }

    _favoriteIds = (prefs.getStringList(_kFavoriteIds) ?? []).toSet();

    session = await _auth.loadSession();
    oauthConfig = await _auth.loadConfig();

    _setContacts(await _repo.getCachedContacts());
    notifyListeners();

    // Auto-reload whenever Android finishes syncing an account's contacts.
    _bridge.setOnContactsChanged(() => syncNow(silent: true));

    await syncNow(silent: true);
  }

  /// Directly replaces contacts (also useful for benchmarking & tests).
  void setContactsForTest(List<AppContact> contacts) {
    for (final c in contacts) {
      c.matchesNormalizedQuery('', '');
      c.acronym;
      c.phoneDigits;
      c.groupLetter;
      c.subtitle;
    }
    _setContacts(contacts);
    notifyListeners();
  }

  void _setContacts(List<AppContact> contacts) {
    _allContacts = contacts;
    if (_allContacts.isNotEmpty &&
        !_allContacts.any((c) => c.id == selectedContactId)) {
      selectedContactId = _allContacts.first.id;
    }

    final deptSet = <String>{};
    final sCounts = <String, int>{'all': _allContacts.length};
    final dCounts = <String, int>{};

    for (final c in _allContacts) {
      for (final s in c.sources) {
        sCounts[s] = (sCounts[s] ?? 0) + 1;
      }
      final dept = c.department?.trim();
      if (dept != null && dept.isNotEmpty) {
        deptSet.add(dept);
        dCounts[dept] = (dCounts[dept] ?? 0) + 1;
      }
    }

    _cachedDepartments = deptSet.toList()..sort();
    _sourceCounts = sCounts;
    _deptCounts = dCounts;
    _invalidateFilteredViews();
  }

  void _invalidateFilteredViews() {
    _cachedAllView = null;
    _cachedDomainView = null;
  }

  FlatContactView _buildFlatView({required bool domainOnly}) {
    final normQ = AppContact.removeVietnameseDiacritics(searchQuery.trim());
    final digitsQ = normQ.replaceAll(RegExp(r'[^\d]'), '');

    final filtered = <AppContact>[];
    for (final c in _allContacts) {
      if (domainOnly && !c.isDomainContact) continue;
      if (sourceFilter != 'all' && !c.sources.contains(sourceFilter)) continue;
      if (departmentFilter != null && c.department != departmentFilter) continue;
      if (normQ.isNotEmpty && !c.matchesNormalizedQuery(normQ, digitsQ)) {
        continue;
      }
      filtered.add(c);
    }

    if (filtered.isEmpty) return FlatContactView.empty;

    final entries = <ContactListEntry>[];
    final letters = <String>[];
    final letterPositions = <String, ({int headers, int rows})>{};
    var rows = 0;

    final grouped = <String, List<AppContact>>{};
    for (final c in filtered) {
      grouped.putIfAbsent(c.groupLetter, () => []).add(c);
    }
    final sortedLetters = grouped.keys.toList()..sort();

    for (final letter in sortedLetters) {
      final group = grouped[letter]!;
      letters.add(letter);
      letterPositions[letter] = (headers: letters.length - 1, rows: rows);
      entries.add(ContactSectionHeaderEntry(letter));

      for (var i = 0; i < group.length; i++) {
        entries.add(
          ContactRowEntry(
            contact: group[i],
            isFirstInGroup: i == 0,
            isLastInGroup: i == group.length - 1,
          ),
        );
      }
      rows += group.length;
    }

    return FlatContactView(
      contacts: filtered,
      entries: entries,
      letters: letters,
      letterPositions: letterPositions,
    );
  }

  FlatContactView flatView({bool domainOnly = false}) {
    if (domainOnly) {
      return _cachedDomainView ??= _buildFlatView(domainOnly: true);
    }
    return _cachedAllView ??= _buildFlatView(domainOnly: false);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await prefs.setString(_kThemeMode, value);
  }

  bool isFavorite(String id) => _favoriteIds.contains(id);

  List<AppContact> get favoriteContacts =>
      _allContacts.where((c) => _favoriteIds.contains(c.id)).toList();

  Future<void> toggleFavorite(String id) async {
    HapticFeedback.lightImpact();
    if (_favoriteIds.contains(id)) {
      _favoriteIds.remove(id);
    } else {
      _favoriteIds.add(id);
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kFavoriteIds, _favoriteIds.toList());
  }

  Future<bool> callContact(AppContact contact) async {
    final phone = contact.phoneNumber?.trim();
    if (phone == null || phone.isEmpty) return false;
    HapticFeedback.mediumImpact();
    return launchUrl(Uri(scheme: 'tel', path: phone));
  }

  List<AppContact> get allContacts => _allContacts;
  List<String> get departments => _cachedDepartments;

  List<AppContact> filteredContacts({bool domainOnly = false}) =>
      flatView(domainOnly: domainOnly).contacts;

  AppContact? get selectedContact {
    if (_allContacts.isEmpty) return null;
    for (final c in _allContacts) {
      if (c.id == selectedContactId) return c;
    }
    return _allContacts.first;
  }

  int countBySource(String source) => _sourceCounts[source] ?? 0;
  int countByDepartment(String dept) => _deptCounts[dept] ?? 0;

  void setSourceFilter(String source) {
    HapticFeedback.selectionClick();
    sourceFilter = source;
    departmentFilter = null;
    _invalidateFilteredViews();
    notifyListeners();
  }

  void setDepartmentFilter(String? dept) {
    HapticFeedback.selectionClick();
    departmentFilter = departmentFilter == dept ? null : dept;
    if (departmentFilter != null) sourceFilter = 'all';
    _invalidateFilteredViews();
    notifyListeners();
  }

  void setSearchQuery(String query) {
    if (searchQuery == query) return;
    searchQuery = query;
    _invalidateFilteredViews();
    notifyListeners();
  }

  void selectContact(String id) {
    if (selectedContactId == id) return;
    selectedContactId = id;
    notifyListeners();
  }

  Future<void> syncNow({bool silent = false}) async {
    if (_syncing) {
      _resyncQueued = true;
      return;
    }
    _syncing = true;
    isLoading = true;
    if (!silent) statusMessage = null;
    notifyListeners();

    try {
      final synced = await _repo.syncAll(session);
      _setContacts(synced);
      lastSyncedAt = DateTime.now();
      if (!silent) {
        statusMessage = 'Đã đồng bộ ${_allContacts.length} liên hệ';
      }
    } catch (e) {
      statusMessage = 'Lỗi đồng bộ: $e';
    } finally {
      await refreshDeviceAccounts(notify: false);
      _syncing = false;
      isLoading = false;
      notifyListeners();
    }
    if (_resyncQueued) {
      _resyncQueued = false;
      await syncNow(silent: true);
    }
  }

  Future<void> refreshDeviceAccounts({bool notify = true}) async {
    if (!AndroidAccountsBridge.isSupported) return;
    deviceAccounts = await _bridge.getAccounts();
    if (notify) notifyListeners();
  }

  /// When the user comes back from the system "Add account" screen or Outlook,
  /// trigger an account sync and reload automatically.
  void _resyncOnResume() {
    _resumeListener?.dispose();
    _resumeListener = AppLifecycleListener(
      onResume: () async {
        _resumeListener?.dispose();
        _resumeListener = null;
        await syncNow(silent: true);
        await _bridge.requestSync(
          deviceAccounts.where((a) => a.kind != AccountKind.other).toList(),
        );
      },
    );
  }

  String _describeAccounts(List<DeviceAccount> accs) {
    final total = accs.fold<int>(0, (sum, a) => sum + a.contactCount);
    return '${accs.map((a) => a.name).join(', ')} · $total liên hệ';
  }

  /// 1-tap "Kết nối Google" — like Google Contacts.
  /// Android: uses Google accounts already signed in on the phone (password +
  /// 2FA handled by Google's own system screen). Cloud API sign-in is used
  /// automatically when a Client ID is embedded.
  Future<String> connectGoogle({String? emailHint}) async {
    if (!AndroidAccountsBridge.isSupported) {
      return signInGoogle(emailHint: emailHint);
    }
    try {
      return await signInGoogle(emailHint: emailHint);
    } on CloudAuthNotConfigured {
      // Expected when no Client ID is embedded → device-account path.
    } catch (_) {
      // Cloud sign-in rejected → still connect via device accounts.
    }

    await syncNow(silent: true);
    final accs = deviceGoogleAccounts;
    if (accs.isNotEmpty) {
      await _bridge.requestSync(accs);
      return 'Đã kết nối Google: ${_describeAccounts(accs)}. Danh bạ tự cập nhật khi đồng bộ xong.';
    }

    await _bridge.openAddAccount(const [AndroidAccountsBridge.googleAccountType]);
    _resyncOnResume();
    return 'Đăng nhập Google (mật khẩu + 2FA) trên màn hình hệ thống. Quay lại AppContact, danh bạ sẽ tự tải.';
  }

  /// 1-tap "Kết nối Microsoft 365 / Outlook".
  /// Android: uses Exchange / Office 365 / Outlook accounts synced on the phone
  /// (works with corporate Conditional Access / Intune). Cloud Graph sign-in is
  /// used automatically when a Microsoft Client ID is embedded.
  Future<String> connectMicrosoft({String? emailHint}) async {
    if (!AndroidAccountsBridge.isSupported) {
      return signInMicrosoft(emailHint: emailHint);
    }
    try {
      return await signInMicrosoft(emailHint: emailHint);
    } on CloudAuthNotConfigured {
      // Expected when no Client ID is embedded → device-account path.
    } catch (_) {
      // Cloud sign-in rejected (e.g. Conditional Access 53003) → device path.
    }

    await syncNow(silent: true);
    final accs = deviceMicrosoftAccounts;
    if (accs.isNotEmpty) {
      await _bridge.requestSync(accs);
      return 'Đã kết nối Microsoft 365: ${_describeAccounts(accs)}. Danh bạ tự cập nhật khi đồng bộ xong.';
    }

    if (await _bridge.isPackageInstalled(AndroidAccountsBridge.outlookPackage)) {
      await _bridge.launchPackage(AndroidAccountsBridge.outlookPackage);
      _resyncOnResume();
      return 'Đã mở Outlook: đăng nhập email cơ quan (mật khẩu + 2FA), rồi vào Cài đặt → chọn tài khoản → bật "Đồng bộ danh bạ". Quay lại AppContact, danh bạ sẽ tự tải.';
    }

    final exchangeTypes = (await _bridge.getAuthenticatorTypes())
        .where((t) => AndroidAccountsBridge.kindOf(t) == AccountKind.microsoft)
        .toList();
    if (exchangeTypes.isNotEmpty) {
      await _bridge.openAddAccount(exchangeTypes);
      _resyncOnResume();
      return 'Chọn "Exchange / Office 365", nhập email cơ quan + mật khẩu + 2FA. Quay lại AppContact, danh bạ sẽ tự tải.';
    }

    await launchUrl(
      Uri.parse('market://details?id=${AndroidAccountsBridge.outlookPackage}'),
      mode: LaunchMode.externalApplication,
    );
    _resyncOnResume();
    return 'Cài Microsoft Outlook, đăng nhập email cơ quan và bật "Đồng bộ danh bạ". AppContact sẽ tự tải danh bạ khi bạn quay lại.';
  }

  /// Re-sync all connected device accounts now.
  Future<String> resyncDeviceAccounts() async {
    final accs =
        deviceAccounts.where((a) => a.kind != AccountKind.other).toList();
    await _bridge.requestSync(accs);
    await syncNow(silent: true);
    return 'Đang đồng bộ ${accs.length} tài khoản · ${_allContacts.length} liên hệ';
  }

  Future<void> openAddAnyAccount() async {
    await _bridge.openAddAccount();
    _resyncOnResume();
  }

  Future<void> openAccountSyncSettings() async {
    await _bridge.openSyncSettings();
    _resyncOnResume();
  }

  @override
  void dispose() {
    _resumeListener?.dispose();
    _bridge.setOnContactsChanged(null);
    themeModeListenable.dispose();
    super.dispose();
  }

  Future<String> signInGoogle({bool demo = false, String? emailHint}) async {
    isLoading = true;
    notifyListeners();
    try {
      session = await _auth.signInGoogle(demo: demo, emailHint: emailHint);
      await syncNow(silent: true);
      final modeLabel = session.googleDemoMode ? ' (Chế độ Demo)' : '';
      return 'Đã đăng nhập ${session.googleEmail}$modeLabel và tự động tải danh bạ!';
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<String> signInMicrosoft({bool demo = false, String? emailHint}) async {
    isLoading = true;
    notifyListeners();
    try {
      session = await _auth.signInMicrosoft(demo: demo, emailHint: emailHint);
      await syncNow(silent: true);
      final modeLabel = session.microsoftDemoMode ? ' (Chế độ Demo)' : '';
      return 'Đã đăng nhập ${session.microsoftEmail}$modeLabel và tự động tải danh bạ!';
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> signOutGoogle() async {
    session = await _auth.signOutGoogle();
    await syncNow(silent: true);
  }

  Future<void> signOutMicrosoft() async {
    session = await _auth.signOutMicrosoft();
    await syncNow(silent: true);
  }

  Future<String> signInCustomDomain({String? emailHint}) async {
    isLoading = true;
    notifyListeners();
    try {
      session = await _auth.signInCustomDomain(emailHint: emailHint);
      await syncNow(silent: true);
      return 'Đã đăng nhập ${session.customDomainEmail} (OIDC + 2FA) và tự động tải danh bạ!';
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> signOutCustomDomain() async {
    session = await _auth.signOutCustomDomain();
    await syncNow(silent: true);
  }

  Future<int> importFromFile() async {
    final count = await _repo.importContactsFromFile();
    if (count > 0) {
      await syncNow(silent: true);
    }
    return count;
  }

  Future<void> saveOAuthConfig(OAuthConfig config) async {
    await _auth.saveConfig(config);
    oauthConfig = config;
    notifyListeners();
  }
}
