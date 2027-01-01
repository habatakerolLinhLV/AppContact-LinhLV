import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../domain/models/contact_model.dart';

class AppDatabase {
  AppDatabase._();
  static final AppDatabase instance = AppDatabase._();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    if (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final dir = await getApplicationDocumentsDirectory();
    final dbPath = p.join(dir.path, 'app_contact_v1.db');

    return openDatabase(
      dbPath,
      version: 3,
      onCreate: (db, version) async {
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
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE contacts ADD COLUMN photo_url TEXT');
        }
        if (oldVersion < 3) {
          await db.execute('ALTER TABLE contacts ADD COLUMN phones_json TEXT');
          await db.execute('ALTER TABLE contacts ADD COLUMN emails_json TEXT');
        }
      },
    );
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

  Future<void> replaceAllContacts(List<AppContact> items) async {
    final db = await database;
    await db.transaction((txn) async {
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
    });
  }
}
