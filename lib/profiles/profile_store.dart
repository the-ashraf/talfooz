import 'dart:convert';

import '../core/database.dart';
import '../core/redactor.dart';
import '../core/secret_protector.dart';
import '../xtream/xtream_client.dart';

class Profile {
  const Profile(this.id, this.name, this.server);
  final int id;
  final String name;
  final Uri server;
}

class ProfileStore {
  ProfileStore(this._database, this._protector, this._redactor);

  final AppDatabase _database;
  final SecretProtector _protector;
  final Redactor _redactor;

  List<Profile> all() => [
    for (final row in _database.db.select(
      'SELECT id, name, server FROM profiles ORDER BY name COLLATE NOCASE'))
      Profile(row['id'] as int, row['name'] as String,
          Uri.parse(row['server'] as String)),
  ];

  Profile add(String name, XtreamLogin login) {
    _hide(login);
    // Both parts are encrypted, so the database alone reveals neither.
    final secret = _protector.protect(jsonEncode([login.username, login.password]));
    _database.db.execute(
      'INSERT INTO profiles (name, server, secret) VALUES (?, ?, ?)',
      [name, '${login.server}', secret],
    );
    return Profile(_database.db.lastInsertRowId, name, login.server);
  }

  XtreamLogin login(Profile profile) {
    final row = _database.db
        .select('SELECT secret FROM profiles WHERE id = ?', [profile.id]).first;
    final parts = jsonDecode(_protector.unprotect(row['secret'])) as List<Object?>;
    final login = XtreamLogin(profile.server, parts[0]! as String, parts[1]! as String);
    _hide(login);
    return login;
  }

  void remove(Profile profile) =>
      _database.db.execute('DELETE FROM profiles WHERE id = ?', [profile.id]);

  void _hide(XtreamLogin login) => _redactor
    ..addSecret(login.username)
    ..addSecret(login.password);
}
