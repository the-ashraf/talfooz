import 'package:flutter_test/flutter_test.dart';
import 'package:iptv_player/core/redactor.dart';
import 'package:iptv_player/movies/movie_store.dart';
import 'package:iptv_player/player/player_controller.dart';
import 'package:iptv_player/player/stall_diagnosis.dart';
import 'package:iptv_player/player/video_engine.dart';
import 'package:iptv_player/profiles/profile_store.dart';
import 'package:iptv_player/xtream/models.dart';

import 'support.dart';
import 'xtream_test.dart' show answering;

Future<void> pause([int ms = 40]) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  late FakeEngine engine;
  late TestLog log;
  late MovieStore store;
  late PlayerController player;
  final movie = Movie(id: 5, name: 'Film', extension: 'mkv');

  setUp(() async {
    engine = FakeEngine();
    log = TestLog();
    final db = memoryDatabase();
    store = MovieStore(db, ProfileStore(db, PlainProtector(), Redactor()).add('A', login).id);
    player = PlayerController(engine: engine, store: store, log: log.log, movie: movie,
      client: answering({'user_info': {'auth': 1, 'active_cons': 1, 'max_connections': 1}}),
      skipDelay: const Duration(milliseconds: 20),
      tickEvery: const Duration(milliseconds: 10),
      retryDelays: List.filled(5, const Duration(milliseconds: 5)));
    await player.begin();
    engine.durations.add(const Duration(hours: 1));
    engine.positions.add(const Duration(minutes: 10));
  });

  tearDown(() {
    if (!engine.disposed) player.dispose();
    log.delete();
  });

  test('quick skips become one jump', () async {
    for (var i = 0; i < 5; i++) {
      player.skip(const Duration(seconds: 10));
    }
    expect(player.shownPosition, const Duration(minutes: 10, seconds: 50));
    await pause();
    expect(engine.seeks, [const Duration(minutes: 10, seconds: 50)]);
    // The old position may still arrive; the next skip must build on the target.
    engine.positions.add(const Duration(minutes: 10, seconds: 1));
    player.skip(const Duration(seconds: 10));
    await pause();
    expect(engine.seeks.last, const Duration(minutes: 11));
  });

  test('skips stay inside the movie', () async {
    player.skip(const Duration(hours: -5));
    expect(player.shownPosition, Duration.zero);
    player.skip(const Duration(hours: 5));
    expect(player.shownPosition, const Duration(minutes: 59, seconds: 58));
  });

  test('an early end reconnects at the same place', () async {
    engine.completions.add(null);
    await pause();
    expect(player.finished, isFalse);
    expect(engine.opens, [Duration.zero, const Duration(minutes: 10)]);
    expect(log.named('reconnect').single['reason'], 'stream ended early');
  });

  test('the real end finishes and forgets the place', () async {
    store.saveProgress(movie, const Duration(minutes: 10), const Duration(hours: 1));
    engine.positions.add(const Duration(minutes: 59, seconds: 58));
    engine.completions.add(null);
    expect(player.finished, isTrue);
    expect(store.progress(5), isNull);
  });

  test('a refusal explains the connection limit and stops retrying', () async {
    // Every try is refused, as a full connection limit would do.
    engine.current = const StreamStats(idle: true);
    for (var i = 0; i < 4; i++) {
      await player.beginAgainForTest();
      engine.texts.add('ffmpeg: http: HTTP error 403 Forbidden');
      await pause();
    }
    expect(player.diagnosis.cause, StallCause.connectionLimit);
    expect(player.failed, isTrue);
    expect(log.named('gave_up'), hasLength(1));
  });

  test('a video that will not open is explained by asking the server', () async {
    final refusing = PlayerController(engine: engine, store: store, log: log.log, movie: movie,
      client: answering('', status: 404), tickEvery: const Duration(milliseconds: 10));
    await refusing.begin();
    engine.texts.add('stream: Failed to open http://x/y.');
    await pause();
    expect(refusing.diagnosis.cause, StallCause.refused);
    expect(refusing.diagnosis.message, contains('404'));
    refusing.dispose();
  });

  test('a frozen speed reading means no data', () async {
    engine.current = const StreamStats(bytesPerSecond: 90000, waitingForData: true);
    await pause(100);
    expect(player.stats.bytesPerSecond, 0);
  });

  test('the volume is remembered for the next movie', () async {
    expect(engine.volumes, [100]);
    player..setVolume(60)..setVolume(35)..leaving();
    final next = FakeEngine();
    final second = PlayerController(engine: next, store: store, log: log.log,
        movie: movie, client: answering({}));
    await second.begin();
    expect(second.volume, 35);
    expect(next.volumes, [35]);
    expect(next.opens, hasLength(1));
    second.dispose();
  });

  test('closing saves the place and stops the video', () {
    player.dispose();
    expect(engine.disposed, isTrue);
    expect(store.progress(5)!.position, const Duration(minutes: 10));
  });

  group('diagnosis', () {
    Diagnosis check(StreamStats s, {int wait = 5, double drops = 0, bool opened = true}) =>
        diagnose(stats: s, opened: opened, waiting: Duration(seconds: wait), dropsPerSecond: drops);

    test('names the likely cause', () {
      expect(check(const StreamStats(bytesPerSecond: 0, waitingForData: true)).cause, StallCause.noData);
      final slow = check(const StreamStats(
          bytesPerSecond: 100000, waitingForData: true, neededBitsPerSecond: 5e6));
      expect(slow.cause, StallCause.tooSlow);
      expect(slow.message, contains('0.80 Mb/s'));
      expect(check(const StreamStats(bytesPerSecond: 90000, seeking: true, seekable: false)).cause,
          StallCause.notSeekable);
      expect(check(const StreamStats(bufferedSeconds: 20), drops: 12).cause, StallCause.pcTooSlow);
      expect(check(const StreamStats(bytesPerSecond: 0, bufferedSeconds: 60)).cause, StallCause.none);
    });
  });
}
