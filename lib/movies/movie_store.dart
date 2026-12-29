import 'dart:convert';

import '../core/database.dart';
import '../xtream/models.dart';

class Progress {
  const Progress(this.position, this.duration);
  final Duration position;
  final Duration duration;
  double get fraction => duration.inMilliseconds == 0
      ? 0
      : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
}

/// Favorites, resume points and saved folder lists for one profile.
class MovieStore {
  MovieStore(this._database, this.profileId);

  static const _tooEarly = Duration(seconds: 20);
  static const cacheFor = Duration(hours: 6);

  final AppDatabase _database;
  final int profileId;

  int get _now => DateTime.now().millisecondsSinceEpoch;

  bool isFavorite(int movieId) => _database.db.select(
    'SELECT 1 FROM favorites WHERE profile_id = ? AND movie_id = ?',
    [profileId, movieId]).isNotEmpty;

  void setFavorite(Movie movie, bool favorite) => favorite
      ? _database.db.execute('INSERT OR REPLACE INTO favorites VALUES (?, ?, ?, ?)',
          [profileId, movie.id, jsonEncode(movie.toJson()), _now])
      : _database.db.execute(
          'DELETE FROM favorites WHERE profile_id = ? AND movie_id = ?',
          [profileId, movie.id]);

  List<Movie> favorites() => _movies(
      'SELECT movie FROM favorites WHERE profile_id = ? ORDER BY added DESC');

  List<Movie> inProgress() => _movies(
      'SELECT movie FROM progress WHERE profile_id = ? ORDER BY updated DESC');

  List<Movie> _movies(String sql) => _database.db
      .select(sql, [profileId])
      .map((row) => Movie.tryParse(jsonDecode(row['movie'] as String)))
      .nonNulls
      .toList();

  Progress? progress(int movieId) {
    final rows = _database.db.select(
      'SELECT position_ms, duration_ms FROM progress '
      'WHERE profile_id = ? AND movie_id = ?', [profileId, movieId]);
    if (rows.isEmpty) return null;
    return Progress(Duration(milliseconds: rows.first['position_ms'] as int),
        Duration(milliseconds: rows.first['duration_ms'] as int));
  }

  /// Keeps the place, or forgets it once the movie is nearly over.
  void saveProgress(Movie movie, Duration position, Duration duration) {
    if (duration <= Duration.zero || position < _tooEarly) return;
    if (position.inMilliseconds > duration.inMilliseconds * 0.95) {
      return clearProgress(movie.id);
    }
    _database.db.execute('INSERT OR REPLACE INTO progress VALUES (?, ?, ?, ?, ?, ?)', [
      profileId, movie.id, jsonEncode(movie.toJson()),
      position.inMilliseconds, duration.inMilliseconds, _now,
    ]);
  }

  void clearProgress(int movieId) => _database.db.execute(
    'DELETE FROM progress WHERE profile_id = ? AND movie_id = ?',
    [profileId, movieId]);

  void clearAllProgress() => _database.db.execute(
    'DELETE FROM progress WHERE profile_id = ?', [profileId]);

  void clearFavorites() => _database.db.execute(
    'DELETE FROM favorites WHERE profile_id = ?', [profileId]);

  /// The last volume used, shared by every movie and profile on this PC.
  double get volume {
    final saved = double.tryParse(_database.setting('volume') ?? '');
    return saved == null || !saved.isFinite ? 100 : saved.clamp(0, 100);
  }

  set volume(double value) => _database.setSetting('volume', '$value');

  /// Returns saved text; [anyAge] is used when the server can't be reached.
  String? cached(String key, {bool anyAge = false}) {
    final rows = _database.db.select(
      'SELECT body FROM cache WHERE profile_id = ? AND key = ? AND fetched > ?',
      [profileId, key, anyAge ? 0 : _now - cacheFor.inMilliseconds]);
    return rows.isEmpty ? null : rows.first['body'] as String;
  }

  void cache(String key, String body) => _database.db.execute(
    'INSERT OR REPLACE INTO cache VALUES (?, ?, ?, ?)',
    [profileId, key, body, _now]);
}
