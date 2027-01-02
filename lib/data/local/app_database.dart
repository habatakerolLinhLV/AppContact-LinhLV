import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../domain/models/contact_model.dart';

class AppDatabase {
  AppDatabase._() : _pathOverride = null;
  AppDatabase.forTesting(String path) : _pathOverride = path;

  final String? _pathOverride;
  static final AppDatabase instance = AppDatabase._();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDb();
    return _db!;
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null) await db.close();
  }

  Future<Database> _initDb() async {
    if (!kIsWeb &&
        (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final dbPath =
        _pathOverride ??
        p.join(
          (await getApplicationDocumentsDirectory()).path,
          'app_contact_v1.db',
        );

    return openDatabase(
      dbPath,
      version: 6,
      onCreate: (db, version) async {
        await _createSnapshots(db);
        await _createSnapshotChunks(db);
        await db.execute('''
          CREATE TABLE contacts (
            id TEXT PRIMARY KEY,
            display_name TEXT NOT NULL,
            search_key TEXT NOT NULL,
            phone_number TEXT,
            email TEXT,
            phones_json TEXT,
            emails_json TEXT,
            department TEXT,
            job_title TEXT,
            office_location TEXT,
            photo_url TEXT,
            sources_json TEXT NOT NULL,
            notes TEXT,
            profiles_json TEXT,
            updated_at INTEGER NOT NULL
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_contacts_search ON contacts(search_key)',
        );
        await db.execute(
          'CREATE INDEX idx_contacts_name ON contacts(display_name)',
        );
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 5) {
          await db.execute(
            'ALTER TABLE contacts ADD COLUMN profiles_json TEXT',
          );
        }
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE contacts ADD COLUMN photo_url TEXT');
        }
        if (oldVersion < 4) await _createSnapshots(db);
        if (oldVersion < 3) {
          await db.execute('ALTER TABLE contacts ADD COLUMN phones_json TEXT');
          await db.execute('ALTER TABLE contacts ADD COLUMN emails_json TEXT');
        }
        if (oldVersion < 6) {
          await _createSnapshotChunks(db);
        }
      },
    );
  }

  static Future<void> _createSnapshots(DatabaseExecutor db) => db.execute(
    'CREATE TABLE IF NOT EXISTS contact_source_snapshot (id INTEGER PRIMARY KEY, payload TEXT NOT NULL)',
  );

  static Future<void> _createSnapshotChunks(DatabaseExecutor db) => db.execute(
    'CREATE TABLE IF NOT EXISTS contact_source_snapshot_chunks (chunk_key TEXT PRIMARY KEY, source_key TEXT NOT NULL, chunk_index INTEGER NOT NULL, payload TEXT NOT NULL)',
  );

  static const int _snapshotChunkSize = 400;

  /// Read only the account identifiers, not the JSON payloads.
  Future<Set<String>> snapshotKeys() async {
    final db = await database;
    final rows = await db.query(
      'contact_source_snapshot_chunks',
      distinct: true,
      columns: ['source_key'],
    );
    return rows.map((row) => row['source_key'] as String).toSet();
  }

  // No row means a pre-upgrade cache still lacks unmerged source records.
  Future<Map<String, List<AppContact>>?> readSourceSnapshots() async {
    final db = await database;
    final chunkRows = await db.query(
      'contact_source_snapshot_chunks',
      orderBy: 'source_key ASC, chunk_index ASC',
    );
    if (chunkRows.isNotEmpty) {
      final result = <String, List<AppContact>>{};
      for (final row in chunkRows) {
        final sourceKey = row['source_key'] as String;
        final decoded = jsonDecode(row['payload'] as String) as List;
        final items = decoded
            .map((e) => AppContact.fromMap(Map<String, Object?>.from(e as Map)))
            .toList();
        result.putIfAbsent(sourceKey, () => []).addAll(items);
      }
      return result;
    }

    // Legacy single-row fallback (wrapped in try/catch in case an existing row
    // exceeded Android's 2MB SQLite CursorWindow limit).
    try {
      final rows = await db.query('contact_source_snapshot', where: 'id = 1');
      if (rows.isEmpty) return null;
      final data =
          jsonDecode(rows.single['payload'] as String) as Map<String, dynamic>;
      return data.map(
        (key, value) => MapEntry(
          key,
          (value as List)
              .map(
                (row) =>
                    AppContact.fromMap(Map<String, Object?>.from(row as Map)),
              )
              .toList(),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<AppContact>> getAllContacts() async {
    final db = await database;
    final rows = await db.query(
      'contacts',
      orderBy: 'display_name COLLATE NOCASE ASC',
    );
    return rows.map(AppContact.fromMap).toList();
  }

  Future<List<AppContact>> searchContacts(String query) async {
    final db = await database;
    final normalized = AppContact.removeVietnameseDiacritics(query.trim());
    if (normalized.isEmpty) {
      return getAllContacts();
    }
    final rows = await db.query(
      'contacts',
      where: 'search_key LIKE ?',
      whereArgs: ['%$normalized%'],
      orderBy: 'display_name COLLATE NOCASE ASC',
    );
    return rows.map(AppContact.fromMap).toList();
  }

  Future<List<AppContact>> localContacts() async {
    final db = await database;
    final exists = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='local_contacts'",
    );
    if (exists.isEmpty) return [];
    return (await db.query('local_contacts'))
        .map(
          (r) => AppContact.fromMap(
            Map<String, Object?>.from(
              jsonDecode(r['payload'] as String) as Map,
            ),
          ),
        )
        .toList();
  }

  Future<void> replaceAllContacts(
    List<AppContact> items, {
    Map<String, List<AppContact>>? snapshots,
    AppContact? local,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      if (local != null) {
        await txn.execute(
          'CREATE TABLE IF NOT EXISTS local_contacts (id TEXT PRIMARY KEY, payload TEXT NOT NULL)',
        );
        await txn.insert('local_contacts', {
          'id': local.id,
          'payload': jsonEncode(local.toMap()),
        });
      }
      await txn.delete('contacts');
      final batch = txn.batch();
      for (final item in items) {
        batch.insert(
          'contacts',
          item.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
      if (snapshots != null) {
        await txn.delete('contact_source_snapshot');
        await txn.delete('contact_source_snapshot_chunks');
        final snapBatch = txn.batch();
        for (final entry in snapshots.entries) {
          final list = entry.value;
          if (list.isEmpty) {
            snapBatch.insert('contact_source_snapshot_chunks', {
              'chunk_key': '${entry.key}#0',
              'source_key': entry.key,
              'chunk_index': 0,
              'payload': '[]',
            });
            continue;
          }
          var chunkIdx = 0;
          for (var i = 0; i < list.length; i += _snapshotChunkSize) {
            final end = (i + _snapshotChunkSize < list.length)
                ? i + _snapshotChunkSize
                : list.length;
            final chunkMaps = list
                .sublist(i, end)
                .map((item) => item.toMap())
                .toList();
            snapBatch.insert('contact_source_snapshot_chunks', {
              'chunk_key': '${entry.key}#$chunkIdx',
              'source_key': entry.key,
              'chunk_index': chunkIdx,
              'payload': jsonEncode(chunkMaps),
            });
            chunkIdx++;
          }
        }
        await snapBatch.commit(noResult: true);
      }
    });
  }
}
