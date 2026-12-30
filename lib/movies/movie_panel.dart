import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import '../xtream/models.dart';
import 'movie_title.dart';
import 'movies_controller.dart';
import 'poster.dart';

class MoviePanel extends StatelessWidget {
  const MoviePanel({super.key, required this.movie, required this.controller, required this.onPlay});
  final Movie movie;
  final MoviesController controller;
  final void Function(Movie, Duration) onPlay;

  @override
  Widget build(BuildContext context) {
    final info = controller.info;
    final text = Theme.of(context).textTheme;
    final progress = controller.store.progress(movie.id);
    final favorite = controller.store.isFavorite(movie.id);
    final rating = info?.rating ?? movie.rating;
    final facts = [
      ?info?.released?.split('-').first,
      if (info?.runtime case final r?) formatRuntime(r),
      if (rating != null) '${rating.toStringAsFixed(1)} / 10',
    ];
    Widget detail(String label, String? value) => value == null
      ? const SizedBox.shrink()
      : Padding(padding: const EdgeInsets.only(top: 14), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: text.labelMedium?.copyWith(color: Colors.white54)),
            Text(value),
          ]));
    return ListView(padding: EdgeInsets.zero, children: [
      SizedBox(height: 210, child: Stack(children: [
        Positioned.fill(child: Poster(
            url: info?.backdrop ?? info?.poster ?? movie.poster, width: 370)),
        Positioned(top: 8, right: 8, child: IconButton.filledTonal(tooltip: 'Close',
            icon: const Icon(Icons.close), onPressed: controller.closePanel)),
      ])),
      Padding(padding: const EdgeInsets.all(18), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          MovieTitle(movie, style: text.titleLarge),
          if (facts.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6),
              child: Text(facts.join('   '), style: const TextStyle(color: Colors.white70))),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(icon: const Icon(Icons.play_arrow),
              label: Text(progress == null ? 'Play' : 'Resume ${formatTime(progress.position)}'),
              onPressed: () => onPlay(movie, progress?.position ?? Duration.zero)),
            if (progress != null) OutlinedButton(
                onPressed: () => onPlay(movie, Duration.zero), child: const Text('Start over')),
            IconButton(tooltip: favorite ? 'Remove favorite' : 'Add favorite',
              icon: Icon(favorite ? Icons.favorite : Icons.favorite_border),
              onPressed: () => controller.toggleFavorite(movie)),
            IconButton(tooltip: 'Copy name', icon: const Icon(Icons.copy),
              onPressed: () {
                unawaited(Clipboard.setData(ClipboardData(text: movie.name)));
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(const SnackBar(content: Text('Name copied.'),
                      duration: Duration(seconds: 2), width: 340,
                      behavior: SnackBarBehavior.floating));
              }),
          ]),
          if (progress != null) Padding(padding: const EdgeInsets.only(top: 12),
              child: LinearProgressIndicator(value: progress.fraction)),
          if (controller.infoLoading) const Padding(padding: EdgeInsets.only(top: 24),
              child: Center(child: CircularProgressIndicator())),
          if (controller.infoError case final error?)
            Padding(padding: const EdgeInsets.only(top: 18), child: Text(error)),
          if (info != null && info.isThin) const Padding(padding: EdgeInsets.only(top: 18),
              child: Text('Your provider has no details for this movie.')),
          detail('Story', info?.plot),
          detail('Genre', info?.genre),
          detail('Cast', info?.cast),
          detail('Director', info?.director),
        ])),
    ]);
  }
}
