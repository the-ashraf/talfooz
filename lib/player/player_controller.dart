import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/activity_log.dart';
import '../movies/movie_store.dart';
import '../xtream/models.dart';
import '../xtream/xtream_client.dart';
import 'stall_diagnosis.dart';
import 'video_engine.dart';

class PlayerController extends ChangeNotifier {
  PlayerController({
    required this.engine, required this.client, required this.store,
    required this.log, required this.movie, this.start = Duration.zero,
    this.skipDelay = const Duration(milliseconds: 300),
    this.tickEvery = const Duration(seconds: 1),
    this.retryDelays = const [
      Duration(seconds: 1), Duration(seconds: 2), Duration(seconds: 4),
      Duration(seconds: 8), Duration(seconds: 15)],
  }) : position = start;

  static const _giveUpWaiting = Duration(seconds: 20);
  static const _refusedTries = 2;

  final VideoEngine engine;
  final XtreamClient client;
  final MovieStore store;
  final ActivityLog log;
  final Movie movie;
  final Duration start;
  final Duration skipDelay;
  final Duration tickEvery;
  final List<Duration> retryDelays;

  Duration position;
  Duration duration = Duration.zero;
  bool playing = true;
  bool finished = false;
  bool failed = false;
  bool showStats = false;
  bool fullscreen = false;
  late double volume = store.volume;
  int reconnects = 0;
  StreamStats stats = const StreamStats();
  Diagnosis diagnosis = Diagnosis.fine;

  final _subscriptions = <StreamSubscription<Object?>>[];
  Timer? _ticker, _skipTimer, _retryTimer, _volumeTimer;
  Duration? _target;
  DateTime? _targetSet;
  Stopwatch? _waiting;
  bool _opened = false, _ticking = false, _closed = false, _atLimit = false;
  int _attempt = 0, _lastDrops = 0, _ticks = 0;
  int? _httpStatus, _lastSpeed;
  int _sameSpeed = 0;
  bool _asking = false;
  Stopwatch _sinceOpen = Stopwatch();

  static final _httpError = RegExp(r'HTTP error (\d{3})');

  /// Where the viewer is, or is heading after a skip.
  Duration get shownPosition => _target ?? position;
  bool get reconnecting => _retryTimer != null;

  Future<void> begin() async {
    _subscriptions.addAll([
      engine.position.listen(_onPosition),
      engine.duration.listen((d) {
        if (d > Duration.zero) duration = d;
        _notify();
      }),
      engine.playing.listen((p) {
        playing = p;
        _notify();
      }),
      engine.completed.listen((_) => _onCompleted()),
      engine.messages.listen(_onMessage),
    ]);
    _ticker = Timer.periodic(tickEvery, (_) => _tick());
    log.add('play', {'id': movie.id, 'title': movie.name, 'from_seconds': start.inSeconds});
    // Set before opening, so the movie never starts at full volume.
    await engine.setVolume(volume);
    if (_closed) return;
    await _open(start);
  }

  Future<void> _open(Duration at) async {
    _opened = false;
    _httpStatus = null;
    _sinceOpen = Stopwatch()..start();
    try {
      await engine.open(client.movieUrl(movie), start: at);
    } on Object catch (e) {
      log.add('open_failed', {'error': '$e'});
      _reconnect('open failed');
    }
  }

  void _onPosition(Duration value) {
    // Reopening briefly reports zero; keep the real place.
    if (value == Duration.zero && position > Duration.zero && !_opened) return;
    if (value > Duration.zero) {
      if (!_opened) {
        _opened = true;
        log.add('stream_opened', {'ms': _sinceOpen.elapsedMilliseconds});
      }
    }
    final target = _target;
    if (target != null && _skipTimer == null) {
      final near = (value - target).abs() < const Duration(seconds: 3);
      final old = DateTime.now().difference(_targetSet!) > const Duration(seconds: 20);
      if (near || old) _target = null;
    }
    position = value;
    _notify();
  }

  void _onMessage(String message) {
    log.add('player_message', {'text': message});
    if (message.contains('Failed to open')) unawaited(_askWhy());
    final status = int.tryParse(_httpError.firstMatch(message)?.group(1) ?? '');
    if (status != null) _refused(status);
  }

