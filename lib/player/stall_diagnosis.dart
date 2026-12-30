import 'video_engine.dart';

enum StallCause { none, opening, seeking, tooSlow, noData, disconnected, refused, connectionLimit, pcTooSlow, notSeekable }

class Diagnosis {
  const Diagnosis(this.cause, this.message);
  final StallCause cause;
  final String message;
  static const fine = Diagnosis(StallCause.none, '');
}

/// Turns readings into a plain-language likely cause.
///
/// Slow data cannot show whether the provider or the home connection is at
/// fault, so the messages never claim to know that.
Diagnosis diagnose({
  required StreamStats stats,
  required bool opened,
  required Duration waiting,
  required double dropsPerSecond,
  int? httpStatus,
  bool atConnectionLimit = false,
  bool reconnecting = false,
  bool failed = false,
  int attempt = 0,
}) {
  // A server error does not matter to the viewer while the buffer still plays.
  final stopped = stats.waitingForData || stats.seeking || !opened || reconnecting || failed;
  if (stopped && httpStatus != null && httpStatus >= 400) {
    return atConnectionLimit
        ? Diagnosis(StallCause.connectionLimit,
            'Your login is already in use elsewhere, and your plan has reached its connection limit (error $httpStatus).')
        : Diagnosis(StallCause.refused, 'The server refused this video (error $httpStatus).');
  }
  if (reconnecting) {
    if (attempt == 0) return const Diagnosis(StallCause.opening, 'Opening the video.');
    return Diagnosis(StallCause.disconnected, attempt > 1
        ? 'Trying a new connection, try $attempt.' : 'Trying a new connection.');
  }
  final speed = stats.bytesPerSecond ?? 0;
  if (stats.waitingForData || stats.seeking || !opened) {
    if (opened && stats.seeking && stats.seekable && waiting >= const Duration(seconds: 3)) {
      return const Diagnosis(StallCause.seeking, 'The server is slow to answer.');
    }
    if (waiting >= const Duration(seconds: 4) && speed < 1024) {
      return Diagnosis(StallCause.noData,
          'No data for ${waiting.inSeconds} seconds. The server has stopped sending, or your connection is down.');
    }
    if (stats.seeking) {
      return stats.seekable
          ? const Diagnosis(StallCause.seeking, 'Loading the new position.')
          : const Diagnosis(StallCause.notSeekable, 'This server does not support skipping in this video.');
    }
    if (!opened) return const Diagnosis(StallCause.opening, 'Opening the video.');
    final needed = stats.neededBitsPerSecond;
    if (needed != null && speed * 8 < needed) {
      return Diagnosis(StallCause.tooSlow,
          'Data is too slow: receiving ${megabits(speed * 8)}, but the movie needs about ${megabits(needed)}. '
          'This could be the provider or your internet.');
    }
    return const Diagnosis(StallCause.tooSlow, 'Filling the buffer.');
  }
  if (dropsPerSecond > 5 && (stats.bufferedSeconds ?? 0) > 2) {
    return const Diagnosis(StallCause.pcTooSlow,
        'Data is arriving, but this PC is struggling to show the video.');
  }
  return Diagnosis.fine;
}

String megabits(num bitsPerSecond) => '${(bitsPerSecond / 1e6).toStringAsFixed(2)} Mb/s';
