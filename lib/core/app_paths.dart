import 'dart:io';

import 'package:path/path.dart' as p;

/// Where the app keeps its database and logs.
class AppPaths {
  AppPaths(this.root) {
    Directory(logs).createSync(recursive: true);
  }

  /// `TALFOOZ_DATA_DIR` lets tests use a separate folder.
  factory AppPaths.standard() {
    final override = Platform.environment['TALFOOZ_DATA_DIR'];
    if (override != null && override.isNotEmpty) return AppPaths(override);
    final base = Platform.environment['LOCALAPPDATA'];
    if (base == null) throw StateError('LOCALAPPDATA is not set');
    return AppPaths(dataFolder(base));
  }

  /// Moves the data saved under the app's first name, IptvPlayer.
  /// If Windows refuses, for example because the old app is open, it stays in use.
  static String dataFolder(String base) {
    final current = p.join(base, 'Talfooz');
    final old = Directory(p.join(base, 'IptvPlayer'));
    if (Directory(current).existsSync() || !old.existsSync()) return current;
    try {
      return old.renameSync(current).path;
    } on FileSystemException {
      return old.path;
    }
  }

  final String root;
  String get logs => p.join(root, 'logs');
  String get update => p.join(root, 'update');
  String get database => p.join(root, 'player.db');
}