  void _refused(int status) {
    if (status < 400 || _httpStatus == status) return;
    _httpStatus = status;
    unawaited(_checkLimit());
  }

  /// The player only passes on the server's error code for the first movie, so
  /// the app asks the server itself.
  Future<void> _askWhy() async {
    if (_asking || _httpStatus != null) return;
    _asking = true;
    final status = await client.movieStatus(movie);
    _asking = false;
    if (_closed) return;
    log.add('server_answer', {'http': status});
    if (status != null && !_opened) _refused(status);
  }

  Future<void> _checkLimit() async {
    try {
      final account = await client.account();
      _atLimit = account.atLimit;
      log.add('account_check', {
        'status': account.status, 'active': account.active, 'limit': account.limit});
    } on XtreamException catch (e) {
      log.add('account_check_failed', {'reason': e.message});
    }
    _notify();
  }

  void _onCompleted() {
    // A dropped connection also looks like "finished", so compare the place.
    final left = duration - position;
    if (duration == Duration.zero || left > const Duration(seconds: 15)) {
      return _reconnect('stream ended early');
    }
    finished = true;
    store.clearProgress(movie.id);
    log.add('finished', {'id': movie.id});
    _notify();
  }

  void _reconnect(String reason) {
    if (_retryTimer != null || failed || _closed) return;
    final limit = _httpStatus == null ? retryDelays.length : _refusedTries;
    if (_attempt >= limit) {
      failed = true;
      log.add('gave_up', {'reason': reason, 'http': _httpStatus, ...stats.toLog()});
      return _notify();
    }
    final delay = retryDelays[_attempt];
    _attempt++;
    reconnects++;
    log.add('reconnect', {
      'reason': reason, 'try': _attempt, 'http': _httpStatus,
      'at_seconds': shownPosition.inSeconds, ...stats.toLog()});
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      _waiting = null;
      unawaited(_open(shownPosition));
    });
    _notify();
  }

  @visibleForTesting
  Future<void> beginAgainForTest() => _open(shownPosition);

  void retry() {
    log.add('retry_pressed');
    failed = false;
    _attempt = 0;
    _atLimit = false;
    unawaited(_open(shownPosition));
    _notify();
  }

  Future<void> _tick() async {
    if (_ticking || _closed) return;
    _ticking = true;
    try {
      final next = await engine.stats();
      if (_closed) return;
      // The player repeats its last speed when data stops arriving. Real speeds
      // always vary a little, so an unchanged one means nothing came in.
      _sameSpeed = next.bytesPerSecond == _lastSpeed ? _sameSpeed + 1 : 0;
      _lastSpeed = next.bytesPerSecond;
      stats = next.waitingForData && _sameSpeed >= 3 ? next.withNoData() : next;
      _review();
      if (++_ticks % 5 == 0 && playing && _opened) _save();
      if (_ticks % 30 == 0 && playing) log.add('stream_stats', stats.toLog());
      _notify();
    } on Object catch (e) {
      if (!_closed) log.add('stats_failed', {'error': '$e'});
    } finally {
      _ticking = false;
    }
  }

  void _review() {
    final drops = stats.droppedFrames - _lastDrops;
    _lastDrops = stats.droppedFrames;
    final stuck = !finished && !failed &&
        (stats.waitingForData || stats.seeking || !_opened || reconnecting);
    if (stuck) {
      _waiting ??= Stopwatch()..start();
    } else if (_waiting case final waited?) {
      if (waited.elapsed > const Duration(milliseconds: 500)) {
        log.add('stall_ended', {'ms': waited.elapsedMilliseconds});
      }
      _waiting = null;
      _attempt = 0;
    }
    final waited = _waiting?.elapsed ?? Duration.zero;
    final before = diagnosis.cause;
    if (!finished) {
      diagnosis = diagnose(
        stats: stats, opened: _opened, waiting: waited,
        dropsPerSecond: drops * 1000 / tickEvery.inMilliseconds,
        httpStatus: _httpStatus, atConnectionLimit: _atLimit,
        reconnecting: reconnecting, attempt: _attempt);
    }
    if (diagnosis.cause != before && diagnosis.cause != StallCause.none) {
      log.add('stall', {
        'cause': diagnosis.cause.name, 'message': diagnosis.message,
        'at_seconds': shownPosition.inSeconds, ...stats.toLog()});
    }
    if (!stuck || reconnecting) return;
    final noData = (stats.bytesPerSecond ?? 0) < 1024;
    if (_httpStatus != null && !_opened) {
      _reconnect('refused');
    } else if (stats.idle && _sinceOpen.elapsed > const Duration(seconds: 3)) {
      _reconnect('player stopped');
    } else if (waited > _giveUpWaiting && noData) {
      _reconnect('no data');
    }
  }

  void togglePlay() {
    log.add(playing ? 'pause' : 'resume', {'at_seconds': position.inSeconds});
    unawaited(engine.setPlaying(!playing));
  }

  /// Quick repeated skips add up and are sent as one jump.
  void skip(Duration amount) => _moveTo(shownPosition + amount, 'skip');

  void seekTo(Duration target) => _moveTo(target, 'seek');

  void _moveTo(Duration target, String kind) {
    if (duration == Duration.zero) return;
    final last = duration - const Duration(seconds: 2);
    if (target > last) target = last;
    if (target < Duration.zero) target = Duration.zero;
    final from = position;
    _target = target;
    _targetSet = DateTime.now();
    finished = false;
    _skipTimer?.cancel();
    _skipTimer = Timer(skipDelay, () {
      _skipTimer = null;
      log.add(kind, {'from_seconds': from.inSeconds, 'to_seconds': target.inSeconds});
      // While reconnecting, the new connection opens at the target instead.
      if (_opened && !reconnecting) unawaited(engine.seek(target));
    });
    _notify();
  }

  void setVolume(double value) {
    volume = value.clamp(0, 100);
    unawaited(engine.setVolume(volume));
    // Dragging the slider sends many values; save only where it stops.
    _volumeTimer?.cancel();
    _volumeTimer = Timer(const Duration(milliseconds: 400), _saveVolume);
    _notify();
  }

  void _saveVolume() {
    _volumeTimer?.cancel();
    _volumeTimer = null;
    store.volume = volume;
    log.add('volume', {'percent': volume.round()});
  }

  void toggleStats() {
    showStats = !showStats;
    log.add('stream_info', {'shown': showStats});
    _notify();
  }

  void setFullscreen(bool on) {
    if (fullscreen == on) return;
    fullscreen = on;
    log.add('fullscreen', {'on': on});
    unawaited(engine.setFullscreen(on));
    _notify();
  }

  Future<void> selectAudio(TrackOption track) {
    log.add('audio_track', {'track': track.label});
    return engine.selectAudio(track.id);
  }

  Future<void> selectSubtitle(TrackOption track) {
    log.add('subtitle_track', {'track': track.label});
    return engine.selectSubtitle(track.id);
  }

  void markProblem() => log.add('problem_marked', {
    'screen': 'player', 'title': movie.name, 'at_seconds': shownPosition.inSeconds,
    'cause': diagnosis.cause.name, 'message': diagnosis.message,
    'reconnects': reconnects, ...stats.toLog()});

  /// Called when leaving starts, before the closing animation ends.
  void leaving() {
    if (_volumeTimer != null) _saveVolume();
    if (_opened) _save();
    unawaited(engine.setPlaying(false));
  }

  void _save() {
    if (!finished) store.saveProgress(movie, shownPosition, duration);
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    if (_volumeTimer != null) _saveVolume();
    if (_opened) _save();
    log.add('player_closed', {'at_seconds': shownPosition.inSeconds});
    _closed = true;
    _ticker?.cancel();
    _skipTimer?.cancel();
    _retryTimer?.cancel();
    for (final s in _subscriptions) {
      unawaited(s.cancel());
    }
    if (fullscreen) unawaited(engine.setFullscreen(false));
    unawaited(engine.dispose());
    super.dispose();
  }
}
