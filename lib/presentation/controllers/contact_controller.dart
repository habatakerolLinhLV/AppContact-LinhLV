import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/oauth_service.dart';
import '../../core/cache/avatar_cache_service.dart';
import '../../core/cache/sync_cursor_store.dart';
import '../../core/utils/phone_normalizer.dart';
import '../../data/datasources/android_accounts_ds.dart';
import '../../data/datasources/file_import_ds.dart';
import '../../data/local/app_database.dart';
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
  ContactController({ContactRepository? repository, OAuthService? authService})
    : _repo = repository ?? ContactRepository(),
      _auth = authService ?? OAuthService.instance;

  final ContactRepository _repo;
  final OAuthService _auth;

  static const _kThemeMode = 'app_theme_mode';
  static const _kFavoriteIds = 'app_favorite_contact_ids';
  static const _kFontScale = 'app_font_scale';
  static const _kDefaultSim = 'app_default_sim';
  static const _kDirectCall = 'app_direct_call';
  static const _kSwipeRight = 'app_swipe_right_action';
  static const _kSwipeLeft = 'app_swipe_left_action';
  static const _kHideUnnamed = 'app_hide_unnamed';
  static const _kRecentQueries = 'app_recent_search_queries';
  static const _kRecentContactIds = 'app_recent_contact_ids';
  static const _kLastSaveAccount = 'app_last_save_account_key';
  static const _kPortalUrl = 'app_corporate_portal_url';
  static const _kSortByFirstName = 'app_sort_by_first_name';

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
  final ValueNotifier<ThemeMode> themeModeListenable = ValueNotifier(
    ThemeMode.system,
  );
  ThemeMode get themeMode => themeModeListenable.value;
  set themeMode(ThemeMode mode) => themeModeListenable.value = mode;

  final ValueNotifier<double> fontScaleListenable = ValueNotifier(1.0);
  double get fontScale => fontScaleListenable.value;

  int? defaultSimIndex;
  bool directCallEnabled = true;
  String swipeRightAction = 'call';
  String swipeLeftAction = 'favorite';
  bool hideUnnamedContacts = false;
  bool sortByFirstName = true;
  List<String> recentSearchQueries = [];
  List<String> recentContactIds = [];
  String? lastSaveAccountKey;
  String portalUrl = 'https://outlook.office.com/people';
  String? lastUpdateMessage;
  DomainSession session = const DomainSession();
  OAuthConfig oauthConfig = const OAuthConfig();

  List<AppContact> _allContacts = [];
  Set<String> _favoriteIds = {};
  List<String> _cachedDepartments = [];
  Map<String, int> _sourceCounts = {};
  Map<String, int> _deptCounts = {};

  List<AppContact>? _favorites;
  List<AppContact>? _previousAll;
  List<AppContact>? _previousDomain;
  List<String> _groupOrder = const [];
  static final _nonDigits = RegExp(r'[^\d]');

  FlatContactView? _cachedAllView;
  FlatContactView? _cachedDomainView;

  bool isLoading = false;
  bool isBackgroundSyncing = false;
  bool _resyncQueued = false;
  Future<void> _workTail = Future<void>.value();
  Future<void>? _scheduledSync;
  bool _disposed = false;
  String? syncWarning;

  Future<T> _enqueue<T>(Future<T> Function() job) {
    final work = _workTail.then((_) {
      if (_disposed) throw StateError('Controller disposed');
      return job();
    });
    _workTail = work.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return work;
  }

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

    unawaited(AvatarCacheService.instance.ensureInitialized());

    // Preferences and account identity load concurrently. Check ownership
    // before rendering cache. OAuth settings can finish after first paint.
    final prefsFuture = SharedPreferences.getInstance();
    final sessionFuture = _auth.loadSession();
    final configFuture = _auth.loadConfig();
    final cachedFuture = sessionFuture
        .then(_repo.startupContacts)
        .onError((Object _, StackTrace _) => const <AppContact>[]);

    final prefs = await prefsFuture;
    final savedTheme = prefs.getString(_kThemeMode);
    if (savedTheme == 'light') {
      themeMode = ThemeMode.light;
    } else if (savedTheme == 'dark') {
      themeMode = ThemeMode.dark;
    } else {
      themeMode = ThemeMode.system;
    }

    _favoriteIds = (prefs.getStringList(_kFavoriteIds) ?? []).toSet();
    fontScaleListenable.value = (prefs.getDouble(_kFontScale) ?? 1.0).clamp(
      0.85,
      1.4,
    );
    final savedSim = prefs.getInt(_kDefaultSim);
    defaultSimIndex = (savedSim != null && savedSim >= 0) ? savedSim : null;
    directCallEnabled = prefs.getBool(_kDirectCall) ?? true;
    swipeRightAction = prefs.getString(_kSwipeRight) ?? 'call';
    swipeLeftAction = prefs.getString(_kSwipeLeft) ?? 'favorite';
    hideUnnamedContacts = prefs.getBool(_kHideUnnamed) ?? false;
    sortByFirstName = prefs.getBool(_kSortByFirstName) ?? true;
    recentSearchQueries = prefs.getStringList(_kRecentQueries) ?? [];
    recentContactIds = prefs.getStringList(_kRecentContactIds) ?? [];
    lastSaveAccountKey = prefs.getString(_kLastSaveAccount);
    portalUrl =
        prefs.getString(_kPortalUrl) ?? 'https://outlook.office.com/people';

    session = await sessionFuture;
    final initialCached = await cachedFuture;
    if (_disposed) return;

    if (initialCached.isNotEmpty) {
      _setContacts(initialCached);
      isLoading = false;
      notifyListeners();
    }

    oauthConfig = await configFuture;
    if (_disposed) return;

    // Auto-reload whenever Android finishes syncing an account's contacts.
    _bridge.setOnContactsChanged(() => syncNow(silent: true));

    await syncNow(silent: true);
  }

  /// Fast O(N) structural equality check so background syncs skip UI rebuilds
  /// when the contact list did not change.
  static bool sameContactList(List<AppContact> a, List<AppContact> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i];
      final y = b[i];
      if (x.id != y.id ||
          x.displayName != y.displayName ||
          x.department != y.department ||
          x.jobTitle != y.jobTitle ||
          !listEquals(x.sources, y.sources) ||
          !listEquals(x.profiles, y.profiles) ||
          x.subtitle != y.subtitle ||
          x.photoUrl != y.photoUrl ||
          x.officeLocation != y.officeLocation ||
          x.notes != y.notes ||
          x.phones.length != y.phones.length ||
          x.emails.length != y.emails.length) {
        return false;
      }
      for (var j = 0; j < x.phones.length; j++) {
        if (x.phones[j] != y.phones[j]) return false;
      }
      for (var j = 0; j < x.emails.length; j++) {
        if (x.emails[j] != y.emails[j]) return false;
      }
    }
    return true;
  }

  Future<void> setSortByFirstName(bool value) async {
    if (sortByFirstName == value) return;
    HapticFeedback.selectionClick();
    sortByFirstName = value;
    _setContacts(_allContacts);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kSortByFirstName, value);
  }

  /// Directly replaces contacts (also useful for benchmarking & tests).
  void setContactsForTest(List<AppContact> contacts) {
    _setContacts(contacts);
    notifyListeners();
  }

  void _setContacts(List<AppContact> contacts, {bool alreadySorted = false}) {
    _allContacts = alreadySorted
        ? contacts
        : ContactRepository.sortContacts(
            contacts,
            byFirstName: sortByFirstName,
          );
    _favorites = null;
    final letters = <String>{};
    if (_allContacts.isNotEmpty &&
        !_allContacts.any((c) => c.id == selectedContactId)) {
      selectedContactId = _allContacts.first.id;
    }

    final deptSet = <String>{};
    final sCounts = <String, int>{'all': _allContacts.length};
    final dCounts = <String, int>{};

    for (final c in _allContacts) {
      letters.add(c.groupLetterFor(byFirstName: sortByFirstName));
      for (final s in c.sources) {
        sCounts[s] = (sCounts[s] ?? 0) + 1;
      }
      final dept = c.department?.trim();
      if (dept != null && dept.isNotEmpty) {
        deptSet.add(dept);
        dCounts[dept] = (dCounts[dept] ?? 0) + 1;
      }
    }

    _groupOrder = letters.toList()..sort(AppContact.compareGroupLetters);
    _cachedDepartments = deptSet.toList()..sort();
    _sourceCounts = sCounts;
    _deptCounts = dCounts;
    _invalidateFilteredViews();
  }

  void _invalidateFilteredViews() {
    _previousAll = null;
    _previousDomain = null;
    _cachedAllView = null;
    _cachedDomainView = null;
    _lastRankNormQ = null;
    _lastRankHits = const [];
  }

  FlatContactView _buildFlatView({required bool domainOnly}) {
    final normQ = AppContact.removeVietnameseDiacritics(searchQuery.trim());
    final digitsQ = normQ.replaceAll(_nonDigits, '');

    final candidates = domainOnly ? _previousDomain : _previousAll;
    final grouped = <String, List<AppContact>>{};
    final filtered = <AppContact>[];
    for (final c in candidates ?? _allContacts) {
      if (domainOnly && !c.isDomainContact) continue;
      if (hideUnnamedContacts && isUnnamedContact(c)) continue;
      if (sourceFilter != 'all' && !c.sources.contains(sourceFilter)) continue;
      if (departmentFilter != null && c.department != departmentFilter) {
        continue;
      }
      if (normQ.isNotEmpty && !c.matchesNormalizedQuery(normQ, digitsQ)) {
        continue;
      }
      filtered.add(c);
      final letter = c.groupLetterFor(byFirstName: sortByFirstName);
      (grouped[letter] ??= <AppContact>[]).add(c);
    }

    if (filtered.isEmpty) return FlatContactView.empty;

    final entries = <ContactListEntry>[];
    final letters = <String>[];
    final letterPositions = <String, ({int headers, int rows})>{};
    var rows = 0;

    for (final letter in _groupOrder) {
      final group = grouped[letter];
      if (group == null) continue;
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
      final view = _cachedDomainView ??= _buildFlatView(domainOnly: true);
      _previousDomain = null;
      return view;
    }
    final view = _cachedAllView ??= _buildFlatView(domainOnly: false);
    _previousAll = null;
    return view;
  }

  static final RegExp _unnamedRe = RegExp(r'^[+\d\s().-]+$');
  static bool isUnnamedContact(AppContact c) =>
      _unnamedRe.hasMatch(c.displayName.trim());

  String? _lastRankNormQ;
  bool _lastRankDomainOnly = false;
  String _lastRankSource = 'all';
  String? _lastRankDept;
  bool _lastRankHideUnnamed = false;
  List<AppContact> _lastRankHits = const [];

  /// Ranked search results ordered from BEST match (index 0) to weakest match,
  /// ideal for `ListView.builder(reverse: true)` so the most exact match sits
  /// at the very bottom right above the search bar for 1-handed tapping.
  List<AppContact> rankedSearchResults({bool domainOnly = false}) {
    final normQ = AppContact.removeVietnameseDiacritics(searchQuery.trim());
    if (normQ.isEmpty) return const [];
    final digitsQ = normQ.replaceAll(_nonDigits, '');

    final canNarrow =
        _lastRankNormQ != null &&
        _lastRankDomainOnly == domainOnly &&
        _lastRankSource == sourceFilter &&
        _lastRankDept == departmentFilter &&
        _lastRankHideUnnamed == hideUnnamedContacts &&
        normQ.startsWith(_lastRankNormQ!) &&
        (digitsQ.length >= 3) ==
            (_lastRankNormQ!.replaceAll(_nonDigits, '').length >= 3);

    final pool = canNarrow ? _lastRankHits : _allContacts;

    // 1-pass O(N) bucketed scoring (zero tuple allocations, zero O(N log N) sort).
    final b100 = <AppContact>[];
    final b98 = <AppContact>[];
    final b88 = <AppContact>[];
    final b82 = <AppContact>[];
    final b78 = <AppContact>[];
    final b70 = <AppContact>[];
    final b65 = <AppContact>[];
    final b55 = <AppContact>[];
    final b40 = <AppContact>[];

    final checkDigits = digitsQ.length >= 3;
    for (final c in pool) {
      if (!canNarrow) {
        if (domainOnly && !c.isDomainContact) continue;
        if (hideUnnamedContacts && isUnnamedContact(c)) continue;
        if (sourceFilter != 'all' && !c.sources.contains(sourceFilter)) {
          continue;
        }
        if (departmentFilter != null && c.department != departmentFilter) {
          continue;
        }
      }
      if (!c.matchesNormalizedQuery(normQ, digitsQ)) continue;

      if (c.acronym == normQ) {
        b100.add(c);
      } else if (c.normalizedName == normQ) {
        b98.add(c);
      } else if (c.acronym.startsWith(normQ)) {
        b88.add(c);
      } else if (c.normalizedName.startsWith(normQ)) {
        b82.add(c);
      } else {
        var wordScore = 0;
        for (final word in c.normalizedWords) {
          if (word == normQ) {
            wordScore = 78;
            break;
          }
          if (word.startsWith(normQ)) wordScore = 70;
        }
        if (wordScore == 78) {
          b78.add(c);
        } else if (wordScore == 70) {
          b70.add(c);
        } else if (checkDigits && c.phoneDigits.contains(digitsQ)) {
          b65.add(c);
        } else if (c.acronym.contains(normQ)) {
          b55.add(c);
        } else {
          b40.add(c);
        }
      }
    }

    final result = <AppContact>[
      ...b100,
      ...b98,
      ...b88,
      ...b82,
      ...b78,
      ...b70,
      ...b65,
      ...b55,
      ...b40,
    ];
    _lastRankNormQ = normQ;
    _lastRankDomainOnly = domainOnly;
    _lastRankSource = sourceFilter;
    _lastRankDept = departmentFilter;
    _lastRankHideUnnamed = hideUnnamedContacts;
    _lastRankHits = result;
    return result;
  }

  Future<void> setPortalUrl(String raw) async {
    final trimmed = raw.trim();
    portalUrl = trimmed.isEmpty ? 'https://outlook.office.com/people' : trimmed;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPortalUrl, portalUrl);
  }

  Future<bool> openCorporatePortal() async {
    final uri = Uri.tryParse(portalUrl);
    if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
      return false;
    }
    return launchUrl(uri, mode: LaunchMode.inAppBrowserView);
  }

  Future<void> setLastSaveAccountKey(String key) async {
    lastSaveAccountKey = key;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLastSaveAccount, key);
  }

  Future<bool> updateContact({
    required AppContact original,
    required String name,
    required List<String> phones,
    required List<String> emails,
    String jobTitle = '',
    String department = '',
    String notes = '',
  }) => _enqueue(() async {
    var syncedAccount = '';
    var syncError = '';
    if (original.id.startsWith('sys_') && AndroidAccountsBridge.isSupported) {
      final rawId = int.tryParse(original.id.substring(4));
      if (rawId != null) {
        final res = await _bridge.updateSystemContact(
          rawId: rawId,
          name: name,
          phones: phones,
          emails: emails,
          title: jobTitle,
          department: department,
        );
        if (res == null) return false;
        syncedAccount = res;
      }
    } else if (original.id.startsWith('google_personal_people/') &&
        session.isGoogleSignedIn &&
        !session.googleDemoMode) {
      try {
        final token =
            await _auth.getValidGoogleAccessToken() ??
            session.googleAccessToken;
        if (token != null && token.isNotEmpty) {
          final resourceName = original.id.replaceFirst('google_personal_', '');
          String? company;
          String? dept = department.isEmpty ? null : department;
          if (dept != null && dept.contains(' · ')) {
            final parts = dept.split(' · ');
            company = parts.first.trim();
            dept = parts.sublist(1).join(' · ').trim();
          }
          await _auth.updateGoogleContactFull(
            changedFields: {
              if (original.displayName != name) 'names',
              if (!listEquals(original.phones, phones)) 'phoneNumbers',
              if (!listEquals(original.emails, emails)) 'emailAddresses',
              if ((original.department ?? '') != department ||
                  (original.jobTitle ?? '') != jobTitle)
                'organizations',
              if ((original.notes ?? '') != notes) 'biographies',
            },
            accessToken: token,
            resourceName: resourceName,
            displayName: name,
            phones: phones,
            emails: emails,
            company: company,
            department: dept,
            jobTitle: jobTitle.isEmpty ? null : jobTitle,
            address: null,
            notes: notes,
            clearEmptyFields: true,
          );
          syncedAccount = session.googleEmail ?? 'Google Contacts';
        }
      } catch (e) {
        syncError = e.toString();
      }
    }
    final updatedContact = original.copyWith(
      displayName: name,
      phones: phones,
      emails: emails,
      jobTitle: jobTitle.isEmpty ? null : jobTitle,
      department: department.isEmpty ? null : department,
      notes: notes.isEmpty ? null : notes,
      updatedAt: DateTime.now(),
    )..prepareForList();
    final updated = [
      for (final c in _allContacts)
        if (c.id == original.id) updatedContact else c,
    ];
    _setContacts(updated);
    try {
      await AppDatabase.instance.replaceAllContacts(
        updated,
        local: updatedContact.id.startsWith('local_') ? updatedContact : null,
      );
    } catch (_) {
      // Skip DB persistence in headless unit tests without path_provider.
    }
    lastUpdateMessage = syncedAccount.isNotEmpty
        ? 'Đã sửa & đẩy đồng bộ trực tiếp lên $syncedAccount'
        : syncError.isNotEmpty
        ? 'Đã lưu trên máy (lỗi đồng bộ Google: đăng nhập lại để cấp quyền sửa)'
        : 'Đã cập nhật liên hệ';
    if (!_disposed) notifyListeners();
    return true;
  });

  Future<bool> createDeviceAccountContact({
    required DeviceAccount account,
    required String name,
    required String phone,
    String email = '',
  }) => _enqueue(() async {
    final rawId = await _bridge.insertSystemContact(
      accountName: account.name,
      accountType: account.type,
      name: name,
      phone: phone,
      email: email,
    );
    if (rawId == null) return false;
    final src = AndroidAccountsBridge.sourceFor(account.type, account.name);
    final contact = AppContact(
      id: 'sys_$rawId',
      displayName: name,
      phoneNumber: phone,
      email: email.isEmpty ? null : email,
      sources: [src],
      notes: 'Đồng bộ từ tài khoản ${account.name} trên máy.',
      updatedAt: DateTime.now(),
    )..prepareForList();
    final updated = List<AppContact>.from(_allContacts)..add(contact);
    updated.sort((a, b) => a.normalizedName.compareTo(b.normalizedName));
    _setContacts(updated);
    if (!_disposed) notifyListeners();
    return true;
  });

  List<AppContact> get recentContacts {
    if (recentContactIds.isEmpty || _allContacts.isEmpty) return const [];
    final byId = <String, AppContact>{};
    for (final c in _allContacts) {
      byId[c.id] = c;
    }
    return [
      for (final id in recentContactIds)
        if (byId[id] != null) byId[id]!,
    ];
  }

  Future<void> recordRecentSearch(String rawQuery) async {
    final q = rawQuery.trim();
    if (q.isEmpty) return;
    recentSearchQueries = [
      q,
      ...recentSearchQueries.where((e) => e.toLowerCase() != q.toLowerCase()),
    ].take(8).toList();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kRecentQueries, recentSearchQueries);
  }

  Future<void> recordRecentContact(String id) async {
    if (id.isEmpty) return;
    recentContactIds = [
      id,
      ...recentContactIds.where((e) => e != id),
    ].take(5).toList();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kRecentContactIds, recentContactIds);
  }

  Future<void> clearRecentSearches() async {
    recentSearchQueries = [];
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kRecentQueries);
  }

  Future<void> setFontScale(double scale) async {
    final clamped = scale.clamp(0.85, 1.4);
    if (fontScaleListenable.value == clamped) return;
    fontScaleListenable.value = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kFontScale, clamped);
  }

  Future<void> setDefaultSimIndex(int? index) async {
    defaultSimIndex = index;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (index == null) {
      await prefs.remove(_kDefaultSim);
    } else {
      await prefs.setInt(_kDefaultSim, index);
    }
  }

  Future<void> setDirectCallEnabled(bool enabled) async {
    directCallEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kDirectCall, enabled);
  }

  Future<void> setSwipeRightAction(String action) async {
    swipeRightAction = action;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSwipeRight, action);
  }

  Future<void> setSwipeLeftAction(String action) async {
    swipeLeftAction = action;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSwipeLeft, action);
  }

  Future<void> setHideUnnamedContacts(bool hide) async {
    if (hideUnnamedContacts == hide) return;
    hideUnnamedContacts = hide;
    _invalidateFilteredViews();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kHideUnnamed, hide);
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
      _favorites ??= List<AppContact>.unmodifiable(
        _allContacts.where((c) => _favoriteIds.contains(c.id)),
      );

  Future<void> toggleFavorite(String id) async {
    HapticFeedback.lightImpact();
    if (_favoriteIds.contains(id)) {
      _favoriteIds.remove(id);
    } else {
      _favoriteIds.add(id);
    }
    _favorites = null;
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

  Future<bool> createContact(
    String source,
    String account,
    String name,
    String phone,
    String email,
  ) => _enqueue(() async {
    final google = source == 'google';
    final local = source == 'local';
    if (!local) {
      if (google
          ? session.googleDemoMode || session.googleEmail != account
          : source != 'microsoft' ||
                session.microsoftDemoMode ||
                session.microsoftEmail != account) {
        throw StateError('account');
      }
    }
    final raw = local
        ? DateTime.now().microsecondsSinceEpoch.toString()
        : await _auth.createPersonalContact(
            google: google,
            expected: account,
            name: name,
            phone: phone,
            email: email,
          );
    final contact = AppContact(
      id: local
          ? 'local_$raw'
          : google
          ? '${ContactSource.googlePersonal}_$raw'
          : 'ms_contact_$raw',
      displayName: name,
      phoneNumber: phone,
      email: email.isEmpty ? null : email,
      sources: [
        local
            ? ContactSource.device
            : google
            ? ContactSource.googlePersonal
            : ContactSource.microsoft365,
      ],
      updatedAt: DateTime.now(),
    );
    try {
      _setContacts(await _repo.rememberCreated(session, source, contact));
      if (!_disposed) notifyListeners();
      return true;
    } catch (_) {
      if (local) rethrow;
      return false; // Provider already accepted the write. Do not retry POST.
    }
  });

  void setSearchQuery(String query) {
    if (searchQuery == query) return;
    final before = AppContact.removeVietnameseDiacritics(searchQuery.trim());
    final after = AppContact.removeVietnameseDiacritics(query.trim());
    searchQuery = query;
    // At three digits a match can span phone separators for the first time.
    final narrow =
        before.isNotEmpty &&
        after.startsWith(before) &&
        (before.replaceAll(_nonDigits, '').length >= 3 ||
            after.replaceAll(_nonDigits, '').length < 3);
    _previousAll = narrow ? _cachedAllView?.contacts : null;
    _previousDomain = narrow ? _cachedDomainView?.contacts : null;
    _cachedAllView = null;
    _cachedDomainView = null;
    notifyListeners();
  }

  void selectContact(String id) {
    if (selectedContactId == id) return;
    selectedContactId = id;
    notifyListeners();
  }

  Future<void> syncNow({bool silent = false}) {
    if (_disposed) return Future<void>.value();
    final active = _scheduledSync;
    if (active != null) {
      _resyncQueued = true;
      return active;
    }
    final next =
        _enqueue(() async {
          await _performSync(silent: silent);
          if (_resyncQueued && !_disposed) {
            _resyncQueued = false;
            await _performSync(silent: true);
          }
        }).whenComplete(() {
          _scheduledSync = null;
          if (_resyncQueued && !_disposed) {
            _resyncQueued = false;
            // A notification may have arrived during the coalesced second run.
            syncNow(silent: true);
          }
        });
    _scheduledSync = next;
    return next;
  }

  Future<void> _performSync({required bool silent}) async {
    if (_disposed) return;
    final backgroundOnly = silent && _allContacts.isNotEmpty;
    if (backgroundOnly) {
      isBackgroundSyncing = true;
    } else {
      isLoading = true;
    }
    if (!silent) statusMessage = null;
    notifyListeners();
    try {
      final requestedSort = sortByFirstName;
      final result = await _repo.syncAll(session, byFirstName: requestedSort);
      if (_disposed) return;
      if (!sameContactList(_allContacts, result.contacts)) {
        _setContacts(
          result.contacts,
          alreadySorted: requestedSort == sortByFirstName,
        );
      }
      final failed = result.failedSources;
      syncWarning = failed.isEmpty
          ? null
          : 'Chưa cập nhật: ${failed.join(", ")}. Giữ dữ liệu cũ nếu có.';
      if (failed.isEmpty) lastSyncedAt = DateTime.now();
      if (!silent) {
        statusMessage =
            syncWarning ?? 'Đã đồng bộ ${_allContacts.length} liên hệ';
      }
    } catch (_) {
      if (!_disposed) {
        syncWarning =
            'Chưa đồng bộ được. Danh bạ đang hiển thị chưa được cập nhật.';
        statusMessage = syncWarning;
      }
    } finally {
      if (!_disposed) {
        try {
          await refreshDeviceAccounts(notify: false);
        } catch (_) {
          // Do not turn a device status lookup into a contact sync failure.
        }
      }
      isLoading = false;
      isBackgroundSyncing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _applyAccountChange(
    Future<DomainSession> Function() authenticate,
  ) => _enqueue(() async {
    final previous = session;
    session = await authenticate();
    try {
      final retained = await _repo.pruneInactive(session, previous: previous);
      if (_disposed) return;
      _setContacts(retained);
    } catch (_) {
      if (!_disposed) {
        _setContacts([]);
        syncWarning = 'Không đọc được dữ liệu sau khi đổi tài khoản. Hãy mở lại ứng dụng.';
        notifyListeners();
      }
      rethrow;
    }
    notifyListeners();
    await _performSync(silent: true);
  });

  Future<void> refreshDeviceAccounts({bool notify = true}) async {
    if (!AndroidAccountsBridge.isSupported) return;
    deviceAccounts = await _bridge.getAccounts();
    if (notify && !_disposed) notifyListeners();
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

    await _bridge.openAddAccount(const [
      AndroidAccountsBridge.googleAccountType,
    ]);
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

    if (await _bridge.isPackageInstalled(
      AndroidAccountsBridge.outlookPackage,
    )) {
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
    final accs = deviceAccounts
        .where((a) => a.kind != AccountKind.other)
        .toList();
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
    _disposed = true;
    _resumeListener?.dispose();
    _bridge.setOnContactsChanged(null);
    themeModeListenable.dispose();
    fontScaleListenable.dispose();
    super.dispose();
  }

  Future<String> signInGoogle({bool demo = false, String? emailHint}) async {
    isLoading = true;
    notifyListeners();
    try {
      await _applyAccountChange(
        () => _auth.signInGoogle(demo: demo, emailHint: emailHint),
      );
      final modeLabel = session.googleDemoMode ? ' (Chế độ Demo)' : '';
      return 'Đã đăng nhập ${session.googleEmail}$modeLabel. ${syncWarning ?? 'Đã cập nhật danh bạ.'}';
    } finally {
      isLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<String> signInMicrosoft({bool demo = false, String? emailHint}) async {
    isLoading = true;
    notifyListeners();
    try {
      await _applyAccountChange(
        () => _auth.signInMicrosoft(demo: demo, emailHint: emailHint),
      );
      final modeLabel = session.microsoftDemoMode ? ' (Chế độ Demo)' : '';
      return 'Đã đăng nhập ${session.microsoftEmail}$modeLabel. ${syncWarning ?? 'Đã cập nhật danh bạ.'}';
    } finally {
      isLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> signOutGoogle() async {
    final oldEmail = session.googleEmail;
    await SyncCursorStore.instance.clearAccount('google', oldEmail);
    await _applyAccountChange(_auth.signOutGoogle);
  }

  Future<void> signOutMicrosoft() async {
    final oldEmail = session.microsoftEmail;
    await SyncCursorStore.instance.clearAccount('ms', oldEmail);
    await _applyAccountChange(_auth.signOutMicrosoft);
  }

  Future<String> signInCustomDomain({String? emailHint}) async {
    isLoading = true;
    notifyListeners();
    try {
      await _applyAccountChange(
        () => _auth.signInCustomDomain(emailHint: emailHint),
      );
      return 'Đã đăng nhập ${session.customDomainEmail} (OIDC + 2FA). ${syncWarning ?? 'Đã cập nhật danh bạ.'}';
    } finally {
      isLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> signOutCustomDomain() async {
    await _applyAccountChange(_auth.signOutCustomDomain);
  }

  Future<int> importFromFile() async {
    final count = await _repo.importContactsFromFile();
    if (count > 0) {
      await syncNow(silent: true);
    }
    return count;
  }

  Future<String> exportSampleUploadCsv() =>
      FileImportDataSource().exportSampleCsv();

  Future<UploadDedupeResult?> pickAndAnalyzeUploadFile() async {
    final ds = FileImportDataSource();
    final parsed = await ds.pickContactsFromFile();
    if (parsed.isEmpty) return null;
    return FileImportDataSource.deduplicateForUpload(parsed, _allContacts);
  }

  Future<({int created, int updated})> syncUploadedContactsToGoogle({
    required List<AppContact> newContacts,
    List<UpdateUploadItem> toUpdate = const [],
    void Function(int done, int total)? onProgress,
  }) async {
    final total = newContacts.length + toUpdate.length;
    if (total == 0) return (created: 0, updated: 0);
    final token =
        await _auth.getValidGoogleAccessToken() ?? session.googleAccessToken;
    if (!session.isGoogleSignedIn ||
        session.googleDemoMode ||
        token == null ||
        token.isEmpty) {
      throw StateError(
        'Vui lòng đăng nhập tài khoản Google thật trước khi đẩy/cập nhật danh bạ lên Google.',
      );
    }

    ({String? company, String? dept}) splitOrg(String? raw) {
      if (raw != null && raw.contains(' · ')) {
        final parts = raw.split(' · ');
        return (
          company: parts.first.trim(),
          dept: parts.sublist(1).join(' · ').trim(),
        );
      }
      return (company: null, dept: raw);
    }

    var done = 0;
    var created = 0;
    var updated = 0;
    final createdLocal = <AppContact>[];
    final updatedById = <String, AppContact>{};

    for (final c in newContacts) {
      final org = splitOrg(c.department);
      final resourceName = await _auth.createGoogleContactFull(
        accessToken: token,
        displayName: c.displayName,
        phones: c.phones,
        emails: c.emails,
        company: org.company,
        department: org.dept,
        jobTitle: c.jobTitle,
        address: c.officeLocation,
        notes: c.notes,
      );
      createdLocal.add(
        c.copyWith(
          id: resourceName.isNotEmpty ? 'google_personal_$resourceName' : c.id,
          sources: const [ContactSource.googlePersonal],
        ),
      );
      created++;
      done++;
      onProgress?.call(done, total);
    }

    for (final item in toUpdate) {
      final m = item.mergedContact;
      final org = splitOrg(m.department);
      if (item.existing.id.startsWith('google_personal_people/')) {
        final resourceName = item.existing.id.replaceFirst(
          'google_personal_',
          '',
        );
        await _auth.updateGoogleContactFull(
          accessToken: token,
          resourceName: resourceName,
          displayName: m.displayName,
          phones: m.phones,
          emails: m.emails,
          company: org.company,
          department: org.dept,
          jobTitle: m.jobTitle,
          address: m.officeLocation,
          notes: m.notes,
        );
        updatedById[item.existing.id] = m;
      } else {
        // Contact existed locally/device/M365 but not in Google Personal -> create on Google
        final resourceName = await _auth.createGoogleContactFull(
          accessToken: token,
          displayName: m.displayName,
          phones: m.phones,
          emails: m.emails,
          company: org.company,
          department: org.dept,
          jobTitle: m.jobTitle,
          address: m.officeLocation,
          notes: m.notes,
        );
        updatedById[item.existing.id] = m.copyWith(
          id: resourceName.isNotEmpty ? 'google_personal_$resourceName' : m.id,
          sources: {...m.sources, ContactSource.googlePersonal}.toList(),
        );
      }
      updated++;
      done++;
      onProgress?.call(done, total);
    }

    if (createdLocal.isNotEmpty || updatedById.isNotEmpty) {
      final combined = [
        ...createdLocal,
        for (final c in _allContacts) updatedById[c.id] ?? c,
      ];
      _setContacts(combined);
      notifyListeners();
      try {
        await AppDatabase.instance.replaceAllContacts(_allContacts);
      } catch (_) {}
    }
    return (created: created, updated: updated);
  }

  PhoneNormalizePreview previewPhoneNormalization(
    PhoneNormalizeOptions options,
  ) {
    return PhoneNormalizer.preview(_allContacts, options);
  }

  Future<
    ({int localUpdated, int googleSynced, int deviceSynced, int googleFailed})
  >
  applyPhoneNormalization({
    required PhoneNormalizeOptions options,
    bool syncToGoogle = true,
    void Function(int done, int total)? onProgress,
  }) async {
    final preview = PhoneNormalizer.preview(_allContacts, options);
    if (preview.isEmpty) {
      return (
        localUpdated: 0,
        googleSynced: 0,
        deviceSynced: 0,
        googleFailed: 0,
      );
    }

    final updatedById = <String, AppContact>{};
    String? googleToken;
    if (syncToGoogle && session.isGoogleSignedIn && !session.googleDemoMode) {
      googleToken =
          await _auth.getValidGoogleAccessToken() ?? session.googleAccessToken;
    }

    var done = 0;
    final total = preview.changes.length;
    var googleSynced = 0;
    var deviceSynced = 0;
    var googleFailed = 0;

    for (final change in preview.changes) {
      final old = change.contact;
      final updated = old.copyWith(
        phoneNumber: change.newPhones.first,
        phones: change.newPhones,
        updatedAt: DateTime.now(),
      );
      updatedById[old.id] = updated;

      if (old.id.startsWith('sys_') && AndroidAccountsBridge.isSupported) {
        final rawId = int.tryParse(old.id.substring(4));
        if (rawId != null) {
          try {
            final res = await _bridge.updateSystemContact(
              rawId: rawId,
              name: updated.displayName,
              phones: updated.phones,
              emails: updated.emails,
              title: updated.jobTitle ?? '',
              department: updated.department ?? '',
            );
            if (res != null && res.isNotEmpty) deviceSynced++;
          } catch (_) {}
        }
      } else if (googleToken != null &&
          old.id.startsWith('google_personal_people/')) {
        try {
          final resourceName = old.id.replaceFirst('google_personal_', '');
          await _auth.updateGoogleContactPhones(
            accessToken: googleToken,
            resourceName: resourceName,
            phones: updated.phones,
          );
          googleSynced++;
        } catch (_) {
          googleFailed++;
        }
      }

      done++;
      onProgress?.call(done, total);
    }

    if (updatedById.isNotEmpty) {
      final next = [for (final c in _allContacts) updatedById[c.id] ?? c];
      _setContacts(next, alreadySorted: true);
      notifyListeners();
      try {
        await AppDatabase.instance.replaceAllContacts(_allContacts);
      } catch (_) {}
    }

    return (
      localUpdated: updatedById.length,
      googleSynced: googleSynced,
      deviceSynced: deviceSynced,
      googleFailed: googleFailed,
    );
  }

  Future<void> saveOAuthConfig(OAuthConfig config) async {
    await _auth.saveConfig(config);
    oauthConfig = config;
    notifyListeners();
  }
}
