import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'activity_log.dart';
import 'app_window.dart';

/// The version in pubspec.yaml, passed in by tool/build.ps1. Empty in tests and `flutter run`.
const appVersion = String.fromEnvironment('APP_VERSION');

/// Lets tool/update_test.ps1 stand in for GitHub. Always empty in releases.
const _testServer = String.fromEnvironment('UPDATE_TEST_SERVER');

/// The GitHub repository with the releases, as `owner/name`.
/// While it is empty, the app doesn't look for updates.
const releaseRepo = 'the-ashraf/talfooz';

enum UpdateStep { available, downloading, ready, failed }

/// A newer version and how far its update is.
class UpdateState {
  const UpdateState(this.version, this.step, {this.progress = 0});
  final String version;
  final UpdateStep step;
  final double progress;
}

class _Package {
  const _Package(this.url, this.size, this.sha256);
  final Uri url;
  final int size;
  final String sha256;
}

/// Finds a newer release on GitHub, downloads its Talfooz.exe, checks it and starts it.
/// That file replaces the app once the app has closed (see tool/launcher).
class Updater {
  Updater(this.log, this.folder, {String? repo, this.version = appVersion,
    http.Client Function()? createClient, Future<void> Function(String, List<String>)? start,
    Future<void> Function()? quit})
    : repo = repo ?? (_testServer.isEmpty ? releaseRepo : 'test/talfooz'),
      _createClient = createClient ?? http.Client.new, _start = start ?? _startProgram,
      _quit = quit ?? _quitApp;

  static const fileName = 'Talfooz.exe';
  static const _largest = 300 * 1024 * 1024;

  final ActivityLog log;
  /// Where the download is kept until the next start.
  final String folder;
  final String repo, version;
  final http.Client Function() _createClient;
  final Future<void> Function(String, List<String>) _start;
  final Future<void> Function() _quit;
  _Package? _package;

  /// Null while there is no newer version.
  final state = ValueNotifier<UpdateState?>(null);

  Uri _url(String host, String path) =>
      _testServer.isEmpty ? Uri.https(host, path) : Uri.parse('$_testServer$path');

  Future<void> check() async {
    _deleteDownload();
    if (repo.isEmpty || parseVersion(version) == null) return;
    final client = _createClient();
    try {
      final response = await client.get(_url('api.github.com', '/repos/$repo/releases/latest'),
        headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'Talfooz'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        return log.add('update_check_failed', {'status': response.statusCode});
      }
      final body = jsonDecode(response.body);
      final tag = body is Map ? body['tag_name'] : null;
      if (tag is! String || !isNewer(tag, version)) return;
      _package = _findPackage(tag, (body as Map)['assets']);
      final newer = parseVersion(tag)!.join('.');
      state.value = UpdateState(newer, UpdateStep.available);
      log.add('update_available', {'version': newer, 'can_install': _package != null});
    } on Exception catch (e) {
      // No internet or a GitHub problem must not get in the way of watching.
      log.add('update_check_failed', {'error': '$e'});
    } finally {
      client.close();
    }
  }

