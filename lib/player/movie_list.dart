import 'package:flutter/material.dart';

import '../movies/movie_title.dart';
import '../movies/poster.dart';
import '../xtream/models.dart';

/// The open folder beside the video. Built each time it opens, so it always
/// starts with the current movie in view.
class MovieList extends StatefulWidget {
  const MovieList({super.key, required this.folder, required this.movies,
    required this.current, required this.onPick});
  final String folder;
  final List<Movie> movies;
  final Movie current;
  final void Function(Movie) onPick;

  @override
  State<MovieList> createState() => _MovieListState();
}

class _MovieListState extends State<MovieList> {
  static const _row = 64.0;
  ScrollController? _scroll;

  ScrollController _startAt(double height) {
    final index = widget.movies.indexWhere((m) => m.id == widget.current.id);
    final last = widget.movies.length * _row - height;
    final middle = index * _row - (height - _row) / 2;
    return ScrollController(
        initialScrollOffset: last <= 0 || index < 0 ? 0 : middle.clamp(0, last));
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.black.withValues(alpha: 0.88),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.all(14), child: Text(
          '${widget.folder}  (${widget.movies.length})', maxLines: 1,
          overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
      Expanded(child: LayoutBuilder(builder: (context, box) {
        final scroll = _scroll ??= _startAt(box.maxHeight);
        return Scrollbar(controller: scroll, thumbVisibility: true, child: ListView.builder(
          controller: scroll, itemExtent: _row, itemCount: widget.movies.length,
          itemBuilder: (context, i) {
            final movie = widget.movies[i];
            final current = movie.id == widget.current.id;
            return ListTile(
              leading: SizedBox(width: 36, height: 54, child: Poster(url: movie.poster, width: 36)),
              title: MovieTitle(movie, maxLines: 2,
                  style: const TextStyle(fontSize: 13.5)),
              trailing: current ? const Icon(Icons.play_arrow, size: 20) : null,
              selected: current,
              selectedTileColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.25),
              onTap: current ? null : () => widget.onPick(movie));
          }));
      })),
    ]));
}
