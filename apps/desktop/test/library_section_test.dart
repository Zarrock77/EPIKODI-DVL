import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/device_settings.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/focus_style.dart';
import 'package:salon_desktop/library_section.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/player_link.dart';
import 'package:salon_desktop/player_page.dart';
import 'package:salon_desktop/poster_grid.dart' show Poster;
import 'package:salon_desktop/theme.dart';

import 'fake_client.dart';
import 'semantics_check.dart';

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Starts the app on the TV canvas and opens [section] from the menu.
Future<void> openLibrary(
  WidgetTester tester,
  FakeClient client, {
  ShellSection section = ShellSection.movies,
  PlayerBuilder? playerBuilder,
  List<String>? spoken,
  bool settle = true,
}) async {
  await pumpApp(
    tester,
    SalonApp(
      client: client,
      playerBuilder: playerBuilder,
      speak: spoken == null ? null : (text) async => spoken.add(text),
      settings: DeviceSettings(speech: spoken != null),
    ),
  );
  await backToMenu(tester);
  for (var i = 0; i < section.index; i++) {
    await press(tester, LogicalKeyboardKey.arrowDown);
  }
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  if (settle) await tester.pumpAndSettle();
}

/// The index of the focused poster, or the debug label of the focused node when it is not one.
Object? focused() {
  final label = FocusManager.instance.primaryFocus?.debugLabel ?? '';
  return label.startsWith('Poster ')
      ? int.parse(label.substring('Poster '.length))
      : label;
}

Future<void> pressTimes(
  WidgetTester tester,
  LogicalKeyboardKey key,
  int times,
) async {
  for (var i = 0; i < times; i++) {
    await press(tester, key);
  }
}

