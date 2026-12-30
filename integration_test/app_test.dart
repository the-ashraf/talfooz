// Drives the real app and the real video player against tool/fake_server.dart.
// Run it with tool/integration.ps1.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:talfooz/app.dart';
import 'package:talfooz/core/activity_log.dart';
import 'package:talfooz/core/app_paths.dart';
import 'package:talfooz/core/database.dart';
import 'package:talfooz/core/redactor.dart';
import 'package:talfooz/core/secret_protector.dart';
import 'package:talfooz/player/mpv_engine.dart';
import 'package:talfooz/player/player_controller.dart';
import 'package:talfooz/player/player_page.dart';
import 'package:talfooz/player/stall_diagnosis.dart';
import 'package:talfooz/profiles/profile_store.dart';
import 'package:media_kit/media_kit.dart';

const _shots = String.fromEnvironment('SHOTS');
late PlayerController player;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  MediaKit.ensureInitialized();

  late Directory data;
  late AppDatabase database;
  late Services services;
  setUpAll(() {
    data = Directory.systemTemp.createTempSync('talfooz_app_test');
    final paths = AppPaths(data.path);
    final redactor = Redactor();
    database = AppDatabase.open(paths.database);
    services = Services(database: database, redactor: redactor,
      log: ActivityLog(paths.logs, redactor), createEngine: MpvEngine.new,
      profiles: ProfileStore(database, WindowsSecretProtector(), redactor));
  });
  String logText() => Directory('${data.path}/logs').listSync()
      .whereType<File>().map((f) => f.readAsStringSync()).join();
  tearDownAll(() {
    if (_shots.isNotEmpty) File('$_shots/activity.jsonl').writeAsStringSync(logText());
    database.db.close();
    data.deleteSync(recursive: true);
  });

  Future<void> shot(WidgetTester tester, String name) async {
    if (_shots.isEmpty) return;
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(tester.binding.renderViews.first.paintBounds);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  }

  Future<void> until(WidgetTester tester, String what, bool Function() done,
      {int seconds = 20}) async {
    final watch = Stopwatch()..start();
    while (!done()) {
      if (watch.elapsed.inSeconds > seconds) {
        await shot(tester, 'failed');
        fail('Timed out: $what. Log:\n${logText().split('\n').reversed.take(8).join('\n')}');
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
  bool shows(Finder f) => f.evaluate().isNotEmpty;

  Future<void> login(WidgetTester tester) async {
    await tester.pumpWidget(PlayerApp(key: UniqueKey(), services: services));
    await tester.pump(const Duration(milliseconds: 300));
    if (shows(find.text('Test'))) {
      await tester.tap(find.text('Test'));
    } else {
      await tester.tap(find.text('Add profile'));
      await until(tester, 'login form', () => shows(find.text('Username')));
      await tester.pump(const Duration(milliseconds: 600)); // Opening animation.
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Test');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(fields.at(1), '127.0.0.1:8899');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(fields.at(2), 'demo');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(fields.at(3), 'demo');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Log in'));
    }
    await until(tester, 'home', () => shows(find.textContaining('connections in use')));
    await tester.pump(const Duration(milliseconds: 500));
    await shot(tester, '1-home');
    await tester.tap(find.text('Movies'));
    await until(tester, 'folder', () => shows(find.textContaining('Works normally')));
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> play(WidgetTester tester, String title) async {
    await tester.ensureVisible(find.textContaining(title).first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.textContaining(title).first);
    await until(tester, 'details', () => shows(find.byIcon(Icons.play_arrow)) &&
        !shows(find.byType(CircularProgressIndicator)));
    await tester.pump(const Duration(milliseconds: 500));
    await shot(tester, '2-panel');
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump(const Duration(milliseconds: 600));
    player = tester.widget<PlayerPageProbe>(find.byType(PlayerPageProbe)).player;
  }
  bool moving(Duration from) => player.position > from + const Duration(seconds: 1);

  testWidgets('plays, skips, shows stream info and resumes', (tester) async {
    await login(tester);
    await play(tester, 'Works normally');
    await until(tester, 'playback', () => moving(Duration.zero));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    }
    await until(tester, 'one minute skip', () => moving(const Duration(seconds: 61)));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await until(tester, 'second skip', () => moving(const Duration(seconds: 121)));
    await until(tester, 'calm', () => player.diagnosis.cause == StallCause.none);
    expect(player.stats.width, 1280);
    expect(player.engine.audioTracks, isNotEmpty);
    await shot(tester, '3-player');
    player.setVolume(35);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 1));
    expect(player.fullscreen, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await until(tester, 'resume button', () => shows(find.textContaining('Resume 02:')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.textContaining('Resume 02:'));
    await tester.pump(const Duration(milliseconds: 600));
    player = tester.widget<PlayerPageProbe>(find.byType(PlayerPageProbe)).player;
    await until(tester, 'resumed', () => moving(const Duration(seconds: 122)));
    expect(player.volume, 35);
    expect(await (player.engine as MpvEngine).actualVolume(), 35);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Continue watching'));
    await until(tester, 'remove', () => shows(find.byTooltip('Remove from Continue watching')));
    await tester.pump(const Duration(milliseconds: 500));
    await shot(tester, '9-continue');
  });

  testWidgets('the picture follows a skip', (tester) async {
    await login(tester);
    await play(tester, 'Works normally');
    await until(tester, 'playback', () => moving(Duration.zero));
    for (final target in [61, 121, 242, 32]) {
      player.seekTo(Duration(seconds: target));
      final watch = Stopwatch()..start();
      await until(tester, 'skip to $target', () => player.position.inSeconds >= target &&
          player.position.inSeconds < target + 20);
      for (var i = 0; i < 4; i++) {
        final name = 'skip-$target-$i';
        await shot(tester, name);
        debugPrint('SKIP $name after ${watch.elapsedMilliseconds} ms at ${player.position}');
        await tester.pump(const Duration(milliseconds: 700));
      }
    }
  });

  testWidgets('explains a slow stream', (tester) async {
    await login(tester);
    await play(tester, 'Slow stream');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await until(tester, 'slow message', () => player.diagnosis.message.contains('too slow'), seconds: 40);
    await shot(tester, '4-slow');
  });

  testWidgets('recovers from a dropped connection', (tester) async {
    await login(tester);
    await play(tester, 'Drops once');
    await until(tester, 'playback', () => moving(Duration.zero));
    player.seekTo(const Duration(seconds: 45));
    await until(tester, 'played past the drop', () => moving(const Duration(seconds: 65)), seconds: 45);
  });

  testWidgets('shows no error when all data has arrived', (tester) async {
    await login(tester);
    await play(tester, 'Hides its size');
    await until(tester, 'playback', () => moving(Duration.zero));
    player.seekTo(const Duration(seconds: 335));
    await until(tester, 'all data', () => moving(const Duration(seconds: 335)) &&
        player.position.inSeconds + (player.stats.bufferedSeconds ?? 0) > player.duration.inSeconds - 2);
    while (!player.finished) {
      expect(player.diagnosis.cause, StallCause.none);
      expect(player.position, lessThanOrEqualTo(player.duration));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(player.reconnects, 0);
    await shot(tester, '10-all-data');
  });

  testWidgets('the list at the right edge plays another movie', (tester) async {
    await login(tester);
    await play(tester, 'Works normally');
    await until(tester, 'playback', () => moving(Duration.zero));
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: size.center(Offset.zero));
    await mouse.moveTo(Offset(size.width - 2, size.height / 2));
    await tester.pump(const Duration(milliseconds: 500));
    await shot(tester, '12-list');
    await tester.tap(find.widgetWithText(ListTile, '8. Hides its size'));
    await until(tester, 'the other movie', () => player.movie.id == 8 && moving(Duration.zero));
    expect(player.reconnects, 0);
    expect(player.failed, isFalse);
    await mouse.removePointer();
  });

  testWidgets('recovers when a skip gets no answer', (tester) async {
    await login(tester);
    await play(tester, 'Freezes on a skip');
    await until(tester, 'playback', () => moving(Duration.zero));
    final watch = Stopwatch()..start();
    player.seekTo(const Duration(seconds: 242));
    await until(tester, 'slow message', () => player.diagnosis.message.contains('slow to answer'));
    await shot(tester, '11-frozen-skip');
    await until(tester, 'recovery', () => moving(const Duration(seconds: 242)));
    debugPrint('RECOVERED after ${watch.elapsedMilliseconds} ms');
    expect(player.reconnects, 1);
    expect(player.position, lessThan(const Duration(seconds: 260)));
  });

  testWidgets('explains a server that stops sending', (tester) async {
    await login(tester);
    await play(tester, 'Stops sending');
    await until(tester, 'playback', () => moving(Duration.zero));
    player.seekTo(const Duration(seconds: 47));
    await until(tester, 'no data message', () => player.diagnosis.cause == StallCause.noData, seconds: 40);
    await shot(tester, '5-no-data');
  });

  testWidgets('explains refusals and the connection limit', (tester) async {
    await login(tester);
    await play(tester, 'Refused by server');
    await until(tester, 'refusal', () => player.failed, seconds: 30);
    expect(player.diagnosis.cause, StallCause.refused);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 1));
    await play(tester, 'Connection limit reached');
    await until(tester, 'limit', () => player.failed, seconds: 30);
    expect(player.diagnosis.cause, StallCause.connectionLimit);
    await shot(tester, '6-limit');
  });

  testWidgets('opens and scrolls 20,000 movies', (tester) async {
    await login(tester);
    await tester.tap(find.text('Huge folder'));
    await until(tester, 'huge folder', () => shows(find.text('20000')));
    await tester.drag(find.byType(GridView), const Offset(0, -3000));
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, '7-grid');
    await tester.tap(find.byTooltip('List'));
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, '8-list');
    await tester.tap(find.byTooltip('Grid'));
  });

  testWidgets('the log has no login in it', (tester) async {
    expect(logText(), contains('stream_opened'));
    expect(logText(), isNot(contains('demo')));
    expect(logText(), isNot(contains('ytdl')));
  });
}
