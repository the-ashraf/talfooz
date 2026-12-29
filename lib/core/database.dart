import 'package:sqlite3/sqlite3.dart';

/// The local database. Queries live next to the features that use them.
class AppDatabase {
  AppDatabase(this.db) {
    db.execute('PRAGMA foreign_keys = ON');
    if (db.userVersion < 1) {
      db.execute('''
        BEGIN;
        CREATE TABLE profiles (
          id INTEGER PRIMARY KEY, name TEXT NOT NULL, server TEXT NOT NULL,
          secret BLOB NOT NULL);
        CREATE TABLE favorites (
          profile_id INTEGER NOT NULL REFERENCES profiles ON DELETE CASCADE,
          movie_id INTEGER NOT NULL, movie TEXT NOT NULL, added INTEGER NOT NULL,
          PRIMARY KEY (profile_id, movie_id));
        CREATE TABLE progress (
          profile_id INTEGER NOT NULL REFERENCES profiles ON DELETE CASCADE,
          movie_id INTEGER NOT NULL, movie TEXT NOT NULL,
          position_ms INTEGER NOT NULL, duration_ms INTEGER NOT NULL,
          updated INTEGER NOT NULL, PRIMARY KEY (profile_id, movie_id));
        CREATE TABLE cache (
          profile_id INTEGER NOT NULL REFERENCES profiles ON DELETE CASCADE,
          key TEXT NOT NULL, body TEXT NOT NULL, fetched INTEGER NOT NULL,
          PRIMARY KEY (profile_id, key));
        CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
        PRAGMA user_version = 1;
        COMMIT;
      ''');
    }
  }

  factory AppDatabase.open(String path) => AppDatabase(sqlite3.open(path));

  final Database db;

  String? setting(String key) {
    final rows = db.select('SELECT value FROM settings WHERE key = ?', [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  void setSetting(String key, String value) => db.execute(
    'INSERT INTO settings VALUES (?, ?) '
    'ON CONFLICT (key) DO UPDATE SET value = excluded.value',
    [key, value],
  );
}
