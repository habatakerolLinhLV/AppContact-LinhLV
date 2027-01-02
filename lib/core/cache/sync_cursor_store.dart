import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

/// A provider may fetch multiple pages and channels concurrently. Keep each
/// provider's cursor movements private until its complete snapshot is durable.
class CursorBatch {
  final _pending = <(SyncCursorStore, String), Future<void> Function()>{};
  Future<T> collect<T>(Future<T> Function() fetch) =>
      runZoned(fetch, zoneValues: {CursorBatch: this});

  Future<void> commit() async {
    for (final write in _pending.values) {
      await write();
    }
    _pending.clear();
  }
}

/// Persists incremental sync cursors (`syncToken` for Google People API and
/// `@odata.deltaLink` for Microsoft Graph) scoped by account email.
class SyncCursorStore {
  SyncCursorStore._() : _memoryOnly = false, _memory = {};
  SyncCursorStore.inMemory([Map<String, String>? initial])
    : _memoryOnly = true,
      _memory = Map<String, String>.of(initial ?? const {});

  static final SyncCursorStore instance = SyncCursorStore._();

  final bool _memoryOnly;
  final Map<String, String> _memory;

  static String _key(String provider, String channel, String accountEmail) {
    final norm = accountEmail.trim().toLowerCase();
    return 'sync_cursor_${provider}_${channel}_$norm';
  }

  Future<String?> read(
    String provider,
    String channel,
    String? accountEmail,
  ) async {
    if (accountEmail == null || accountEmail.trim().isEmpty) return null;
    final k = _key(provider, channel, accountEmail);
    if (_memoryOnly) return _memory[k];
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getString(k);
      return (v != null && v.isNotEmpty) ? v : null;
    } catch (_) {
      return _memory[k];
    }
  }

  Future<void> write(
    String provider,
    String channel,
    String? accountEmail,
    String? token,
  ) async {
    if (accountEmail == null || accountEmail.trim().isEmpty) return;
    final k = _key(provider, channel, accountEmail);
    final batch = Zone.current[CursorBatch] as CursorBatch?;
    if (batch != null) {
      batch._pending[(this, k)] = () => _persist(k, token);
      return;
    }
    await _persist(k, token);
  }

  Future<void> _persist(String k, String? token) async {
    void writeMem() {
      if (token == null || token.isEmpty) {
        _memory.remove(k);
      } else {
        _memory[k] = token;
      }
    }

    writeMem();
    if (_memoryOnly) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (token == null || token.isEmpty) {
        await prefs.remove(k);
      } else {
        await prefs.setString(k, token);
      }
    } catch (_) {}
  }

  Future<void> clearAccount(String provider, String? accountEmail) async {
    if (accountEmail == null || accountEmail.trim().isEmpty) return;
    final prefix = 'sync_cursor_${provider}_';
    final suffix = '_${accountEmail.trim().toLowerCase()}';
    _memory.removeWhere((k, _) => k.startsWith(prefix) && k.endsWith(suffix));
    if (_memoryOnly) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final toRemove = prefs
          .getKeys()
          .where((k) => k.startsWith(prefix) && k.endsWith(suffix))
          .toList();
      for (final k in toRemove) {
        await prefs.remove(k);
      }
    } catch (_) {}
  }
}
