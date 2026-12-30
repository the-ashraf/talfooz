import 'package:flutter/material.dart';

import '../xtream/models.dart';

/// The name, then the server's number small and grey, so a sorted list reads by name.
class MovieTitle extends StatelessWidget {
  const MovieTitle(this.movie, {super.key, this.maxLines, this.style});
  final Movie movie;
  final int? maxLines;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      Flexible(child: Text(movie.name, maxLines: maxLines, style: style,
          overflow: maxLines == null ? null : TextOverflow.ellipsis)),
      if (movie.number case final number?) ...[
        const SizedBox(width: 8),
        Text('$number', style: const TextStyle(fontSize: 11, color: Colors.white54)),
      ],
    ]);
}
