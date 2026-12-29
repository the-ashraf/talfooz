import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'redactor.dart';

/// Records what happened, one JSON object per line, on this PC only.
class ActivityLog {
  ActivityLog(this.directory, this.redactor, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      session = DateTime.now().millisecondsSinceEpoch.toRadixString(36);

  static const keepDays = 14;
  static final _name = RegExp(r'^activity-(\d{4}-\d{2}-\d{2})\.jsonl$');

  final String directory;
  final Redactor redactor;
  final String session;
  final DateTime Function() _clock;

  void add(String event, [Map<String, Object?> details = const {}]) {
    final now = _clock();
    final line = jsonEncode({
      'time': now.toIso8601String(),
      'session': session,
      'event': event,
      ...redactor.cleanValue(details)! as Map<String, Object?>,
    });
    final day = now.toIso8601String().substring(0, 10);
    try {
      // Written at once so the last events survive a crash.
      File(p.join(directory, 'activity-$day.jsonl'))
          .writeAsStringSync('$line\n', mode: FileMode.append);
    } on FileSystemException {
      // A full disk or locked file must not stop playback.
    }
  }

  void deleteOld() {
    final cutoff = _clock().subtract(const Duration(days: keepDays));
    try {
      for (final file in Directory(directory).listSync().whereType<File>()) {
        final match = _name.firstMatch(p.basename(file.path));
        if (match != null && DateTime.parse(match[1]!).isBefore(cutoff)) {
          file.deleteSync();
        }
      }
    } on FileSystemException {
      // Try again next start.
    }
  }
}
