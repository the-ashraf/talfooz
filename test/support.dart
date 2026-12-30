import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:talfooz/core/activity_log.dart';
import 'package:talfooz/core/database.dart';
import 'package:talfooz/core/redactor.dart';
import 'package:talfooz/core/secret_protector.dart';
import 'package:talfooz/player/video_engine.dart';
import 'package:talfooz/xtream/xtream_client.dart';
import 'package:sqlite3/sqlite3.dart';

final login = XtreamLogin(Uri.parse('http://tv.test:8080'), 'alice99', 'p@ss/word');

AppDatabase memoryDatabase() => AppDatabase(sqlite3.openInMemory());

class TestLog {
  TestLog() : directory = Directory.systemTemp.createTempSync('talfooz_log') {
    log = ActivityLog(directory.path, redactor);
  }
  final Directory directory;
  final redactor = Redactor();
  late final ActivityLog log;

  String get text => directory.listSync().whereType<File>()
      .map((f) => f.readAsStringSync()).join();
  List<Map<String, Object?>> get events => const LineSplitter().convert(text)
      .map((l) => jsonDecode(l) as Map<String, Object?>).toList();
  Iterable<Map<String, Object?>> named(String event) =>
      events.where((e) => e['event'] == event);
  void delete() => directory.deleteSync(recursive: true);
}

class PlainProtector implements SecretProtector {
  @override
  Uint8List protect(String text) => utf8.encode(text);
  @override
  String unprotect(Uint8List data) => utf8.decode(data);
}

class FakeEngine implements VideoEngine {
  final positions = StreamController<Duration>.broadcast(sync: true);
  final durations = StreamController<Duration>.broadcast(sync: true);
  final playings = StreamController<bool>.broadcast(sync: true);
  final completions = StreamController<void>.broadcast(sync: true);
  final texts = StreamController<String>.broadcast(sync: true);
  final opens = <Duration>[];
  final seeks = <Duration>[];
  final volumes = <double>[];
  StreamStats current = const StreamStats(bytesPerSecond: 100000, bufferedSeconds: 10);
  final shortBuffers = <bool>[];
  bool disposed = false;
  int stops = 0;

  @override
  Stream<Duration> get position => positions.stream;
  @override
  Stream<Duration> get duration => durations.stream;
  @override
  Stream<bool> get playing => playings.stream;
  @override
  Stream<void> get completed => completions.stream;
  @override
  Stream<String> get messages => texts.stream;
  @override
  List<TrackOption> get audioTracks => const [];
  @override
  List<TrackOption> get subtitleTracks => const [];
  @override
  Future<void> open(Uri url, {Duration start = Duration.zero}) async => opens.add(start);
  @override
  Future<void> setShortBuffer(bool short) async => shortBuffers.add(short);
  @override
  Future<void> stop() async => stops++;
  @override
  Future<void> setPlaying(bool playing) async => playings.add(playing);
  @override
  Future<void> seek(Duration position) async => seeks.add(position);
  @override
  Future<void> setVolume(double percent) async => volumes.add(percent);
  @override
  Future<void> selectAudio(String id) async {}
  @override
  Future<void> selectSubtitle(String id) async {}
  @override
  Future<StreamStats> stats() async => current;
  @override
  Future<void> setFullscreen(bool on) async {}
  @override
  Widget view() => const SizedBox.expand();
  @override
  Future<void> dispose() async => disposed = true;
}
