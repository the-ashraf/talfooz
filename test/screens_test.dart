import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:talfooz/app.dart';
import 'package:talfooz/movies/movie_store.dart';
import 'package:talfooz/movies/movies_page.dart';
import 'package:talfooz/profiles/profile_store.dart';
import 'package:talfooz/xtream/models.dart';
import 'package:talfooz/xtream/xtream_client.dart';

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

/// Lists load on another isolate, which needs real time, so wait until no spinner is left.
Future<void> loaded(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 200 && tester.any(find.byType(CircularProgressIndicator)); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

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
      // In the grid, and in the side panel because it is the first movie.
      expect(find.text('Folder 1 film 1'), findsNWidgets(2));
      expect(find.text('A quiet story.'), findsOneWidget);

      await tester.tap(find.byTooltip('List'));
      await tester.pump();
      expect(db.setting('movie_view'), 'list');

      await tester.enterText(find.byType(TextField), 'film 49');
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Folder 1 film 49'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Folder 1 film 1'), findsNothing);

      final row = find.widgetWithText(ListTile, 'Folder 1 film 49');
      for (var i = 0; i < 3; i++) {
        await tester.tap(row);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await settle();
      await tester.tap(row);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(log.named('movie_opened').map((e) => e['id']), [1, 49]);
      expect(find.text('A quiet story.'), findsOneWidget);
      expect(find.text('1h 30m'), findsOneWidget);

      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      await tester.tap(find.byTooltip('Copy name'));
      await tester.pump();
      expect(copied, 'Folder 1 film 49');
      expect(find.text('Name copied.'), findsOneWidget);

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

      // The right edge shows the whole folder, even after a search.
      Finder inList(int i) => find.widgetWithText(ListTile, 'Folder 1 film $i');
      expect(inList(49), findsNothing);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: size.center(Offset.zero));
      final center = size.center(Offset.zero);
      Future<void> wheel(Offset at, double by) => tester.sendEventToBinding(
          PointerScrollEvent(position: at, scrollDelta: Offset(0, by)));
      await wheel(center, 200);
      expect(engine.volumes.last, 90);
      await wheel(center, -100);
      expect(engine.volumes.last, 95);
      await wheel(center, -1000);
      expect(engine.volumes.last, 100);

      await mouse.moveTo(Offset(size.width - 2, size.height / 2));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<ListTile>(inList(49)).selected, isTrue);
      expect(find.descendant(of: inList(49), matching: find.text('49')), findsOneWidget);
      expect(tester.widget<ListTile>(inList(48)).selected, isFalse);
      await wheel(Offset(size.width - 100, size.height / 2), 20);
      expect(engine.volumes.last, 100); // Over the list, the wheel scrolls the list.
      await tester.tap(inList(48));
      await settle();
      expect(tester.widget<ListTile>(inList(48)).selected, isTrue);
      expect(engine.opens, [Duration.zero, Duration.zero]);
      expect(engine.stops, 1);
      await mouse.moveTo(size.center(Offset.zero));
      await tester.pump();
      expect(inList(48), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle();
      expect(engine.disposed, isTrue);
      expect(find.text('Resume 15:00'), findsOneWidget);
    });
  }

  testWidgets('resizing the window keeps the place in the grid', (tester) async {
    const small = Size(1000, 560), large = Size(1920, 1040);
    tester.view..physicalSize = small..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final log = TestLog();
    addTearDown(log.delete);
    final db = memoryDatabase();
    final profiles = ProfileStore(db, PlainProtector(), log.redactor);
    final many = XtreamClient(login, client: MockClient((request) async =>
      http.Response(jsonEncode(switch (request.url.queryParameters['action']) {
        'get_vod_categories' => [{'category_id': '1', 'category_name': 'Drama'}],
        'get_vod_streams' => [for (var i = 1; i <= 1000; i++) {'stream_id': i, 'name': 'Film $i'}],
        _ => {'info': {'plot': 'A quiet story.'}},
      }), 200)));
    await tester.pumpWidget(MaterialApp(home: MoviesPage(client: many,
      profileId: profiles.add('A', login).id, services: Services(database: db, log: log.log,
          redactor: log.redactor, profiles: profiles, createEngine: FakeEngine.new))));
    await loaded(tester);

    final grid = find.byType(GridView);
    Finder card(int i) => find.descendant(of: grid, matching: find.text('Film $i'));
    Future<void> resize(Size size) async {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    ScrollController scroll() => tester.widget<GridView>(grid).controller!;

    // The first movie is selected but scrolled away: the visible movies stay.
    await tester.scrollUntilVisible(card(500), 1000,
        scrollable: find.descendant(of: grid, matching: find.byType(Scrollable)));
    await tester.pumpAndSettle();
    final row = scroll().offset ~/ 278;
    final columns = (tester.widget<GridView>(grid).gridDelegate
        as SliverGridDelegateWithFixedCrossAxisCount).crossAxisCount;
    await resize(large);
    expect(card(row * columns + 1).hitTestable(), findsOneWidget);
    await resize(small);

    await tester.scrollUntilVisible(card(500), 100,
        scrollable: find.descendant(of: grid, matching: find.byType(Scrollable)));
    await tester.ensureVisible(card(500));
    await tester.pumpAndSettle();
    await tester.tap(card(500));
    await loaded(tester);
    final before = scroll().offset;
    await resize(large);
    expect(card(500).hitTestable(), findsOneWidget);
    await resize(small);
    expect(card(500).hitTestable(), findsOneWidget);
    expect(scroll().offset, closeTo(before, 268));

    // At the end of the list, and through a slow drag of the window edge.
    scroll().jumpTo(scroll().position.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.tap(card(1000));
    await loaded(tester);
    for (var width = 1000.0; width <= 1900; width += 90) {
      await resize(Size(width, 700));
      expect(card(1000).hitTestable(), findsOneWidget);
    }
    await resize(small);
    expect(card(1000).hitTestable(), findsOneWidget);
  });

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
    await loaded(tester);
    expect(find.byTooltip('Remove all'), findsNothing); // Not for provider folders.

    for (final folder in ['Continue watching', 'Favorites']) {
      await tester.tap(find.text(folder));
      await loaded(tester);
      await tester.tap(find.byTooltip('Remove from $folder').first);
      await loaded(tester);
      expect(find.byTooltip('Remove from $folder'), findsNWidgets(2));
      await tester.tap(find.byTooltip('List'));
      await loaded(tester);
      expect(find.byTooltip('Remove from $folder'), findsNWidgets(2));
      await tester.tap(find.byTooltip('Grid'));

      await tester.tap(find.byTooltip('Remove all'));
      await loaded(tester);
      await tester.tap(find.text('Cancel'));
      await loaded(tester);
      expect(find.byTooltip('Remove from $folder'), findsNWidgets(2));
      await tester.tap(find.byTooltip('Remove all'));
      await loaded(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Remove all'));
      await loaded(tester);
      expect(find.text('Nothing here yet.'), findsOneWidget);
      if (folder == 'Continue watching') expect(store.favorites(), hasLength(3));
    }
    expect(other.favorites(), hasLength(3)); // Other profiles are untouched.
    expect(other.inProgress(), hasLength(3));
  });
}
