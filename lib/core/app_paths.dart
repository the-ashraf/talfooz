import 'dart:io';

import 'package:path/path.dart' as p;

/// Where the app keeps its database and logs.
class AppPaths {
  AppPaths(this.root) {
    Directory(logs).createSync(recursive: true);
  }

  /// `IPTV_DATA_DIR` lets tests use a separate folder.
  factory AppPaths.standard() {
    final override = Platform.environment['IPTV_DATA_DIR'];
    if (override != null && override.isNotEmpty) return AppPaths(override);
    final base = Platform.environment['LOCALAPPDATA'];
    if (base == null) throw StateError('LOCALAPPDATA is not set');
    return AppPaths(p.join(base, 'IptvPlayer'));
  }

  final String root;
  String get logs => p.join(root, 'logs');
  String get database => p.join(root, 'player.db');
}
