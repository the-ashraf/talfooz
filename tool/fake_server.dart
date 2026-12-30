// A fake Xtream server with made-up movies, for testing without a real login.
// Run: dart run tool/fake_server.dart   Login: http://127.0.0.1:8899 demo / demo
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

const _categories = {
  '1': 'Connection tests',
  '2': 'Action',
  '3': 'Comedy',
  '4': 'Drama',
  '5': 'Huge folder',
};
const _tests = {
  1: 'Works normally',
  2: 'Slow stream',
  3: 'Drops once',
  4: 'Stops sending',
  5: 'Refused by server',
  6: 'Connection limit reached',
  7: 'Has almost no info',
  8: 'Hides its size',
  9: 'Freezes on a skip',
};

final _dev = '${File(Platform.script.toFilePath()).parent.parent.path}/.dev';
final _dropped = <int>{};
var _limitHit = false;

Future<void> main(List<String> args) async {
  final port = args.isEmpty ? 8899 : int.parse(args.first);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  stdout.writeln('Fake IPTV server ready on http://127.0.0.1:$port');
  await for (final request in server) {
    unawaited(_handle(request).catchError((Object _) {}));
  }
}

Future<void> _handle(HttpRequest request) async {
  final parts = request.uri.pathSegments;
  if (request.uri.path == '/player_api.php') return _api(request);
  if (parts.length == 2 && parts.first == 'img') return _image(request);
  if (parts.length == 4 && parts.first == 'movie') return _movie(request);
  request.response.statusCode = 404;
  await request.response.close();
}

Future<void> _api(HttpRequest request) async {
  final q = request.uri.queryParameters;
  final origin = 'http://${request.headers.value('host')}';
  Object body;
  if (q['username'] != 'demo' || q['password'] != 'demo') {
    body = {'user_info': {'auth': 0}};
  } else {
    body = switch (q['action']) {
      'get_vod_categories' => [
        for (final c in _categories.entries)
          {'category_id': c.key, 'category_name': c.value, 'parent_id': 0},
      ],
      'get_vod_streams' => _movies(origin, q['category_id']),
      'get_vod_info' => _info(origin, int.parse(q['vod_id'] ?? '0')),
      _ => {
        'user_info': {
          'auth': 1,
          'status': 'Active',
          'exp_date': '1830297600',
          'active_cons': _limitHit ? '1' : 0,
          'max_connections': '1',
        },
        'server_info': {'url': '127.0.0.1'},
      },
    };
  }
  request.response.headers.contentType = ContentType.json;
  request.response.write(jsonEncode(body));
  await request.response.close();
}

List<Map<String, Object?>> _movies(String origin, String? category) {
  Map<String, Object?> movie(int id, String name, String cat) => {
    'stream_id': id.isEven ? id : '$id', // Real servers mix numbers and text.
    'name': name,
    'stream_icon': '$origin/img/poster${id % 12 + 1}.png',
    'rating': id % 5 == 0 ? '' : (4 + id % 55 / 10).toStringAsFixed(1),
    'added': '${1700000000 + id * 60}',
    'category_id': cat,
    'container_extension': 'mp4',
  };
  final list = [
    if (category == null || category == '1')
      for (final t in _tests.entries) movie(t.key, t.value, '1'),
    for (final c in _categories.entries)
      if (c.key != '1' && (category == null || category == c.key))
        for (var i = 0; i < (c.key == '5' ? 20000 : 150); i++)
          movie(int.parse(c.key) * 100000 + i,
              '${c.value} sample ${i + 1} (${1980 + i % 45})', c.key),
  ];
  return [for (final (i, m) in list.indexed) {'num': i + 1, ...m}];
}

Map<String, Object?> _info(String origin, int id) {
  if (id == 7) return {'info': <Object>[], 'movie_data': <Object>[]};
  return {
    'info': {
      'movie_image': '$origin/img/poster${id % 12 + 1}.png',
      'backdrop_path': ['$origin/img/backdrop${id % 4 + 1}.png'],
      'plot': 'A made-up story used for testing. A lighthouse keeper finds a '
          'map that changes every night, and follows it across the bay to '
          'learn who has been drawing it.',
      'cast': 'Sample Person, Example Actor, Test Performer',
      'director': 'Demo Director',
      'genre': 'Adventure, Mystery',
      'releasedate': '${1980 + id % 45}-06-01',
      'duration_secs': 360,
      'rating': '7.4',
    },
    'movie_data': {'stream_id': id, 'container_extension': 'mp4'},
  };
}

Future<void> _image(HttpRequest request) async {
  final name = request.uri.pathSegments.last;
  final file = File('$_dev/$name');
  if (!RegExp(r'^[a-z]+\d+\.png$').hasMatch(name) || !file.existsSync()) {
    request.response.statusCode = 404;
  } else {
    request.response.headers.contentType = ContentType('image', 'png');
    await request.response.addStream(file.openRead());
  }
  await request.response.close();
}

Future<void> _movie(HttpRequest request) async {
  final parts = request.uri.pathSegments;
  final response = request.response;
  final id = int.tryParse(parts[3].split('.').first) ?? 0;
  if (parts[1] != 'demo' || parts[2] != 'demo' || id == 5 || id == 6) {
    if (id == 6) _limitHit = true;
    response.statusCode = 403;
    return response.close();
  }
  _limitHit = false;
  final file = File('$_dev/movie.mp4');
  final size = await file.length();
  final range = RegExp(r'bytes=(\d+)-(\d*)')
      .firstMatch(request.headers.value('range') ?? '');
  final start = int.parse(range?.group(1) ?? '0');
  final endText = range?.group(2) ?? '';
  final end = endText.isEmpty ? size : min(size, int.parse(endText) + 1);
  if (start >= size) {
    response.statusCode = 416;
    return response.close();
  }
  if (id == 9 && start > size ~/ 10 && start < size * 9 ~/ 10 && _dropped.add(id)) {
    await Future<void>.delayed(const Duration(minutes: 10));
  }
  response
    ..statusCode = range == null ? 200 : 206
    ..bufferOutput = false
    ..contentLength = end - start
    ..headers.contentType = ContentType('video', 'mp4')
    ..headers.set('accept-ranges', 'bytes');
  if (range != null) {
    response.headers.set('content-range', 'bytes $start-${end - 1}/$size');
  }
  if (id == 8) {
    // The player cannot tell where this one ends, and may ask past the end.
    response
      ..contentLength = -1
      ..persistentConnection = false
      ..headers.chunkedTransferEncoding = false
      ..headers.set('content-range', 'bytes $start-${end - 1}/*');
  }
  final trouble = size * 15 ~/ 100; // Where the dropped and stalled tests act.
  final input = await file.open();
  try {
    await input.setPosition(start);
    var at = start;
    while (at < end) {
      if (id == 4 && at < size ~/ 2 && at >= trouble) {
        await response.flush();
        await Future<void>.delayed(const Duration(minutes: 10));
      }
      if (id == 3 && at < size ~/ 2 && at >= trouble && _dropped.add(id)) {
        (await response.detachSocket(writeHeaders: false)).destroy();
        return;
      }
      final chunk = await input.read(min(16384, end - at));
      response.add(chunk);
      await response.flush();
      at += chunk.length;
      if (id == 2) {
        // About a third of the speed the movie needs (it runs 360 seconds).
        final perSecond = size / 360 / 3;
        await Future<void>.delayed(Duration(
            milliseconds: (chunk.length / perSecond * 1000).round()));
      }
    }
    await response.close();
  } finally {
    await input.close();
  }
}
