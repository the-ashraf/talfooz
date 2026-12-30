import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:talfooz/core/updates.dart';

import 'support.dart';

final exe = List.generate(5000, (i) => i % 251);

void main() {
  late TestLog log;
  late String folder;
  late List<String> started;
  late List<Uri> asked;
  var quits = 0;
  setUp(() {
    log = TestLog();
    folder = p.join(log.directory.path, 'update');
    started = [];
    asked = [];
    quits = 0;
  });
  tearDown(() => log.delete());

  Updater updater(Future<http.Response> Function(http.Request) reply,
      {String repo = 'someone/talfooz', String version = '0.9.0'}) =>
    Updater(log.log, folder, repo: repo, version: version,
      createClient: () => MockClient((request) {
        asked.add(request.url);
        return reply(request);
      }),
      start: (program, arguments) async => started.add([program, ...arguments].join(' ')),
      quit: () async => quits++);

  Updater release({List<int>? sent, String? digest, int? size, String name = 'Talfooz.exe'}) =>
    updater((request) async => request.url.host == 'api.github.com'
      ? http.Response(jsonEncode({'tag_name': 'v0.10.0', 'assets': [
          {'name': 'Talfooz.exe.sha256', 'size': 79, 'digest': 'sha256:${'0' * 64}'},
          {'name': name, 'size': size ?? exe.length, 'digest': digest ?? 'sha256:${sha256.convert(exe)}',
            'browser_download_url': 'https://bad.test/evil.exe'}]}), 200)
      : http.Response.bytes(sent ?? exe, 200));

  test('versions compare as numbers', () {
    expect(Updater.isNewer('v0.10.0', '0.9.9'), isTrue);
    expect(Updater.isNewer('v1.0.0', '1.0.0'), isFalse);
    expect(Updater.isNewer('0.8.9', '0.9.0'), isFalse);
    expect(Updater.isNewer('nightly', '0.9.0'), isFalse);
    expect(Updater.isNewer('v1.0.0', ''), isFalse);
  });

  test('problems with the check are logged and never thrown', () async {
    for (final reply in <Future<http.Response> Function(http.Request)>[
      (_) async => http.Response('', 404),
      (_) async => http.Response('not json', 200),
      (_) async => throw const SocketException('offline'),
    ]) {
      final updates = updater(reply);
      await updates.check();
      expect(updates.state.value, isNull);
    }
    expect(log.named('update_check_failed'), hasLength(3));
  });

  test('nothing is requested without a repository or version', () async {
    await updater((_) async => http.Response('', 200), repo: '').check();
    await updater((_) async => http.Response('', 200), version: '').check();
    expect(asked, isEmpty);
  });

  test('a good file is saved, started, and cleaned up at the next start', () async {
    final updates = release();
    await updates.check();
    await updates.restart(); // Too early, so nothing may happen.
    expect(started, isEmpty);
    await updates.download();
    expect(updates.state.value!.step, UpdateStep.ready);
    expect(asked.last, Uri.parse('https://github.com/someone/talfooz/releases/download/v0.10.0/Talfooz.exe'));
    final file = File(p.join(folder, 'Talfooz.exe'));
    expect(file.readAsBytesSync(), exe);
    await updates.restart();
    expect(started, [file.path]);
    expect(quits, 1);
    await release().check();
    expect(file.existsSync(), isFalse);
  });

  test('a changed, short, long or unlisted file is never started', () async {
    for (final updates in [
      release(sent: [...exe]..[0] = 99),
      release(sent: exe.sublist(1)),
      release(sent: [...exe, 1]),
      release(digest: 'md5:123'),
      release(size: 1 << 40),
      release(name: 'Other.exe'),
    ]) {
      await updates.check();
      await updates.download();
      await updates.restart();
      expect(updates.state.value!.step, UpdateStep.failed);
      expect(Directory(folder).existsSync(), isFalse);
    }
    expect(started, isEmpty);
    expect(quits, 0);
  });

  testWidgets('the button leads from update to restart', (tester) async {
    final updates = release();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: VersionAndUpdate(updates: updates))));
    expect(find.byType(FilledButton), findsNothing);
    expect(find.text('Version 0.9.0'), findsOneWidget);
    await tester.runAsync(updates.check);
    await tester.pump();
    expect(find.text('Update to 0.10.0'), findsOneWidget);
    await tester.runAsync(updates.download);
    await tester.pump();
    await tester.tap(find.text('Restart to finish updating'));
    await tester.pump();
    expect(quits, 1);
  });

  testWidgets('a failed update offers the download page', (tester) async {
    final updates = release(sent: [1]);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: VersionAndUpdate(updates: updates))));
    await tester.runAsync(updates.check);
    await tester.runAsync(updates.download);
    await tester.pump();
    await tester.tap(find.text('Update failed. Open the download page'));
    expect(started, ['explorer.exe https://github.com/someone/talfooz/releases/latest']);
  });
}
