import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:talfooz/core/activity_log.dart';
import 'package:talfooz/core/app_paths.dart';
import 'package:talfooz/core/redactor.dart';
import 'package:talfooz/core/secret_protector.dart';
import 'package:talfooz/profiles/profile_store.dart';

import 'support.dart';

void main() {
  group('data folder', () {
    late Directory base;
    setUp(() => base = Directory.systemTemp.createTempSync('talfooz_paths'));
    tearDown(() => base.deleteSync(recursive: true));
    File database(String folder) => File(p.join(base.path, folder, 'player.db'));

    test('data saved under the old name moves to Talfooz', () {
      database('IptvPlayer')..createSync(recursive: true)..writeAsStringSync('old');
      expect(AppPaths.dataFolder(base.path), p.join(base.path, 'Talfooz'));
      expect(database('Talfooz').readAsStringSync(), 'old');
      expect(Directory(p.join(base.path, 'IptvPlayer')).existsSync(), isFalse);
    });

    test('existing Talfooz data is never replaced', () {
      database('IptvPlayer')..createSync(recursive: true)..writeAsStringSync('old');
      database('Talfooz')..createSync(recursive: true)..writeAsStringSync('new');
      expect(AppPaths.dataFolder(base.path), p.join(base.path, 'Talfooz'));
      expect(database('Talfooz').readAsStringSync(), 'new');
      expect(database('IptvPlayer').readAsStringSync(), 'old');
    });

    test('the old folder stays in use while a file in it is open', () {
      final open = (database('IptvPlayer')..createSync(recursive: true)).openSync();
      addTearDown(open.closeSync);
      expect(AppPaths.dataFolder(base.path), p.join(base.path, 'IptvPlayer'));
    });
  });

  test('logins never reach the log in any form', () {
    final t = TestLog();
    addTearDown(t.delete);
    t.redactor..addSecret(login.username)..addSecret(login.password);
    t.log.add('x', {
      'url': 'Failed to open http://tv.test:8080/movie/alice99/p%40ss%2Fword/5.mp4.',
      'raw': 'alice99 p@ss/word',
      'query': 'player_api.php?username=alice99&password=p%40ss%2Fword',
      'nested': ['http://alice99:p@ss/word@tv.test/x', {'a': 'alice99'}],
      'path': '/movie/ab/cd/5.mp4',
    });
    for (final secret in ['alice99', 'p@ss', 'p%40ss', 'ss/', 'Fword', '/ab/', '/cd/']) {
      expect(t.text, isNot(contains(secret)), reason: secret);
    }
    expect(t.text, contains('tv.test:8080'));
  });

  test('ordinary text and numbers are kept', () {
    expect(Redactor().clean('Opened Drama at 9:40'), 'Opened Drama at 9:40');
    expect(Redactor().cleanValue({'ms': 4}), {'ms': 4});
  });

  test('old logs are deleted, other files are not', () {
    final t = TestLog();
    addTearDown(t.delete);
    File('${t.directory.path}/activity-2020-01-01.jsonl').writeAsStringSync('{}');
    File('${t.directory.path}/keep.txt').writeAsStringSync('x');
    final log = ActivityLog(t.directory.path, t.redactor)..add('now')..deleteOld();
    expect(log.session, isNotEmpty);
    final names = t.directory.listSync().map((f) => f.uri.pathSegments.last);
    expect(names, contains('keep.txt'));
    expect(names, isNot(contains('activity-2020-01-01.jsonl')));
    expect(names, hasLength(2));
  });

  test('Windows encrypts and restores a login', () {
    final protector = WindowsSecretProtector();
    final data = protector.protect('pässword 日本');
    expect(String.fromCharCodes(data), isNot(contains('ssword')));
    expect(protector.unprotect(data), 'pässword 日本');
    expect(() => protector.unprotect(data..[data.length ~/ 2] ^= 1), throwsStateError);
  });

  test('profiles save, reload and delete with their data', () {
    final db = memoryDatabase();
    final redactor = Redactor();
    final store = ProfileStore(db, WindowsSecretProtector(), redactor);
    final profile = store.add('Home', login);
    db.db.execute("INSERT INTO favorites VALUES (?, 1, '{}', 0)", [profile.id]);
    expect(store.login(store.all().single).password, login.password);
    expect(redactor.clean('alice99'), '[hidden]');
    store.remove(profile);
    expect(store.all(), isEmpty);
    expect(db.db.select('SELECT * FROM favorites'), isEmpty);
  });
}
