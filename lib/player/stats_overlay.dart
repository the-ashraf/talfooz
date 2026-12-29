import 'package:flutter/material.dart';

import 'player_controller.dart';
import 'stall_diagnosis.dart';

class StatsOverlay extends StatelessWidget {
  const StatsOverlay({super.key, required this.player});
  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final s = player.stats;
    final needed = s.neededBitsPerSecond;
    final rows = {
      'Picture': s.width == null ? 'Unknown'
          : '${s.width} x ${s.height}${s.fps == null ? '' : ' at ${s.fps!.toStringAsFixed(0)} fps'}',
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
    return IgnorePointer(child: Container(
      width: 400,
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
  }
}
