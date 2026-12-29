import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'app.dart';
import 'core/activity_log.dart';
import 'core/app_paths.dart';
import 'core/database.dart';
import 'core/redactor.dart';
import 'core/secret_protector.dart';
import 'core/updates.dart';
import 'player/mpv_engine.dart';
import 'profiles/profile_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSizeBytes = 200 * 1024 * 1024;

  final paths = AppPaths.standard();
  final redactor = Redactor();
  final log = ActivityLog(paths.logs, redactor)..deleteOld();
  log.add('app_started', {'version': appVersion.isEmpty ? 'dev' : appVersion});

  final showError = FlutterError.onError;
  FlutterError.onError = (details) {
    // Missing posters are common and already show a placeholder.
    if (details.library != 'image resource service') {
      log.add('app_error', {'error': details.exceptionAsString(), 'stack': '${details.stack}'});
    }
    showError?.call(details);
  };
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    log.add('app_error', {'error': '$error', 'stack': '$stack'});
    return true;
  };

  final database = AppDatabase.open(paths.database);
  final updates = Updater(log, paths.update);
  unawaited(updates.check());
  runApp(PlayerApp(services: Services(
    database: database, log: log, redactor: redactor,
    profiles: ProfileStore(database, WindowsSecretProtector(), redactor),
    createEngine: MpvEngine.new, updates: updates)));
}
