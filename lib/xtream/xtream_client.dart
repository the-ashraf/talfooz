import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'models.dart';

const userAgent = 'Talfooz/0.1';

/// A failure with a message that is safe and useful to show.
class XtreamException implements Exception {
  const XtreamException(this.message);
  final String message;
  @override
  String toString() => message;
}

class XtreamLogin {
  const XtreamLogin(this.server, this.username, this.password);
  final Uri server;
  final String username;
  final String password;

  bool get encrypted => server.isScheme('https');

  /// Accepts `host:port`, or a longer pasted address, and keeps the origin.
  static Uri? parseServer(String text) {
    var value = text.trim();
    if (value.isEmpty) return null;
    if (!value.contains('://')) value = 'http://$value';
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) return null;
    if (!uri.isScheme('http') && !uri.isScheme('https')) return null;
    return Uri(scheme: uri.scheme, host: uri.host, port: uri.hasPort ? uri.port : null);
  }
}

class XtreamClient {
  XtreamClient(this.login, {http.Client? client, this.timeout = const Duration(seconds: 30)})
    : _http = client ?? http.Client();

  static const _maxBytes = 150 * 1024 * 1024;

  final XtreamLogin login;
  final Duration timeout;
  final http.Client _http;

  void close() => _http.close();

  Uri movieUrl(Movie movie) => login.server.replace(pathSegments: [
    'movie', login.username, login.password, '${movie.id}.${movie.extension}',
  ]);

  Future<Account> account() async {
    final json = await Isolate.run(_decoder(await _get({})));
    final user = json is Map ? json['user_info'] : null;
    if (user is! Map || readInt(user['auth']) != 1) {
      throw const XtreamException('The server rejected this username or password.');
    }
    return Account.fromJson(user.cast<String, Object?>());
  }

  /// Asks the server for one byte of a movie and returns its answer code, or
  /// null if it can't be reached. Used to explain why a movie won't open.
  Future<int?> movieStatus(Movie movie) async {
    final stop = Completer<void>();
    try {
      final request = http.AbortableRequest('GET', movieUrl(movie), abortTrigger: stop.future)
        ..headers['User-Agent'] = userAgent
        ..headers['Range'] = 'bytes=0-0';
      final response = await _http.send(request).timeout(const Duration(seconds: 8));
      unawaited(response.stream.listen(null, onError: (Object _) {}).cancel());
      return response.statusCode;
    } on Exception {
      return null;
    } finally {
      stop.complete(); // Frees the connection even if the server ignores Range.
    }
  }

  /// Raw text, so the caller can cache it.
  Future<String> categoriesBody() => _get({'action': 'get_vod_categories'});

  Future<String> moviesBody(String? categoryId) => _get({
    'action': 'get_vod_streams',
    'category_id': ?categoryId,
  });

  Future<MovieInfo> movieInfo(int id) async {
    final body = await _get({'action': 'get_vod_info', 'vod_id': '$id'});
    return MovieInfo.fromJson(await Isolate.run(_decoder(body)));
  }

  // Decoding runs off the UI thread because lists can hold 100,000 movies.
  static Future<List<Category>> parseCategories(String body) => Isolate.run(
    () => _items(_decode(body)).map(Category.tryParse).nonNulls.toList());

  static Future<List<Movie>> parseMovies(String body) => Isolate.run(
    () => _items(_decode(body)).indexed
        .map((e) => Movie.tryParse(e.$2, position: e.$1 + 1)).nonNulls.toList());

  static Object? Function() _decoder(String body) => () => _decode(body);

  static Object? _decode(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      throw const XtreamException('The server sent a reply this app cannot read.');
    }
  }

  static Iterable<Object?> _items(Object? json) => switch (json) {
    final List<Object?> list => list,
    final Map<Object?, Object?> map when !map.containsKey('user_info') => map.values,
    _ => throw const XtreamException('The server did not send a list.'),
  };

  Future<String> _get(Map<String, String> parameters) async {
    final uri = login.server.replace(path: '/player_api.php', queryParameters: {
      'username': login.username,
      'password': login.password,
      ...parameters,
    });
    try {
      final request = http.Request('GET', uri)..headers['User-Agent'] = userAgent;
      final response = await _http.send(request).timeout(timeout);
      if (response.statusCode != 200) {
        throw XtreamException('The server answered with error ${response.statusCode}.');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream.timeout(timeout)) {
        bytes.add(chunk);
        if (bytes.length > _maxBytes) {
          throw const XtreamException('The server sent too much data.');
        }
      }
      return utf8.decode(bytes.takeBytes(), allowMalformed: true);
    } on TimeoutException {
      throw const XtreamException('The server took too long to answer.');
    } on http.ClientException {
      throw const XtreamException('Could not reach the server. Check the address and your connection.');
    } on IOException {
      throw const XtreamException('Could not reach the server. Check the address and your connection.');
    }
  }
}
