import 'package:flutter/widgets.dart';

class TrackOption {
  const TrackOption(this.id, this.label, {this.selected = false});
  final String id;
  final String label;
  final bool selected;
}

/// One reading of what the stream is doing.
class StreamStats {
  const StreamStats({
    this.width, this.height, this.fps, this.videoCodec, this.audioCodec,
    this.container, this.hardware, this.bytesPerSecond, this.bufferedSeconds,
    this.fileBytes, this.neededBitsPerSecond, this.droppedFrames = 0, this.waitingForData = false,
    this.seeking = false, this.idle = false, this.seekable = true,
  });

  final int? width, height;
  final double? fps;
  final String? videoCodec, audioCodec, container, hardware;
  final int? bytesPerSecond;
  final double? bufferedSeconds;
  final int? fileBytes;

  /// Average speed the file needs to play without stopping.
  final double? neededBitsPerSecond;
  final int droppedFrames;
  final bool waitingForData, seeking, idle, seekable;

  StreamStats withNoData() => StreamStats(
    width: width, height: height, fps: fps, videoCodec: videoCodec,
    audioCodec: audioCodec, container: container, hardware: hardware,
    bytesPerSecond: 0, bufferedSeconds: bufferedSeconds,
    fileBytes: fileBytes, neededBitsPerSecond: neededBitsPerSecond, droppedFrames: droppedFrames,
    waitingForData: waitingForData, seeking: seeking, idle: idle, seekable: seekable);

  Map<String, Object?> toLog() => {
    if (width != null) 'video': '${width}x$height',
    'fps': fps, 'video_codec': videoCodec, 'audio_codec': audioCodec,
    'hardware': hardware, 'bytes_per_second': bytesPerSecond,
    'buffered_seconds': bufferedSeconds,
    'needed_bits_per_second': neededBitsPerSecond?.round(),
    'dropped_frames': droppedFrames, 'waiting': waitingForData,
    'seeking': seeking, 'idle': idle, 'seekable': seekable,
  };
}

/// Everything the app needs from a video player. Keeping it this small means
/// the player package can be replaced without touching the screens.
abstract interface class VideoEngine {
  Stream<Duration> get position;
  Stream<Duration> get duration;
  Stream<bool> get playing;
  Stream<void> get completed;

  /// Loads only 30 seconds ahead when [short], otherwise as much as fits in memory.
  Future<void> setShortBuffer(bool short);

  /// Warnings and errors from the player. Not every message is fatal.
  Stream<String> get messages;

  List<TrackOption> get audioTracks;
  List<TrackOption> get subtitleTracks;

  Future<void> open(Uri url, {Duration start});
  /// Closes the connection to the server.
  Future<void> stop();
  Future<void> setPlaying(bool playing);
  Future<void> seek(Duration position);
  Future<void> setVolume(double percent);
  Future<void> selectAudio(String id);
  Future<void> selectSubtitle(String id);
  Future<StreamStats> stats();
  Future<void> setFullscreen(bool on);
  Widget view();
  Future<void> dispose();
}
