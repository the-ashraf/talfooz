import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:iptv_player/app.dart';
import 'package:iptv_player/movies/movie_store.dart';
import 'package:iptv_player/movies/movies_page.dart';
import 'package:iptv_player/profiles/profile_store.dart';
import 'package:iptv_player/xtream/models.dart';
import 'package:iptv_player/xtream/xtream_client.dart';

import 'support.dart';

final client = XtreamClient(login, client: MockClient((request) async {
  final q = request.url.queryParameters;
  return http.Response(jsonEncode(switch (q['action']) {
    'get_vod_categories' => [
      {'category_id': '1', 'category_name': 'Drama'},
      {'category_id': '2', 'category_name': 'Comedy'}],
    'get_vod_streams' => [for (var i = 1; i <= 50; i++)
      {'stream_id': i, 'name': 'Folder ${q['category_id'] ?? 'all'} film $i'}],
    'get_vod_info' => {'info': {'plot': 'A quiet story.', 'cast': 'Someone', 'duration_secs': 5400}},
    _ => {'user_info': {'auth': 1}},
  }), 200);
}));

void main() {
  for (final size in [const Size(1280, 720), const Size(1000, 560)]) {
    testWidgets('browse, read, play and resume at ${size.width.toInt()}', (tester) async {
      tester.view..physicalSize = size..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final log = TestLog();
      addTearDown(log.delete);
      final db = memoryDatabase();
      final profiles = ProfileStore(db, PlainProtector(), log.redactor);
      final id = profiles.add('A', login).id;
      late FakeEngine engine;
      // Real time is needed because lists are read on another isolate.
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
          await tester.pump(const Duration(milliseconds: 400));
        }
      }

      await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: MoviesPage(
        client: client, profileId: id, services: Services(database: db, log: log.log,
          redactor: log.redactor, profiles: profiles, createEngine: () => engine = FakeEngine()))));
      await settle();
      expect(find.text('Folder 1 film 1'), findsOneWidget);

      await tester.tap(find.byTooltip('List'));
      await tester.pump();
      expect(db.setting('movie_view'), 'list');

      await tester.enterText(find.byType(TextField), 'film 49');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Folder 1 film 49'), findsOneWidget);
      expect(find.text('Folder 1 film 1'), findsNothing);

      await tester.tap(find.text('Folder 1 film 49'));
      await settle();
      expect(find.text('A quiet story.'), findsOneWidget);
      expect(find.text('1h 30m'), findsOneWidget);

      await tester.tap(find.text('Play'));
      await settle();
      engine.durations.add(const Duration(hours: 1));
      engine.positions.add(const Duration(minutes: 10));
      await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await settle();
      expect(find.text('Movie needs'), findsOneWidget);
      expect(engine.seeks, [const Duration(minutes: 15)]);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle();
      expect(engine.disposed, isTrue);
      expect(find.text('Resume 15:00'), findsOneWidget);
    });
  }

  testWidgets('movies can be removed one by one or all at once', (tester) async {
    tester.view..physicalSize = const Size(1000, 560)..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final log = TestLog();
    addTearDown(log.delete);
    final db = memoryDatabase();
    final profiles = ProfileStore(db, PlainProtector(), log.redactor);
    final id = profiles.add('A', login).id;
    final other = MovieStore(db, profiles.add('B', login).id);
    final store = MovieStore(db, id);
    for (var i = 1; i <= 3; i++) {
      final movie = Movie(id: i, name: 'Saved $i', extension: 'mkv');
      for (final s in [store, other]) {
        s..setFavorite(movie, true)
          ..saveProgress(movie, const Duration(minutes: 5), const Duration(hours: 1));
      }
    }
    await tester.pumpWidget(MaterialApp(home: MoviesPage(client: client, profileId: id,
      services: Services(database: db, log: log.log, redactor: log.redactor,
          profiles: profiles, createEngine: FakeEngine.new))));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();
    }
    expect(find.text('Remove all'), findsNothing); // Not for provider folders.

    for (final folder in ['Continue watching', 'Favorites']) {
      await tester.tap(find.text(folder));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove from $folder').first);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove from $folder'), findsNWidgets(2));
      await tester.tap(find.byTooltip('List'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove from $folder'), findsNWidgets(2));
      await tester.tap(find.byTooltip('Grid'));

      await tester.tap(find.text('Remove all'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove from $folder'), findsNWidgets(2));
      await tester.tap(find.text('Remove all'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove all'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing here yet.'), findsOneWidget);
      if (folder == 'Continue watching') expect(store.favorites(), hasLength(3));
    }
    expect(other.favorites(), hasLength(3)); // Other profiles are untouched.
    expect(other.inProgress(), hasLength(3));
  });
}
