import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../xtream/xtream_client.dart' show userAgent;
import 'video_engine.dart';

class MpvEngine implements VideoEngine {
  MpvEngine() {
    _controller = VideoController(_player);
  }

  final _player = Player(
    configuration: const PlayerConfiguration(
      title: 'Talfooz',
      bufferSize: 128 * 1024 * 1024,
      logLevel: MPVLogLevel.warn,
      // The default list also allows local files. A hostile playlist must not
      // be able to open those.
      protocolWhitelist: ['tcp', 'tls', 'http', 'https', 'crypto'],
    ),
  );
  late final VideoController _controller;
  late final Future<void> _configured = _configure();

  NativePlayer get _native => _player.platform! as NativePlayer;

  Future<void> _configure() async {
    for (final e in const {
      'user-agent': userAgent,
      'network-timeout': '20',
      'cache-on-disk': 'no',
      // Otherwise mpv gives refused addresses, with the login in them, to any youtube-dl on the PC.
      'ytdl': 'no',
    }.entries) {
      await _native.setProperty(e.key, e.value);
    }
  }

  @override
  Stream<Duration> get position => _player.stream.position;
  @override
  Stream<Duration> get duration => _player.stream.duration;
  @override
  Stream<bool> get playing => _player.stream.playing;
  @override
  Stream<void> get completed => _player.stream.completed.where((done) => done);
  @override
  Stream<String> get messages =>
      _player.stream.log.map((e) => '${e.prefix}: ${e.text.trim()}');

  @override
  Future<void> open(Uri url, {Duration start = Duration.zero}) async {
    await _configured;
    await _player.open(Media('$url', start: start > Duration.zero ? start : null));
  }

  @override
  Future<void> setShortBuffer(bool short) async {
    await _configured;
    // Ten hours, so only bufferSize limits it.
    await _native.setProperty('cache-secs', short ? '30' : '36000');
  }

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> setPlaying(bool playing) =>
      playing ? _player.play() : _player.pause();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setVolume(double percent) => _player.setVolume(percent);

  /// What the player itself reports, for tests.
  Future<double?> actualVolume() async =>
      double.tryParse(await _native.getProperty('volume'));

  static String _label(String id, String? title, String? language) {
    final parts = [title, language?.toUpperCase()].nonNulls.where((t) => t.isNotEmpty);
    return parts.isEmpty ? 'Track $id' : parts.join(' - ');
  }

  @override
  List<TrackOption> get audioTracks => [
    for (final t in _player.state.tracks.audio)
      if (t.id != 'auto' && t.id != 'no')
        TrackOption(t.id, _label(t.id, t.title, t.language),
            selected: t.id == _player.state.track.audio.id),
  ];

  @override
  List<TrackOption> get subtitleTracks => [
    TrackOption('no', 'Off', selected: _player.state.track.subtitle.id == 'no'),
    for (final t in _player.state.tracks.subtitle)
      if (t.id != 'auto' && t.id != 'no')
        TrackOption(t.id, _label(t.id, t.title, t.language),
            selected: t.id == _player.state.track.subtitle.id),
  ];

  @override
  Future<void> selectAudio(String id) async {
    for (final t in _player.state.tracks.audio) {
      if (t.id == id) return _player.setAudioTrack(t);
    }
  }

  @override
  Future<void> selectSubtitle(String id) async {
    for (final t in _player.state.tracks.subtitle) {
      if (t.id == id) return _player.setSubtitleTrack(t);
    }
  }

  @override
  Future<StreamStats> stats() async {
    const names = [
      'width', 'height', 'container-fps', 'video-format', 'audio-codec-name',
      'file-format', 'hwdec-current', 'cache-speed', 'demuxer-cache-duration',
      'file-size', 'duration', 'frame-drop-count', 'decoder-frame-drop-count',
      'paused-for-cache', 'seeking', 'idle-active', 'seekable',
    ];
    final values = await Future.wait(names.map(_native.getProperty));
    final v = Map.fromIterables(names, values);
    String? text(String k) => v[k]!.isEmpty || v[k] == 'no' ? null : v[k];
    double? number(String k) => double.tryParse(v[k]!);
    int? whole(String k) => number(k)?.round();
    final size = number('file-size');
    final seconds = number('duration');
    return StreamStats(
      width: whole('width'),
      height: whole('height'),
      fps: number('container-fps'),
      videoCodec: text('video-format'),
      audioCodec: text('audio-codec-name'),
      container: text('file-format'),
      hardware: text('hwdec-current'),
      bytesPerSecond: whole('cache-speed'),
      bufferedSeconds: number('demuxer-cache-duration'),
      fileBytes: size?.round(),
      neededBitsPerSecond:
          size == null || seconds == null || seconds < 1 ? null : size * 8 / seconds,
      droppedFrames:
          (whole('frame-drop-count') ?? 0) + (whole('decoder-frame-drop-count') ?? 0),
      waitingForData: v['paused-for-cache'] == 'yes',
      seeking: v['seeking'] == 'yes',
      idle: v['idle-active'] == 'yes',
      seekable: v['seekable'] != 'no',
    );
  }

  @override
  Future<void> setFullscreen(bool on) =>
      on ? defaultEnterNativeFullscreen() : defaultExitNativeFullscreen();

  @override
  Widget view() => Video(controller: _controller, controls: NoVideoControls);

  @override
  Future<void> dispose() => _player.dispose();
}