  /// The address is built here, so an answer can't point the app at another site.
  _Package? _findPackage(String tag, Object? assets) {
    if (assets is! List) return null;
    for (final asset in assets) {
      if (asset case {'name': fileName, 'size': final int size, 'digest': final String digest}
          when size > 0 && size <= _largest && RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest)) {
        return _Package(_url('github.com', '/$repo/releases/download/${tag.trim()}/$fileName'),
            size, digest.substring(7));
      }
    }
    return null;
  }

  Future<void> download() async {
    final newer = state.value;
    if (newer == null || newer.step == UpdateStep.downloading || newer.step == UpdateStep.ready) return;
    final package = _package;
    if (package == null) return _fail(newer.version, 'the release has no usable $fileName');
    state.value = UpdateState(newer.version, UpdateStep.downloading);
    log.add('update_download_started', {'version': newer.version, 'bytes': package.size});
    final client = _createClient();
    IOSink? sink;
    try {
      Directory(folder).createSync(recursive: true);
      final part = File(p.join(folder, '$fileName.part'));
      final response = await client.send(http.Request('GET', package.url))
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) throw HttpException('status ${response.statusCode}');
      final digest = _DigestSink();
      final hash = sha256.startChunkedConversion(digest);
      final file = sink = part.openWrite();
      var received = 0, shown = 0;
      await file.addStream(response.stream.timeout(const Duration(seconds: 30)).map((chunk) {
        received += chunk.length;
        if (received > package.size) throw const HttpException('larger than announced');
        hash.add(chunk);
        final percent = received * 100 ~/ package.size;
        if (percent > shown) {
          shown = percent;
          state.value = UpdateState(newer.version, UpdateStep.downloading, progress: percent / 100);
        }
        return chunk;
      }));
      await file.close();
      sink = null;
      hash.close();
      if (received != package.size || '${digest.value}' != package.sha256) {
        throw const HttpException('the file does not match its checksum');
      }
      part.renameSync(p.join(folder, fileName));
      state.value = UpdateState(newer.version, UpdateStep.ready);
      log.add('update_ready', {'version': newer.version});
    } on Exception catch (e) {
      try {
        await sink?.close();
      } on Exception {
        // The first problem is the one to report.
      }
      _deleteDownload();
      _fail(newer.version, '$e');
    } finally {
      client.close();
    }
  }

  /// Starts the new file, which waits for this app to close.
  Future<void> restart() async {
    final ready = state.value;
    if (ready?.step != UpdateStep.ready) return;
    try {
      await _start(p.join(folder, fileName), const []);
      log.add('update_restarting', {'version': ready!.version});
      await _quit();
    } on ProcessException catch (e) {
      _fail(ready!.version, e.message);
    }
  }

  /// The way out when updating here doesn't work.
  Future<void> openDownloadPage() async {
    log.add('update_page_opened');
    try {
      await _start('explorer.exe', ['${Uri.https('github.com', '/$repo/releases/latest')}']);
    } on ProcessException catch (e) {
      log.add('update_page_failed', {'error': e.message});
    }
  }

  void _fail(String version, String reason) {
    log.add('update_failed', {'version': version, 'reason': reason});
    state.value = UpdateState(version, UpdateStep.failed);
  }

  void _deleteDownload() {
    try {
      final directory = Directory(folder);
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    } on FileSystemException {
      // Still in use just after an update. The next start deletes it.
    }
  }

  static Future<void> _startProgram(String program, List<String> arguments) =>
      Process.start(program, arguments, mode: ProcessStartMode.detached);

  static Future<void> _quitApp() async => closeAppWindow();

  static List<int>? parseVersion(String text) {
    final match = RegExp(r'^v?(\d{1,6})\.(\d{1,6})\.(\d{1,6})$').firstMatch(text.trim());
    return match == null ? null : [for (var i = 1; i <= 3; i++) int.parse(match[i]!)];
  }

  static bool isNewer(String candidate, String current) {
    final a = parseVersion(candidate), b = parseVersion(current);
    if (a == null || b == null) return false;
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i] > b[i];
    }
    return false;
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// The running version, with a button when there is a newer one. Restarting takes a second click,
/// so an update never interrupts a movie.
class VersionAndUpdate extends StatelessWidget {
  const VersionAndUpdate({super.key, required this.updates});
  final Updater? updates;

  @override
  Widget build(BuildContext context) {
    final updates = this.updates;
    final version = updates?.version ?? appVersion;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(
        version.isEmpty ? 'Development version' : 'Version $version',
        style: const TextStyle(fontSize: 12, color: Colors.white54))),
      if (updates != null) _button(updates),
    ]);
  }

  Widget _button(Updater updates) => ValueListenableBuilder(valueListenable: updates.state, builder: (_, state, _) {
      if (state == null) return const SizedBox.shrink();
      final (IconData icon, String label, VoidCallback? action) = switch (state.step) {
        UpdateStep.available =>
          (Icons.download, 'Update to ${state.version}', updates.download),
        UpdateStep.downloading =>
          (Icons.downloading, 'Downloading update: ${(state.progress * 100).round()}%', null),
        UpdateStep.ready =>
          (Icons.restart_alt, 'Restart to finish updating', updates.restart),
        UpdateStep.failed =>
          (Icons.open_in_new, 'Update failed. Open the download page', updates.openDownloadPage),
      };
      return Padding(padding: const EdgeInsets.all(8), child: FilledButton.tonalIcon(
        onPressed: action, icon: Icon(icon), label: Text(label)));
    });
}
