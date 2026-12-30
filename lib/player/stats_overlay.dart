import 'dart:async';

import 'package:flutter/material.dart';

import '../core/format.dart';
import 'player_controller.dart';
import 'stall_diagnosis.dart';
import 'video_engine.dart';

class StatsOverlay extends StatelessWidget {
  const StatsOverlay({super.key, required this.player});
  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final s = player.stats;
    final needed = s.neededBitsPerSecond;
    final rows = {
      'Picture': _picture(s) ?? 'Unknown',
      'Video': s.videoCodec ?? 'Unknown',
      'Audio': s.audioCodec ?? 'Unknown',
      'Decoding': s.hardware == null ? 'Processor' : 'Graphics card (${s.hardware})',
      'Receiving': s.bytesPerSecond == null ? 'Unknown' : megabits(s.bytesPerSecond! * 8),
      'Movie needs': needed == null ? 'Unknown' : 'about ${megabits(needed)}',
      'Buffered': s.bufferedSeconds == null ? 'Unknown'
          : '${s.bufferedSeconds!.toStringAsFixed(1)} seconds',
      'Dropped frames': '${s.droppedFrames}',
      'Reconnects': '${player.reconnects}',
      'Skipping': s.seekable ? 'Supported' : 'Not supported',
      'State': player.diagnosis.cause == StallCause.none
          ? (player.playing ? 'Playing normally' : 'Paused')
          : player.diagnosis.message,
    };
    return _box(rows, width: 400);
  }
}

/// Shows the main facts for a few seconds once the movie has opened.
class OpeningInfo extends StatefulWidget {
  const OpeningInfo({super.key, required this.player});
  final PlayerController player;

  @override
  State<OpeningInfo> createState() => _OpeningInfoState();
}

class _OpeningInfoState extends State<OpeningInfo> {
  Timer? _hide;

  /// The player page rebuilds this on every reading.
  @override
  void didUpdateWidget(OpeningInfo old) {
    super.didUpdateWidget(old);
    if (_hide == null && widget.player.opened && widget.player.stats.width != null) {
      _hide = Timer(const Duration(seconds: 5), () => setState(() {}));
    }
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.player.stats;
    final length = widget.player.duration;
    final show = (_hide?.isActive ?? false) && !widget.player.showStats;
    return AnimatedOpacity(
      opacity: show ? 1 : 0,
      duration: const Duration(milliseconds: 600),
      child: _box({
        'Size': ?_size(s.fileBytes),
        if (length > Duration.zero) 'Length': formatTime(length),
        'Picture': ?_picture(s),
        'Video': ?s.videoCodec,
        'Audio': ?s.audioCodec,
        if (s.bytesPerSecond case final speed?) 'Receiving': megabits(speed * 8),
        if (s.neededBitsPerSecond case final needed?) 'Movie needs': 'about ${megabits(needed)}',
      }, width: 300));
  }
}

String? _size(int? bytes) => bytes == null ? null
    : bytes >= 1e9 ? '${(bytes / 1e9).toStringAsFixed(2)} GB' : '${(bytes / 1e6).round()} MB';

String? _picture(StreamStats s) => s.width == null ? null
    : '${s.width} x ${s.height}${s.fps == null ? '' : ' at ${s.fps!.toStringAsFixed(0)} fps'}';

Widget _box(Map<String, String> rows, {required double width}) => IgnorePointer(child: Container(
  width: width,
  padding: const EdgeInsets.all(14),
  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.72),
      borderRadius: BorderRadius.circular(10)),
  child: Column(mainAxisSize: MainAxisSize.min, children: [
    for (final e in rows.entries)
      Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 120, child: Text(e.key, style: const TextStyle(color: Colors.white60))),
          Expanded(child: Text(e.value)),
        ])),
  ])));
