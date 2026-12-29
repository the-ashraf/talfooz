/// Removes logins from text before it reaches the activity log.
///
/// Xtream puts the username and password inside stream addresses, so every
/// address is cut down to its host as well.
class Redactor {
  final _secrets = <String>{};

  static final _url = RegExp(r'\b([a-z][a-z0-9+.-]*)://([^\s/"<>?#]+)[^\s"<>]*',
      caseSensitive: false);
  static final _path = RegExp(
      r'/?\b(movie|live|series)/[^/\s]+/[^/\s]+/', caseSensitive: false);
  static final _query = RegExp(r'\b(username|password|token)=[^&\s]*',
      caseSensitive: false);

  void addSecret(String value) {
    // Very short values would blank out ordinary words. The address rules
    // above still cover them.
    if (value.length < 3) return;
    _secrets
      ..add(value)
      ..add(Uri.encodeComponent(value))
      ..add(Uri.encodeQueryComponent(value));
  }

  String clean(String text) {
    // Logins go first: a password containing '@' or '/' would otherwise be
    // split by the address rule and leave a piece behind.
    var out = _hideSecrets(text);
    out = out.replaceAllMapped(_url, (m) {
      final host = m[2]!.split('@').last;
      return '${m[1]}://$host/[hidden]';
    });
    out = out.replaceAllMapped(_path, (m) => '/${m[1]}/[hidden]/');
    out = out.replaceAllMapped(_query, (m) => '${m[1]}=[hidden]');
    return out;
  }

  String _hideSecrets(String text) {
    var out = text;
    final longestFirst = _secrets.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final secret in longestFirst) {
      out = out.replaceAll(secret, '[hidden]');
    }
    return out;
  }

  Object? cleanValue(Object? value) => switch (value) {
    null || num() || bool() => value,
    final Map<Object?, Object?> map => {
      for (final e in map.entries) '${e.key}': cleanValue(e.value),
    },
    final Iterable<Object?> list => list.map(cleanValue).toList(),
    _ => clean('$value'),
  };
}
