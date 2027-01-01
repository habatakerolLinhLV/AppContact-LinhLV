import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/oauth_service.dart';
import '../../data/repositories/contact_repository.dart';
import '../../domain/models/contact_model.dart';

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

  ThemeMode themeMode = ThemeMode.system;
  DomainSession session = const DomainSession();
  OAuthConfig oauthConfig = const OAuthConfig();

  List<AppContact> _allContacts = [];
  Set<String> _favoriteIds = {};
  bool isLoading = false;
  String? statusMessage;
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

    _allContacts = await _repo.getCachedContacts();
    if (_allContacts.isNotEmpty) {
      selectedContactId = _allContacts.first.id;
    }
    notifyListeners();

    await syncNow(silent: true);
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

  List<String> get departments {
    final set = <String>{};
    for (final c in _allContacts) {
      final dept = c.department?.trim();
      if (dept != null && dept.isNotEmpty) set.add(dept);
    }
    return set.toList()..sort();
  }

  List<AppContact> filteredContacts({bool domainOnly = false}) {
    final q = searchQuery.trim();
    return _allContacts.where((c) {
      if (domainOnly && !c.isDomainContact) return false;
      if (sourceFilter != 'all' && !c.sources.contains(sourceFilter)) {
        return false;
      }
      if (departmentFilter != null && c.department != departmentFilter) {
        return false;
      }
      if (q.isNotEmpty && !c.matchesQuery(q)) return false;
      return true;
    }).toList();
  }

  AppContact? get selectedContact {
    if (_allContacts.isEmpty) return null;
    for (final c in _allContacts) {
      if (c.id == selectedContactId) return c;
    }
    return _allContacts.first;
  }

  int countBySource(String source) {
    if (source == 'all') return _allContacts.length;
    return _allContacts.where((c) => c.sources.contains(source)).length;
  }

  int countByDepartment(String dept) {
    return _allContacts.where((c) => c.department == dept).length;
  }

  void setSourceFilter(String source) {
    HapticFeedback.selectionClick();
    sourceFilter = source;
    departmentFilter = null;
    notifyListeners();
  }

  void setDepartmentFilter(String? dept) {
    HapticFeedback.selectionClick();
    departmentFilter = departmentFilter == dept ? null : dept;
    if (departmentFilter != null) sourceFilter = 'all';
    notifyListeners();
  }

  void setSearchQuery(String query) {
    searchQuery = query;
    notifyListeners();
  }

  void selectContact(String id) {
    selectedContactId = id;
    notifyListeners();
  }

  Future<void> syncNow({bool silent = false}) async {
    isLoading = true;
    if (!silent) statusMessage = null;
    notifyListeners();

    try {
      _allContacts = await _repo.syncAll(session);
      lastSyncedAt = DateTime.now();
      if (_allContacts.isNotEmpty &&
          !_allContacts.any((c) => c.id == selectedContactId)) {
        selectedContactId = _allContacts.first.id;
      }
      if (!silent) {
        statusMessage = 'Đã đồng bộ ${_allContacts.length} liên hệ';
      }
    } catch (e) {
      statusMessage = 'Lỗi đồng bộ: $e';
    } finally {
      isLoading = false;
      notifyListeners();
    }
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

  Future<void> saveOAuthConfig(OAuthConfig config) async {
    await _auth.saveConfig(config);
    oauthConfig = config;
    notifyListeners();
  }
}