void main() {
  testWidgets(
    'the movies are posters with their title, focused from the first one, each with a spoken label',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await openLibrary(tester, libraryClient());

      expect(find.text('Big Buck Bunny'), findsOneWidget);
      expect(find.text('Spring'), findsOneWidget);
      expect(focused(), 0);
      expect(
        tester.getSemantics(
          find.bySemanticsLabel('Big Buck Bunny, 2008, 1 of 2'),
        ),
        isSemantics(
          isButton: true,
          isEnabled: true,
          hasEnabledState: true,
          isFocusable: true,
          isFocused: true,
        ),
      );
      // No year: the title and the position only.
      expect(find.bySemanticsLabel('Spring, 2 of 2'), findsOneWidget);
      expectReadableFocus(tester);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'the arrows move cell by cell, and Down from the row above an incomplete last row goes to the last item',
    (tester) async {
      // Seven posters per row on the canvas: 0 to 6, then 7 to 9.
      await openLibrary(
        tester,
        FakeClient(
          known: [const Source('s1', 'http://nas/m')],
          movieItems: manyMovies(10),
        ),
      );

      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focused(), 0); // nothing above: the focus stays
      await pressTimes(tester, LogicalKeyboardKey.arrowRight, 6);
      expect(focused(), 6);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(), 6); // the end of the row
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(), 9); // nothing under 6: the last item
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(), 9);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focused(), 2);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(), 9);
      await pressTimes(tester, LogicalKeyboardKey.arrowLeft, 2);
      expect(focused(), 7);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(
        focused(),
        'Menu: Movies',
      ); // the first column hands over to the menu
    },
    variant: windows,
  );

  testWidgets(
    'the next page is asked as the user moves down, and the focused poster stays fully in view',
    (tester) async {
      final client = FakeClient(
        known: [const Source('s1', 'http://nas/m')],
        movieItems: manyMovies(120),
      );
      await openLibrary(tester, client);
      expect(client.gridPages, [(0, 50)]);

      final grid = tester.getRect(find.byType(Scrollable).last);
      for (var row = 1; row <= 8; row++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(focused(), row * 7);
        final cell = tester.getRect(
          find.ancestor(
            of: find.text('Movie ${row * 7 + 1}'),
            matching: find.byType(FocusRing),
          ),
        );
        final ring = cell.inflate(
          ThemeCatalog.shipped.defaultTheme.focus.extent,
        );
        expect(
          ring.top >= grid.top && ring.bottom <= grid.bottom,
          isTrue,
          reason: 'row $row: ring $ring, grid $grid',
        );
      }
      // Poster 57 is on the second page: it was asked before the focus got there.
      expect(client.gridPages, [(0, 50), (50, 50)]);
      expect(find.bySemanticsLabel('Movie 57, 57 of 120'), findsOneWidget);
    },
    variant: windows,
  );

  testWidgets(
    'a key held down moves one row per press, even when the presses come faster than the frames',
    (tester) async {
      await openLibrary(
        tester,
        FakeClient(
          known: [const Source('s1', 'http://nas/m')],
          movieItems: manyMovies(120),
        ),
      );

      // No frame between the presses: the rows below the third one are not built yet when their
      // press comes, so their focus lands a frame later.
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      }
      await tester.pumpAndSettle();

      expect(focused(), 5 * 7);
      expect(find.text('Movie 36'), findsOneWidget);
    },
    variant: windows,
  );

  testWidgets(
    'a key held down crosses the grid one row per press, down and back up',
    (tester) async {
      // 300 movies: 43 rows of 7. The scroll animation lags behind a held key, so the posters it
      // reaches are often not built yet, and on the way back they were built and dropped before.
      await openLibrary(
        tester,
        FakeClient(
          known: [const Source('s1', 'http://nas/m')],
          movieItems: manyMovies(300),
        ),
      );
      Future<int> hold(LogicalKeyboardKey key, int lastIndex) async {
        var presses = 0;
        while (focused() != lastIndex && presses < 100) {
          await tester.sendKeyEvent(key);
          presses++;
          await tester.pump(
            const Duration(milliseconds: 33),
          ); // Windows repeats 30 times a second
        }
        await tester.pumpAndSettle();
        return presses;
      }

      expect(await hold(LogicalKeyboardKey.arrowDown, 42 * 7), 42);
      expect(await hold(LogicalKeyboardKey.arrowUp, 0), 42);
      expect(await hold(LogicalKeyboardKey.arrowDown, 42 * 7), 42);
    },
    variant: windows,
  );

  testWidgets(
    'a page that failed says so, and is asked again when one of its posters gets the focus',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final client = _FailsOnce(
        known: [const Source('s1', 'http://nas/m')],
        movieItems: manyMovies(120),
      );
      await openLibrary(tester, client);
      // Row 7 holds 49 (first page) and 50 to 55 (second page, asked while row 6 had the focus).
      await pressTimes(tester, LogicalKeyboardKey.arrowDown, 7);
      expect(focused(), 49);
      expect(find.bySemanticsLabel('Not loaded, 51 of 120'), findsOneWidget);
      expect(find.text('Not loaded'), findsWidgets); // written, not only spoken
      expectReadableFocus(tester);
      expect(client.asked.where((page) => page.$1 == 50), hasLength(1));

      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(), 50);
      expect(find.bySemanticsLabel('Movie 51, 51 of 120'), findsOneWidget);
      expect(find.text('Not loaded'), findsNothing);
      expect(client.asked.where((page) => page.$1 == 50), hasLength(2));
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'the last focused poster is focused again when the user comes back',
    (tester) async {
      await openLibrary(
        tester,
        FakeClient(
          known: [const Source('s1', 'http://nas/m')],
          movieItems: manyMovies(20),
          seriesItems: [demoShow],
        ),
      );
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(), 8);

      await press(tester, LogicalKeyboardKey.escape); // to the menu
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.enter); // Series
      await press(tester, LogicalKeyboardKey.escape);
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.enter); // Movies again

      expect(focused(), 8);
    },
    variant: windows,
  );

  testWidgets(
    'while the first page loads, skeletons and a sentence say so, then the posters come',
    (tester) async {
      final client = SlowClient();
      await openLibrary(tester, client, settle: false);
      await tester.pump();

      expect(find.text('Loading the movies…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      client.answer();
      await tester.pumpAndSettle();
      expect(find.text('Big Buck Bunny'), findsOneWidget);
      expect(find.text('Loading the movies…'), findsNothing);
    },
    variant: windows,
  );

  testWidgets(
    'while the sources are indexed, the files found so far are written, then the posters come',
    (tester) async {
      final client = FakeClient(known: [const Source('s1', 'http://nas/m')])
        ..progress = [
          const IndexProgress('running', found: 3),
          const IndexProgress('running', found: 5),
          const IndexProgress('done', found: 6),
        ];
      await openLibrary(tester, client);
      expect(
        find.text('Indexing the sources: 3 files found so far…'),
        findsOneWidget,
      );

      await tester.pump(const Duration(seconds: 1));
      expect(
        find.text('Indexing the sources: 5 files found so far…'),
        findsOneWidget,
      );

      client.movieItems = [
        bunny,
      ]; // the index is over: the catalogue holds its items
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Big Buck Bunny'), findsOneWidget);
    },
    variant: windows,
  );

  testWidgets(
    'an empty library offers to add a source, focused, and the posters come once it is added',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final client = FakeClient();
      await openLibrary(tester, client);

      expect(find.text('The library is empty'), findsOneWidget);
      final add = find.text('Add a source');
      expect(Focus.of(tester.element(add)).hasFocus, isTrue);
      expectReadableFocus(tester);

      await press(tester, LogicalKeyboardKey.enter);
      await tester.tap(find.text('A network share (WebDAV)'));
      await tester.pumpAndSettle();
      expect(find.text('Add a network share'), findsOneWidget);
      client.movieItems = [spring];
      await tester.tap(find.text('Add the share'));
      await tester.pumpAndSettle();

      expect(client.added, ['http://127.0.0.1:8080/media']);
      expect(client.addedAs.single.$1, 'webdav');
      expect(find.text('Spring'), findsOneWidget);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets('sources that hold no movie say so', (tester) async {
    await openLibrary(
      tester,
      FakeClient(
        known: [const Source('s1', 'http://nas/m')],
        seriesItems: [demoShow],
      ),
    );

    expect(find.text('No movies yet'), findsOneWidget);
    expect(find.text('Add a source'), findsOneWidget);
  }, variant: windows);

  testWidgets(
    'an unreachable daemon is an alert that says what to do, and Retry works',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final client = FakeClient(unreachable: true);
      await openLibrary(tester, client);

      expect(find.text('The library cannot be shown'), findsOneWidget);
      expect(
        find.textContaining('Cannot reach the daemon at http://test.'),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(find.text('The library cannot be shown')),
        isSemantics(isLiveRegion: true),
      );
      expect(Focus.of(tester.element(find.text('Retry'))).hasFocus, isTrue);
      expectReadableFocus(tester);

      client
        ..unreachable = false
        ..known = [const Source('s1', 'http://nas/m')]
        ..movieItems = [bunny];
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Big Buck Bunny'), findsOneWidget);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'Enter on a movie opens its page, whose Play plays its file and tells the daemon which library media plays',
    (tester) async {
      final played = <(NowPlaying, String)>[];
      await openLibrary(
        tester,
        libraryClient(),
        playerBuilder: (media, url, _) {
          played.add((media, url));
          return const Text('player');
        },
      );

      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Play'), findsOneWidget);
      expect(played, isEmpty);
      await press(tester, LogicalKeyboardKey.enter);

      expect(find.text('player'), findsOneWidget);
      final (media, url) = played.single;
      expect(
        (media.title, media.kind, media.mediaId),
        ('Spring', 'movie', '12'),
      );
      expect(url, spring.streamUrl);
    },
    variant: windows,
  );

  testWidgets(
    'the built-in speech synthesis reads each poster that gets the focus',
    (tester) async {
      final spoken = <String>[];
      await openLibrary(tester, libraryClient(), spoken: spoken);
      // The section is named on the way in.
      expect(spoken.last, 'Movies. Big Buck Bunny, 2008, 1 of 2, button');

      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(spoken.last, 'Spring, 2 of 2, button');
    },
    variant: windows,
  );

  testWidgets('the Series section is a grid of the series', (tester) async {
    final semantics = tester.ensureSemantics();
    await openLibrary(tester, libraryClient(), section: ShellSection.series);

    expect(find.text('Demo Show'), findsOneWidget);
    expect(focused(), 0);
    expect(find.bySemanticsLabel('Demo Show, 2019, 1 of 1'), findsOneWidget);
    semantics.dispose();
  }, variant: windows);

  testWidgets(
    'the focused poster grows with its ring, at once when animations are off',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await openLibrary(tester, libraryClient());

      final scales = tester
          .widgetList<AnimatedScale>(
            find.ancestor(
              of: find.text('Big Buck Bunny'),
              matching: find.byType(AnimatedScale),
            ),
          )
          .toList();
      expect(scales.single.scale, 1.05);
      expect(scales.single.duration, Duration.zero);
      expect(
        tester
            .widget<FocusRing>(
              find.ancestor(
                of: find.text('Big Buck Bunny'),
                matching: find.byType(FocusRing),
              ),
            )
            .focused,
        isTrue,
      );
    },
    variant: windows,
  );

  testWidgets(
    'a read of the library that ends after a newer one does not replace it',
    (tester) async {
      final client = _Gated(
        known: [const Source('s1', 'http://nas/m')],
        movieItems: [bunny],
      )..moviesGate = Completer<void>();
      final changed = SourcesChanged();
      await tester.pumpWidget(section(client, changed));
      await tester.pump();
      expect(find.text('Loading the movies…'), findsOneWidget);

      final older = client.moviesGate!;
      client
        ..moviesGate = null
        ..movieItems = [spring];
      changed.notify();
      await tester.pumpAndSettle();
      expect(find.text('Spring'), findsOneWidget);

      older.complete();
      await tester.pumpAndSettle();
      expect(find.text('Spring'), findsOneWidget);
      expect(find.text('Big Buck Bunny'), findsNothing);
    },
    variant: windows,
  );

  testWidgets(
    'the library is read again when the information of a source has been fetched: the posters come',
    (tester) async {
      const fetching = IndexProgress(
        'done',
        found: 1,
        enrichment: Enrichment('running'),
      );
      final client = _Gated(
        known: [const Source('s1', 'http://nas/m')],
        movieItems: [spring],
      )..progress = [fetching];
      final changed = SourcesChanged();
      addTearDown(changed.dispose);
      await tester.pumpWidget(section(client, changed));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(client.gridPages, hasLength(1)); // nothing new to read yet

      client.progress = [
        const IndexProgress('done', enrichment: Enrichment('done')),
      ];
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(client.gridPages, hasLength(2));

      client.progressCalls = 0;
      await tester.pump(const Duration(seconds: 2));
      expect(client.progressCalls, 0); // and no more polling
    },
    variant: windows,
  );

  testWidgets(
    'a check of the index that a newer read replaced does not start a second poll',
    (tester) async {
      final client = _Gated(known: [const Source('s1', 'http://nas/m')])
        ..progress = [const IndexProgress('running', found: 3)];
      final changed = SourcesChanged();
      await tester.pumpWidget(section(client, changed));
      await tester.pump();
      expect(
        find.text('Indexing the sources: 3 files found so far…'),
        findsOneWidget,
      );

      client.progressGate = Completer<void>();
      await tester.pump(
        const Duration(seconds: 1),
      ); // a check starts, and waits
      final check = client.progressGate!;
      client.progressGate = null;
      changed.notify(); // a new read, which polls again in a second
      await tester.pump();
      check.complete(); // the replaced check ends
      await tester.pump();

      client.progressCalls = 0;
      await tester.pump(const Duration(seconds: 1));
      expect(client.progressCalls, 1);
      await tester.pumpWidget(const SizedBox()); // stops the poll
    },
    variant: windows,
  );

  testWidgets(
    'the TMDB notice shows under the grid once a page carries TMDB data, at the first page or later',
    (tester) async {
      CatalogueItem withPoster(CatalogueItem item) => CatalogueItem(
        id: item.id,
        title: item.title,
        mediaId: item.mediaId,
        streamUrl: item.streamUrl,
        poster: 'http://daemon/images/${item.id}?size=thumb',
      );
      final movies = manyMovies(80);
      final client = FakeClient(
        known: [const Source('s1', 'http://nas/m')],
        // Only the last one, on the second page, was found on TMDB.
        movieItems: [...movies.take(79), withPoster(movies.last)],
      );
      await openLibrary(tester, client);
      expect(find.text(tmdbNotice), findsNothing);

      await pressTimes(tester, LogicalKeyboardKey.arrowDown, 8);
      expect(find.text(tmdbNotice), findsOneWidget);
      // In view, without a scroll to the end of the grid.
      expect(
        tester.getRect(find.text(tmdbNotice)).bottom,
        lessThanOrEqualTo(1080),
      );

      client.movieItems = [withPoster(bunny)];
      tester
          .widget<LibrarySection>(
            find.byWidgetPredicate(
              (w) => w is LibrarySection && w.kind == LibraryKind.movies,
            ),
          )
          .onSourcesChanged();
      await tester.pumpAndSettle();
      expect(find.text(tmdbNotice), findsOneWidget);
      expect(
        tester.widget<Poster>(find.widgetWithText(Poster, bunny.title)),
        isA<Poster>()
            .having(
              (p) => p.image,
              'image',
              'http://daemon/images/1?size=thumb',
            )
            .having((p) => p.headers, 'headers', client.authHeaders),
      );
    },
    variant: windows,
  );
}

/// The Movies section alone, read again when [changed] notifies.
Widget section(FakeClient client, SourcesChanged changed) => MaterialApp(
  theme: ThemeCatalog.shipped.defaultTheme.data,
  home: Scaffold(
    body: LibrarySection(
      client: client,
      kind: LibraryKind.movies,
      sourcesChanged: changed,
      onSourcesChanged: () {},
    ),
  ),
);

/// The second page fails once, then answers.
class _FailsOnce extends FakeClient {
  _FailsOnce({super.known, super.movieItems});

  var _failed = false;

  @override
  Future<CataloguePage> movies({
    required int offset,
    required int limit,
    bool newestFirst = false,
  }) async {
    if (offset == 50 && !newestFirst && !_failed) {
      _failed = true;
      asked.add((offset, limit));
      throw DaemonException('the daemon is busy');
    }
    return super.movies(offset: offset, limit: limit, newestFirst: newestFirst);
  }
}

/// Holds the answers of `movies` and `indexProgress` while a gate is set, and counts the second.
class _Gated extends FakeClient {
  _Gated({super.known, super.movieItems});

  Completer<void>? moviesGate, progressGate;
  var progressCalls = 0;

  @override
  Future<CataloguePage> movies({
    required int offset,
    required int limit,
    bool newestFirst = false,
  }) async {
    final gate = moviesGate;
    // Read now: the answer is the library as it was when it was asked.
    final page = await super.movies(
      offset: offset,
      limit: limit,
      newestFirst: newestFirst,
    );
    if (gate != null) await gate.future;
    return page;
  }

  @override
  Future<IndexProgress> indexProgress(String sourceId) async {
    progressCalls++;
    final gate = progressGate;
    if (gate != null) await gate.future;
    return super.indexProgress(sourceId);
  }
}
