import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app.dart';
import '../player/player_controller.dart';
import '../player/player_page.dart';
import '../xtream/models.dart';
import '../xtream/xtream_client.dart';
import 'movie_panel.dart';
import 'movie_store.dart';
import 'movie_title.dart';
import 'movies_controller.dart';
import 'poster.dart';

class MoviesPage extends StatefulWidget {
  const MoviesPage({super.key, required this.services, required this.client,
    required this.profileId});
  final Services services;
  final XtreamClient client;
  final int profileId;

  @override
  State<MoviesPage> createState() => _MoviesPageState();
}

class _MoviesPageState extends State<MoviesPage> {
  late final _movies = MoviesController(widget.client,
      MovieStore(widget.services.database, widget.profileId),
      widget.services.log, widget.services.database);
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _typing;

  static const _cardHeight = 268.0;
  static const _cardGap = 10.0;
  int? _columns;

  @override
  void initState() {
    super.initState();
    unawaited(_movies.start());
  }

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    _scroll.dispose();
    _movies.dispose();
    super.dispose();
  }

  void _toTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Another column count moves every movie to another row. Keeps the selected movie
  /// where it was on screen, or the first visible movie if the selected one is scrolled away.
  void _keepPlace(int columns, double height) {
    final old = _columns;
    _columns = columns;
    if (old == null || old == columns || !_scroll.hasClients) return;
    const row = _cardHeight + _cardGap;
    final position = _scroll.position;
    final movies = _movies.movies;
    double top(int index) => index ~/ old * row - position.pixels;
    var anchor = movies.indexWhere((m) => m.id == _movies.selected?.id);
    if (anchor < 0 || top(anchor) <= -_cardHeight || top(anchor) >= position.viewportDimension) {
      anchor = position.pixels ~/ row * old;
    }
    final y = top(anchor).clamp(0.0, math.max(0.0, height - _cardHeight));
    // The bottom padding is 12 and the last row has no gap after it.
    final end = (movies.length / columns).ceil() * row - _cardGap + 12 - height;
    // Not jumpTo: this runs during layout, just before the grid reads the new position.
    position.correctPixels((anchor ~/ columns * row - y).clamp(0.0, math.max(0.0, end)));
  }

  void _open(Category folder, {bool refresh = false}) {
    _typing?.cancel();
    if (!refresh) {
      _search.clear();
      _movies.search('');
    }
    _toTop();
    unawaited(_movies.openFolder(folder, refresh: refresh));
  }

  Future<void> _play(Movie movie, Duration start) async {
    final movies = _movies.folderMovies;
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PlayerPage(
      folder: _movies.folder.name, movies: movies,
      create: () => PlayerController(engine: widget.services.createEngine(),
          client: widget.client, store: _movies.store, log: widget.services.log,
          movie: movie, start: start))));
    if (mounted) _movies.playbackEnded();
  }

  Future<void> _removeAll() async {
    final favorites = _movies.folder.id == MoviesController.favorites.id;
    final count = _movies.folderSize;
    final movies = count == 1 ? '1 movie' : '$count movies';
    final yes = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text('Remove all from ${_movies.folder.name}?'),
      content: Text(favorites
          ? 'This removes $movies from your favorites. Resume points are kept.'
          : 'This removes $movies and forgets where you stopped. Favorites are kept.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove all')),
      ]));
    if (yes == true && mounted) _movies.removeAllFromFolder();
  }

  Widget _removeButton(Movie movie) => IconButton(
    tooltip: 'Remove from ${_movies.folder.name}',
    icon: const Icon(Icons.close, size: 18),
    style: IconButton.styleFrom(backgroundColor: Colors.black87),
    onPressed: () => _movies.removeFromFolder(movie));

  void _mark() {
    widget.services.log.add('problem_marked', {'screen': 'movies',
      'folder': _movies.folder.name, 'selected': _movies.selected?.name, 'error': _movies.error});
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Problem marked in the activity log.')));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _movies,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Movies'), actions: [
        TextButton.icon(onPressed: _mark, icon: const Icon(Icons.flag_outlined, size: 18),
            label: const Text('Mark a problem')),
        const SizedBox(width: 12),
      ]),
      body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(width: 230, child: _folders()),
        const VerticalDivider(width: 1),
        Expanded(child: Column(children: [_toolbar(), Expanded(child: _content())])),
        if (_movies.selected case final movie?) ...[
          const VerticalDivider(width: 1),
          SizedBox(width: (MediaQuery.sizeOf(context).width * 0.29).clamp(290, 370),
              child: MoviePanel(key: ValueKey(movie.id),
              movie: movie, controller: _movies, onPlay: _play)),
        ],
      ])));

  Widget _folders() => ListView.builder(
    itemCount: _movies.folders.length,
    itemBuilder: (context, i) {
      final folder = _movies.folders[i];
      final icon = switch (folder.id) {
        'app:all' => Icons.apps,
        'app:favorites' => Icons.favorite_border,
        'app:continue' => Icons.history,
        _ => Icons.folder_outlined,
      };
      return Material(type: MaterialType.transparency, child: ListTile(
        dense: true, leading: Icon(icon, size: 20),
        title: Text(folder.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        selected: folder.id == _movies.folder.id,
        selectedTileColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.14),
        onTap: () => _open(folder)));
    });

  Widget _toolbar() => LayoutBuilder(builder: (context, box) => Padding(
      padding: const EdgeInsets.all(12), child: Row(children: [
    Expanded(child: TextField(controller: _search,
      onChanged: (text) {
        _typing?.cancel();
        _typing = Timer(const Duration(milliseconds: 250), () {
          _toTop();
          _movies.search(text.trim());
        });
      },
      decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search),
        hintText: 'Search in ${_movies.folder.name}', border: const OutlineInputBorder()))),
    const SizedBox(width: 12),
    Text('${_movies.movies.length}'),
    if (_movies.canRemove && _movies.folderSize > 0)
      if (box.maxWidth < 560)
        IconButton(tooltip: 'Remove all', icon: const Icon(Icons.delete_outline), onPressed: _removeAll)
      else
        TextButton.icon(
            onPressed: _removeAll, icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('Remove all')),
    PopupMenuButton<MovieSort>(tooltip: 'Sort', icon: const Icon(Icons.sort),
      initialValue: _movies.sort,
      onSelected: (s) { _toTop(); _movies.sortBy(s); },
      itemBuilder: (_) => [
        for (final s in MovieSort.values) PopupMenuItem(value: s, child: Text(s.label))]),
    IconButton(tooltip: 'Refresh folder', icon: const Icon(Icons.refresh),
        onPressed: _movies.loading ? null : () => _open(_movies.folder, refresh: true)),
    IconButton(tooltip: 'Grid', icon: const Icon(Icons.grid_view),
        isSelected: _movies.gridView, onPressed: () => _movies.setGridView(true)),
    IconButton(tooltip: 'List', icon: const Icon(Icons.view_list),
        isSelected: !_movies.gridView, onPressed: () => _movies.setGridView(false)),
  ])));

  Widget _content() {
    if (_movies.loading) return const Center(child: CircularProgressIndicator());
    if (_movies.error case final error?) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(error), const SizedBox(height: 12),
        FilledButton(child: const Text('Try again'), onPressed: () =>
            _movies.folders.length > 3 ? _open(_movies.folder) : unawaited(_movies.start())),
      ]));
    }
    final movies = _movies.movies;
    if (movies.isEmpty) {
      return Center(child: Text(_movies.query.isEmpty
          ? 'Nothing here yet.' : 'No movies match "${_movies.query}".'));
    }
    if (!_movies.gridView) _columns = null;
    final list = _movies.gridView
      ? LayoutBuilder(builder: (_, box) {
          final columns = math.max(1, ((box.maxWidth - 24) / (165 + _cardGap)).ceil());
          _keepPlace(columns, box.maxHeight);
          return GridView.builder(
            controller: _scroll, padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns, mainAxisExtent: _cardHeight,
              crossAxisSpacing: _cardGap, mainAxisSpacing: _cardGap),
            itemCount: movies.length, itemBuilder: (_, i) => _card(movies[i]));
        })
      : ListView.builder(
          controller: _scroll, itemExtent: 68, itemCount: movies.length,
          itemBuilder: (_, i) => _row(movies[i]));
    return Column(children: [
      if (_movies.notice case final notice?)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(notice)),
      Expanded(child: Scrollbar(controller: _scroll, thumbVisibility: true, child: list)),
    ]);
  }

  Widget _card(Movie movie) => Stack(children: [
    Positioned.fill(child: _cardBody(movie)),
    if (_movies.canRemove) Positioned(top: 8, right: 8, child: _removeButton(movie)),
  ]);

  Widget _cardBody(Movie movie) => Material(
    color: movie.id == _movies.selected?.id
        ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.3) : Colors.transparent,
    borderRadius: BorderRadius.circular(8), clipBehavior: Clip.antiAlias,
    child: InkWell(onTap: () => unawaited(_movies.select(movie)), child: Padding(
      padding: const EdgeInsets.all(4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Poster(url: movie.poster, width: 160)),
        const SizedBox(height: 6),
        SizedBox(height: 34, child: MovieTitle(movie, maxLines: 2,
            style: const TextStyle(fontSize: 12.5, height: 1.3))),
      ]))));

  Widget _row(Movie movie) => Material(type: MaterialType.transparency, child: ListTile(
    leading: SizedBox(width: 38, height: 56, child: Poster(url: movie.poster, width: 38)),
    title: MovieTitle(movie, maxLines: 1),
    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
      if (movie.rating case final rating?) Text(rating.toStringAsFixed(1)),
      if (_movies.canRemove) ...[const SizedBox(width: 8), _removeButton(movie)],
    ]),
    selected: movie.id == _movies.selected?.id,
    onTap: () => unawaited(_movies.select(movie))));
}
