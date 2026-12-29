import 'package:flutter/material.dart';

class Poster extends StatelessWidget {
  const Poster({super.key, required this.url, required this.width, this.icon = Icons.movie_outlined});
  final String? url;
  final double width;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final blank = ColoredBox(color: const Color(0xFF23262D),
        child: Center(child: Icon(icon, color: Colors.white24)));
    final address = url;
    return ClipRRect(borderRadius: BorderRadius.circular(6), child: SizedBox.expand(
      child: address == null ? blank : Image.network(address, fit: BoxFit.cover,
        // Decode at display size; full-size posters would fill the memory.
        cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
        errorBuilder: (_, _, _) => blank,
        frameBuilder: (_, child, frame, _) => frame == null ? blank : child)));
  }
}
