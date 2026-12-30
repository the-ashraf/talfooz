import 'dart:async';

import 'package:flutter/foundation.dart' hide Category;

import '../core/activity_log.dart';
import '../core/database.dart';
import '../xtream/models.dart';
import '../xtream/xtream_client.dart';
import 'movie_store.dart';

enum MovieSort {
  server('Original order'),
  name('Name'),
  newest('Recently added'),
  rating('Rating');

  const MovieSort(this.label);
  final String label;
}

class MoviesController extends ChangeNotifier {
  MoviesController(this.client, this.store, this.log, this._database)
    : gridView = _database.setting('movie_view') != 'list';

  static const all = Category('app:all', 'All movies');
  static const favorites = Category('app:favorites', 'Favorites');
  static const continueWatching = Category('app:continue', 'Continue watching');

  final XtreamClient client;
  final MovieStore store;
  final ActivityLog log;
  final AppDatabase _database;

  List<Category> folders = const [continueWatching, favorites, all];
  Category folder = all;
  List<Movie> _loaded = const [];
  List<Movie> movies = const [];
  bool loading = false;
  String? error;
  String? notice;

  String query = '';
  MovieSort sort = MovieSort.server;
  bool gridView;

  Movie? selected;
  MovieInfo? info;
  bool infoLoading = false;
  String? infoError;

  // Replies to an older click are ignored by comparing these counters.
  int _folderRequest = 0;
  int _infoRequest = 0;
  bool _closed = false;

  Future<void> start() async {
    loading = true;
    _notify();
    try {
      final categories = await _load('categories', client.categoriesBody,
          XtreamClient.parseCategories, refresh: false);
      folders = [continueWatching, favorites, all, ...categories];
      await openFolder(categories.isEmpty ? all : categories.first);
    } on XtreamException catch (e) {
      loading = false;
      error = e.message;
      log.add('folders_failed', {'reason': e.message});
      _notify();
    }
  }

  Future<void> openFolder(Category next, {bool refresh = false}) async {
    final request = ++_folderRequest;
    folder = next;
    error = notice = null;
    _loaded = movies = const [];
    loading = true;
    log.add('folder_opened', {'folder': next.name, 'refresh': refresh});
    _notify();
    final watch = Stopwatch()..start();
    try {
      final result = switch (next.id) {
        'app:favorites' => store.favorites(),
        'app:continue' => store.inProgress(),
        _ => await _load(
            'movies:${next.id}',
            () => client.moviesBody(next.id == all.id ? null : next.id),
            XtreamClient.parseMovies,
            refresh: refresh),
      };
      if (request != _folderRequest || _closed) return;
      _loaded = result;
      _arrange();
      log.add('folder_loaded', {
        'folder': next.name, 'movies': result.length, 'ms': watch.elapsedMilliseconds});
      // A refresh keeps the open movie; another folder starts at its first one.
      final keep = refresh && result.any((m) => m.id == selected?.id);
      if (!keep) movies.isEmpty ? closePanel() : unawaited(select(movies.first));
    } on XtreamException catch (e) {
      if (request != _folderRequest || _closed) return;
      error = e.message;
      closePanel();
      log.add('folder_failed', {'folder': next.name, 'reason': e.message});
    }
    loading = false;
    _notify();
  }

  Future<T> _load<T>(String key, Future<String> Function() fetch,
      Future<T> Function(String) parse, {required bool refresh}) async {
    final saved = refresh ? null : store.cached(key);
    if (saved != null) return parse(saved);
    try {
      final body = await fetch();
      final result = await parse(body);
      if (!_closed) store.cache(key, body);
      return result;
    } on XtreamException {
      final old = _closed ? null : store.cached(key, anyAge: true);
      if (old == null) rethrow;
      notice = 'The server did not answer, so this is the last saved list.';
      return parse(old);
    }
  }

  void search(String text) {
    if (text == query) return;
    query = text;
    _arrange();
    log.add('search', {'text': text, 'folder': folder.name, 'results': movies.length});
    _notify();
  }

  void sortBy(MovieSort value) {
    sort = value;
    _arrange();
    log.add('sort', {'by': value.name});
    _notify();
  }

  void setGridView(bool value) {
    gridView = value;
    _database.setSetting('movie_view', value ? 'grid' : 'list');
    log.add('view_changed', {'view': value ? 'grid' : 'list'});
    _notify();
  }

  /// The whole folder in the chosen order, including movies hidden by a search.
  List<Movie> get folderMovies => _sorted('');

  void _arrange() => movies = _sorted(query);

  List<Movie> _sorted(String query) {
    final words = query.toLowerCase().split(' ').where((w) => w.isNotEmpty).toList();
    final result = words.isEmpty
        ? [..._loaded]
        : _loaded.where((m) => words.every((w) => m.searchName.contains(w) || w == '${m.number}')).toList();
    switch (sort) {
      case MovieSort.server:
        break;
      case MovieSort.name:
        result.sort((a, b) => a.searchName.compareTo(b.searchName));
      case MovieSort.newest:
        result.sort((a, b) => b.added.compareTo(a.added));
      case MovieSort.rating:
        result.sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0));
    }
    return result;
  }

  Future<void> select(Movie movie) async {
    // Clicking the open movie again must not reload it, unless loading failed.
    if (movie.id == selected?.id && infoError == null) {
      selected = movie; // Its number can differ in another folder.
      return _notify();
    }
    final request = ++_infoRequest;
    selected = movie;
    info = null;
    infoError = null;
    infoLoading = true;
    log.add('movie_opened', {'id': movie.id, 'title': movie.name});
    _notify();
    MovieInfo? result;
    String? failure;
    try {
      result = await client.movieInfo(movie.id);
      log.add('movie_info', {'id': movie.id, 'thin': result.isThin});
    } on XtreamException catch (e) {
      failure = e.message;
      log.add('movie_info_failed', {'id': movie.id, 'reason': e.message});
    }
    if (request != _infoRequest) return;
    info = result;
    infoError = failure;
    infoLoading = false;
    _notify();
  }

  void closePanel() {
    _infoRequest++;
    selected = null;
    _notify();
  }

  void toggleFavorite(Movie movie) {
    final favorite = !store.isFavorite(movie.id);
    store.setFavorite(movie, favorite);
    log.add('favorite', {'id': movie.id, 'title': movie.name, 'on': favorite});
    _refreshLocalFolder();
  }

  /// Favorites and Continue watching can be edited; provider folders can't.
  bool get canRemove => folder.id == favorites.id || folder.id == continueWatching.id;

  /// Everything in the open folder, including movies hidden by a search.
  int get folderSize => _loaded.length;

  void removeFromFolder(Movie movie) {
    if (folder.id == favorites.id) {
      store.setFavorite(movie, false);
    } else if (folder.id == continueWatching.id) {
      store.clearProgress(movie.id);
    } else {
      return;
    }
    log.add('removed', {'from': folder.name, 'id': movie.id, 'title': movie.name});
    _refreshLocalFolder();
  }

  void removeAllFromFolder() {
    final count = _loaded.length;
    if (folder.id == favorites.id) {
      store.clearFavorites();
    } else if (folder.id == continueWatching.id) {
      store.clearAllProgress();
    } else {
      return;
    }
    log.add('removed_all', {'from': folder.name, 'count': count});
    _refreshLocalFolder();
  }

  /// Call after playback, because the resume point has changed.
  void playbackEnded() => _refreshLocalFolder();

  void _refreshLocalFolder() {
    if (folder.id == favorites.id) _loaded = store.favorites();
    if (folder.id == continueWatching.id) _loaded = store.inProgress();
    _arrange();
    _notify();
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
