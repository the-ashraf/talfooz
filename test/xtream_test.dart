import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:talfooz/movies/movie_store.dart';
import 'package:talfooz/movies/movies_controller.dart';
import 'package:talfooz/profiles/profile_store.dart';
import 'package:talfooz/core/redactor.dart';
import 'package:talfooz/xtream/models.dart';
import 'package:talfooz/xtream/xtream_client.dart';

import 'support.dart';

XtreamClient answering(Object body, {int status = 200}) => XtreamClient(login,
    client: MockClient((_) async => http.Response(body is String ? body : jsonEncode(body), status)));

void main() {
  test('server addresses are cleaned up', () {
    expect('${XtreamLogin.parseServer('tv.test:8080')}', 'http://tv.test:8080');
    expect('${XtreamLogin.parseServer(' https://tv.test/get.php?username=a ')}', 'https://tv.test');
    expect(XtreamLogin.parseServer('file:///c:/x'), isNull);
    expect(XtreamLogin.parseServer(''), isNull);
  });

  test('stream addresses encode special characters', () {
    final movie = Movie(id: 5, name: 'x', extension: 'mkv');
    expect('${XtreamClient(login).movieUrl(movie)}',
        'http://tv.test:8080/movie/alice99/p@ss%2Fword/5.mkv');
  });

  test('messy movie lists are accepted', () async {
    final movies = await XtreamClient.parseMovies(jsonEncode([
      {'stream_id': '7', 'name': 'A', 'rating': '7.5', 'container_extension': 'mkv',
        'stream_icon': 'http://x.test/a.png'},
      {'stream_id': 8, 'name': null, 'rating': '', 'container_extension': '../../x',
        'stream_icon': 'file:///c:/secret.png', 'added': null},
      {'name': 'no id'}, 'junk', null,
    ]));
    expect(movies.map((m) => m.id), [7, 8]);
    expect(movies[0].rating, 7.5);
    expect(movies[1].extension, 'mp4');
    expect(movies[1].poster, isNull);
    expect(movies[1].name, 'Untitled');
  });

  test('movies keep their original number when sorted, searched and saved', () async {
    final db = memoryDatabase();
    final store = MovieStore(db, ProfileStore(db, PlainProtector(), Redactor()).add('A', login).id);
    final log = TestLog();
    final movies = MoviesController(answering([
      {'num': 7, 'stream_id': 1, 'name': 'Zed'}, {'stream_id': 2, 'name': 'Abc'}]),
      store, log.log, db);
    List<String> titles() => movies.movies.map((m) => '${m.number}. ${m.name}').toList();
    await movies.openFolder(const Category('1', 'Drama'));
    expect(titles(), ['7. Zed', '2. Abc']); // No number sent: its place in the list.
    movies.sortBy(MovieSort.name);
    expect(titles(), ['2. Abc', '7. Zed']);
    movies.sortBy(MovieSort.server);
    expect(titles(), ['7. Zed', '2. Abc']);
    movies.search('7');
    expect(titles(), ['7. Zed']);
    store.setFavorite(movies.movies.single, true);
    expect(store.favorites().single.number, 7);
    movies.dispose();
    log.delete();
  });

  test('a list sent as an object still works', () async {
    final body = jsonEncode({'1': {'category_id': 3, 'category_name': 'Drama'}});
    expect((await XtreamClient.parseCategories(body)).single.id, '3');
  });

  test('missing movie details do not fail', () async {
    expect((await answering({'info': <Object>[]}).movieInfo(1)).isThin, isTrue);
    expect((await answering(<Object>[]).movieInfo(1)).isThin, isTrue);
    final info = await answering({'info': {'backdrop_path': ['http://x.test/b.jpg'],
      'duration_secs': '5400', 'plot': 'P'}}).movieInfo(1);
    expect(info.backdrop, 'http://x.test/b.jpg');
    expect(info.runtime, const Duration(minutes: 90));
  });

  test('login results and failures are clear', () async {
    final ok = await answering({'user_info': {'auth': '1', 'status': 'Active',
      'active_cons': '1', 'max_connections': '1', 'exp_date': null}}).account();
    expect(ok.atLimit, isTrue);
    expect(ok.expires, isNull);
    for (final client in [answering({'user_info': {'auth': 0}}),
        answering('<html>'), answering('', status: 502)]) {
      await expectLater(client.account(), throwsA(isA<XtreamException>()
          .having((e) => e.message, 'message', isNot(contains('alice99')))));
    }
  });

  test('resume points and favorites', () {
    final db = memoryDatabase();
    final profile = ProfileStore(db, PlainProtector(), Redactor()).add('A', login);
    final store = MovieStore(db, profile.id);
    final movie = Movie(id: 5, name: 'Film', extension: 'mkv');
    const hour = Duration(hours: 1);
    store.saveProgress(movie, const Duration(seconds: 5), hour);
    expect(store.progress(5), isNull);
    store.saveProgress(movie, const Duration(minutes: 30), hour);
    expect(store.progress(5)!.fraction, 0.5);
    expect(store.inProgress().single.extension, 'mkv');
    store.saveProgress(movie, const Duration(minutes: 59), hour);
    expect(store.progress(5), isNull);
    store.setFavorite(movie, true);
    expect(store.favorites().single.name, 'Film');
    store.setFavorite(movie, false);
    expect(store.isFavorite(5), isFalse);
  });
}
