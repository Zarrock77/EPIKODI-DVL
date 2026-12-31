import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/device_settings.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/components.dart' show DvlButton;
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/home_section.dart';
import 'package:salon_desktop/library_section.dart' show SourcesChanged;
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/player_link.dart' show PlayCommand;
import 'package:salon_desktop/player_page.dart';
import 'package:salon_desktop/subtitle_style.dart';
import 'package:salon_desktop/poster_grid.dart' show Poster;
import 'package:salon_desktop/theme.dart';

import 'fake_client.dart';
import 'semantics_check.dart';
import 'theme_test.dart' show veillee;

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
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

/// Starts the app on the TV canvas and chooses the active profile: the shell opens on Home.
Future<void> openHome(
  WidgetTester tester,
  FakeClient client, {
  PlayerBuilder? playerBuilder,
  List<String>? spoken,
}) => pumpApp(
  tester,
  SalonApp(
    client: client,
    playerBuilder: playerBuilder,
    speak: spoken == null ? null : (text) async => spoken.add(text),
    settings: DeviceSettings(speech: spoken != null),
  ),
);

/// The debug label of the focused node: `<row>: poster <index>` for a poster of the home screen.
String? focusedLabel() => FocusManager.instance.primaryFocus?.debugLabel;

/// Whether the focused node is the one of the button that shows [text].
bool focusedOn(WidgetTester tester, String text) {
  final focus = FocusManager.instance.primaryFocus?.context;
  final target = find.widgetWithText(FocusableActionDetector, text);
  if (focus == null || target.evaluate().isEmpty) return false;
  final button = tester.element(target);
  var inside = focus == button;
  focus.visitAncestorElements((element) {
    inside = inside || element == button;
    return !inside;
  });
  return inside;
}

/// The title of the row [row] of the home screen (the menu has entries of the same names).
Finder rowTitle(String row) =>
    find.descendant(of: find.byType(HomeSection), matching: find.text(row));

/// The count written next to the title of [row], or null when it has none.
String? countOf(WidgetTester tester, String row) {
  final count = find.descendant(
    of: find.ancestor(of: rowTitle(row), matching: find.byType(Row)).first,
    matching: find.textContaining(RegExp(r'^\d+ items?$')),
  );
  return count.evaluate().isEmpty ? null : tester.widget<Text>(count).data;
}

/// An episode stopped at 30 min out of 2 h 2 min, and a movie at 2 min out of 11 min.
const pilot = ResumeEntry(
  title: 'Demo Show',
  year: 2019,
  season: 1,
  episode: 1,
  episodeTitle: 'Pilot',
  mediaId: 201,
  streamUrl: 'http://daemon/sources/1/stream?path=/Series/Demo/1.mkv',
  resumeAt: Duration(minutes: 30),
  duration: Duration(hours: 2, minutes: 2),
);
const springResume = ResumeEntry(
  title: 'Spring',
  mediaId: 12,
  streamUrl: 'http://daemon/sources/1/stream?path=/Films/Spring.mp4',
  resumeAt: Duration(minutes: 2),
  duration: Duration(minutes: 11),
);

/// [item], added to the library at [at].
CatalogueItem added(CatalogueItem item, DateTime at) => CatalogueItem(
  id: item.id,
  title: item.title,
  year: item.year,
  mediaId: item.mediaId,
  streamUrl: item.streamUrl,
  addedAt: at,
  progress: item.progress,
);

/// Two media to continue; Spring added last, then Demo Show, then Big Buck Bunny.
FakeClient homeClient() => libraryClient()
  ..movieItems = [
    added(bunny, DateTime.utc(2026, 11, 1)),
    added(spring, DateTime.utc(2026, 11, 20)),
  ]
  ..seriesItems = [added(demoShow, DateTime.utc(2026, 11, 10))]
  ..resumeEntries = [pilot, springResume];

void main() {
  testWidgets('the posters of the rows show and say the state of a movie', (
    tester,
  ) async {
    final client = homeClient()
      ..resumeEntries = []
      ..movieItems = [
        added(
          const CatalogueItem(
            id: 1,
            title: 'Big Buck Bunny',
            year: 2008,
            mediaId: 11,
            streamUrl: 'http://daemon/Big.Buck.Bunny.mkv',
            progress: WatchProgress(watched: true),
          ),
          DateTime.utc(2026, 11, 1),
        ),
        added(
          const CatalogueItem(
            id: 2,
            title: 'Spring',
            mediaId: 12,
            streamUrl: 'http://daemon/Spring.mp4',
            progress: WatchProgress(
              resumeAt: Duration(minutes: 2),
              duration: Duration(minutes: 11),
            ),
          ),
          DateTime.utc(2026, 11, 20),
        ),
      ];
    await openHome(tester, client);

    expect(
      find.bySemanticsLabel(
        'Spring, movie, in progress, 9 minutes left, 1 of 3',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('Big Buck Bunny, 2008, movie, watched, 3 of 3'),
      findsOneWidget,
    );
    // In Recently added and in the row of the movies.
    expect(find.text('Started'), findsNWidgets(2));
    expect(find.text('Watched'), findsNWidgets(2));
  }, variant: windows);

  testWidgets(
    'Continue watching and Recently added show their posters and counts, the movies and series newest first',
    (tester) async {
      final client = homeClient();
      await openHome(tester, client);

      expect(countOf(tester, 'Continue watching'), '2 items');
      expect(find.text('Demo Show · S1 E1 · Pilot'), findsOneWidget);
      expect(countOf(tester, 'Recently added'), '3 items');
      double left(String label) =>
          tester.getRect(find.bySemanticsLabel(label)).left;
      expect(
        left('Spring, movie, 1 of 3'),
        lessThan(left('Demo Show, 2019, series, 2 of 3')),
      );
      expect(
        left('Demo Show, 2019, series, 2 of 3'),
        lessThan(left('Big Buck Bunny, 2008, movie, 3 of 3')),
      );
      // A bar on each poster to continue, at the part watched; none on the others.
      expect(
        tester
            .widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox))
            .map((bar) => bar.widthFactor),
        [30 / 122, 2 / 11],
      );
      // The first items by title for the rows of Movies and Series, not the pages of the grids.
      expect(client.asked, [(0, homeRowLimit), (0, homeRowLimit)]);
      expect((client.askedNewest, client.askedResume), (2, 1));
    },
    variant: windows,
  );

  testWidgets(
    'the first poster to continue has the initial focus, and each poster says its state and position',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await openHome(tester, homeClient());

      expect(focusedLabel(), 'Continue watching: poster 0');
      expect(
        tester.getSemantics(
          find.bySemanticsLabel(
            'Demo Show, 2019, season 1 episode 1, Pilot, in progress, 1 hour 32 minutes left, 1 of 2',
          ),
        ),
        isSemantics(
          isButton: true,
          isEnabled: true,
          hasEnabledState: true,
          isFocusable: true,
          isFocused: true,
        ),
      );
      expect(
        find.bySemanticsLabel(
          'Spring, movie, in progress, 9 minutes left, 2 of 2',
        ),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(find.text('Continue watching')),
        isSemantics(label: 'Continue watching', isHeader: true),
      );
      expectReadableFocus(tester);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'with nothing to continue, Recently added has the initial focus, and the empty row says why',
    (tester) async {
      await openHome(tester, homeClient()..resumeEntries = []);

      expect(
        find.text(
          'Nothing to continue yet: a movie or an episode stopped before its end shows here.',
        ),
        findsOneWidget,
      );
      expect(focusedLabel(), 'Recently added: poster 0');
    },
    variant: windows,
  );

  testWidgets(
    'before a profile is chosen, Continue watching says so instead of an error',
    (tester) async {
      await openHome(tester, homeClient()..noActiveProfile = true);

      expect(
        find.text(
          'No profile is chosen yet: once one is, what it stopped in the middle shows here.',
        ),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsNothing);
      expect(focusedLabel(), 'Recently added: poster 0');
    },
    variant: windows,
  );

  testWidgets(
    'an empty library says how to fill it, and the focus stays on the menu',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await openHome(tester, FakeClient());

      expect(
        find.text(
          'The library is empty: add a source in Settings, and its movies and series show here.',
        ),
        findsOneWidget,
      );
      expect(countOf(tester, 'Recently added'), isNull);
      expect(
        find.text(
          'No movies yet: add a source that holds some in Settings, and they show here.',
        ),
        findsOneWidget,
      );
      // The entries to the sections do not take the initial focus: there is no poster.
      expect(find.text('Open Movies'), findsOneWidget);
      expect(focusedLabel(), 'Menu: Home');
      expectReadableFocus(tester);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'the rows wait for each other before giving the initial focus, with a text while they load',
    (tester) async {
      final client = SlowClient()..resumeEntries = [pilot];
      await openHome(tester, client);

      // Continue watching is read, Recently added is not: no focus in Home yet.
      expect(find.text('Loading the latest additions…'), findsOneWidget);
      expect(find.text('Demo Show · S1 E1 · Pilot'), findsOneWidget);
      expect(focusedLabel(), 'Menu: Home');

      client.answer();
      await tester.pumpAndSettle();
      expect(find.text('Loading the latest additions…'), findsNothing);
      expect(focusedLabel(), 'Continue watching: poster 0');
    },
    variant: windows,
  );

  testWidgets(
    'Left and Right move in a row, Up and Down go between the rows, each back on its poster focused last',
    (tester) async {
      await openHome(tester, homeClient());

      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedLabel(), 'Continue watching: poster 1');
      await press(tester, LogicalKeyboardKey.arrowRight); // the last one
      expect(focusedLabel(), 'Continue watching: poster 1');

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedLabel(), 'Recently added: poster 0');
      await pressTimes(tester, LogicalKeyboardKey.arrowRight, 2);
      expect(focusedLabel(), 'Recently added: poster 2');

      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedLabel(), 'Continue watching: poster 1');
      await press(tester, LogicalKeyboardKey.arrowUp); // the first row
      expect(focusedLabel(), 'Continue watching: poster 1');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedLabel(), 'Recently added: poster 2');

      // Left from the first poster of a row goes to the menu, and Right comes back to the poster.
      await pressTimes(tester, LogicalKeyboardKey.arrowLeft, 2);
      expect(focusedLabel(), 'Recently added: poster 0');
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusedLabel(), 'Menu: Home');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedLabel(), 'Recently added: poster 0');
    },
    variant: windows,
  );

  testWidgets(
    'in a short window, Up and Down scroll the screen to show the whole row, its title included',
    (tester) async {
      await openHome(tester, homeClient());
      tester.view.physicalSize = const Size(1920, 700);
      await tester.pumpAndSettle();

      /// Whether the title of [row] and the ring of the focused poster are on the screen.
      void expectInView(String row) {
        final screen = tester.getRect(
          find
              .ancestor(of: find.text(row), matching: find.byType(Scrollable))
              .first,
        );
        final ring = FocusManager.instance.primaryFocus!.rect.inflate(
          ThemeCatalog.shipped.defaultTheme.focus.extent,
        );
        expect(
          tester.getRect(find.text(row)).top,
          greaterThanOrEqualTo(screen.top),
          reason: row,
        );
        expect(ring.bottom, lessThanOrEqualTo(screen.bottom), reason: row);
      }

      await press(tester, LogicalKeyboardKey.arrowDown);
      expectInView('Recently added');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expectInView('Continue watching');
    },
    variant: windows,
  );

  testWidgets('Up and Down skip an empty row', (tester) async {
    await openHome(tester, homeClient()..resumeEntries = []);

    expect(focusedLabel(), 'Recently added: poster 0');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedLabel(), 'Recently added: poster 0');
  }, variant: windows);

  testWidgets(
    'a row that cannot be read is an alert whose Retry is reached with Up and Down, and reads it again',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final client = homeClient()
        ..resumeError = 'The daemon refused the request (500).';
      final spoken = <String>[];
      await openHome(tester, client, spoken: spoken);
      expectReadableFocus(tester);

      expect(find.text('Continue watching cannot be shown'), findsOneWidget);
      expect(
        find.text(
          'The daemon refused the request (500). Retry, or restart DVL if it keeps failing.',
        ),
        findsOneWidget,
      );
      // The first row that has something to focus: its Retry.
      expect(focusedOn(tester, 'Retry'), isTrue);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedLabel(), 'Recently added: poster 0');
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedOn(tester, 'Retry'), isTrue);

      client.resumeError = null;
      spoken.clear();
      await press(tester, LogicalKeyboardKey.enter);
      expect(client.askedResume, 2);
      expect(find.text('Continue watching cannot be shown'), findsNothing);
      expect(find.text('Demo Show · S1 E1 · Pilot'), findsOneWidget);
      // Retry left with the alert: the focus is back in the row, without passing by another one.
      expect(focusedLabel(), 'Continue watching: poster 0');
      expect(spoken, [
        'Demo Show, 2019, season 1 episode 1, Pilot, in progress, 1 hour 32 minutes left, 1 of 2, button',
      ]);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'Enter then Resume resumes a media to continue, Enter opens the page of a recent movie, and a recent series',
    (tester) async {
      await openHome(
        tester,
        homeClient(),
        playerBuilder: (media, url, start) => Text(
          'playing ${media.title} (${media.kind} ${media.mediaId}) from $url at ${start.inSeconds} s',
        ),
      );

      await press(tester, LogicalKeyboardKey.enter);
      await press(
        tester,
        LogicalKeyboardKey.enter,
      ); // Resume, focused in the dialog
      expect(
        find.text(
          'playing Demo Show · S1 E1 · Pilot (episode 201) from http://daemon/sources/1/stream?path=/Series/Demo/1.mkv at 1800 s',
        ),
        findsOneWidget,
      );
      await press(tester, LogicalKeyboardKey.escape);
      expect(focusedLabel(), 'Continue watching: poster 0');

      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Play'), findsOneWidget); // the page of Spring
      await press(tester, LogicalKeyboardKey.enter);
      expect(
        find.text(
          'playing Spring (movie 12) from http://daemon/sources/1/stream?path=/Films/Spring.mp4 at 0 s',
        ),
        findsOneWidget,
      );
      await press(tester, LogicalKeyboardKey.escape);
      await press(tester, LogicalKeyboardKey.escape);

      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Two friends film their street.'), findsOneWidget);
    },
    variant: windows,
  );

  testWidgets(
    'a row shows $homeRowLimit posters at most, and scrolls so that the focused one stays fully visible with its ring',
    (tester) async {
      final client = FakeClient(
        movieItems: [
          for (final (i, movie) in manyMovies(25).indexed)
            added(movie, DateTime.utc(2026, 11, 1).add(Duration(hours: i))),
        ],
      );
      await openHome(tester, client);
      expect(countOf(tester, 'Recently added'), '$homeRowLimit items');
      expect(focusedLabel(), 'Recently added: poster 0');

      final strip = tester.getRect(
        find
            .ancestor(
              of: find.text('Movie 25'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      for (var i = 1; i < homeRowLimit; i++) {
        await press(tester, LogicalKeyboardKey.arrowRight);
        final ring = FocusManager.instance.primaryFocus!.rect.inflate(
          ThemeCatalog.shipped.defaultTheme.focus.extent,
        );
        expect(
          ring.left >= strip.left && ring.right <= strip.right,
          isTrue,
          reason: 'poster $i: ring $ring, row $strip',
        );
      }
      expect(focusedLabel(), 'Recently added: poster ${homeRowLimit - 1}');
    },
    variant: windows,
  );

  testWidgets('the built-in speech reads the poster that gets the focus', (
    tester,
  ) async {
    final spoken = <String>[];
    await openHome(tester, homeClient(), spoken: spoken);

    spoken.clear();
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(spoken, ['Spring, movie, 1 of 3, button']);
  }, variant: windows);

  testWidgets(
    'the seven rows come in order; a section row shows its first items, its total and its entry',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await openHome(
        tester,
        homeClient()
          ..movieItems = [
            for (final (i, movie) in manyMovies(25).indexed)
              added(movie, DateTime.utc(2026, 11, 1).add(Duration(hours: i))),
          ],
      );

      const rows = [
        'Continue watching',
        'Recently added',
        'Movies',
        'Series',
        'Music',
        'Podcasts',
        'Extensions',
      ];
      final tops = [for (final row in rows) tester.getRect(rowTitle(row)).top];
      expect(tops, orderedEquals([...tops]..sort()));

      // The first ones by title, as in the section, with the total of the section.
      expect(countOf(tester, 'Movies'), '25 items');
      expect(
        find.bySemanticsLabel('Movie 1, 1 of $homeRowLimit'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Movie 21, 21 of $homeRowLimit'),
        findsNothing,
      );
      expect(countOf(tester, 'Series'), '1 item');
      expect(find.bySemanticsLabel('Demo Show, 2019, 1 of 1'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('All movies')),
        isSemantics(
          isButton: true,
          isEnabled: true,
          hasEnabledState: true,
          isFocusable: true,
        ),
      );
      expect(find.bySemanticsLabel('All series'), findsOneWidget);

      // The sections not built yet: what they will hold, and their entry.
      for (final (section, text) in [
        (
          'Music',
          'No music yet: the albums and artists of your sources show here once DVL plays music.',
        ),
        (
          'Podcasts',
          'No podcasts yet: the podcasts you follow show here once DVL has podcasts.',
        ),
        (
          'Extensions',
          'No extensions yet: the extensions you install show here once DVL takes extensions.',
        ),
      ]) {
        expect(find.text(text), findsOneWidget, reason: section);
        expect(find.text('Open $section'), findsOneWidget, reason: section);
        expect(countOf(tester, section), isNull, reason: section);
      }
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'Up and Down go across the filled and the empty rows, down to the last one',
    (tester) async {
      await openHome(tester, homeClient());

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedLabel(), 'Recently added: poster 0');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedLabel(), 'Movies: poster 0');
      // The entry of the section comes after the last poster.
      await pressTimes(tester, LogicalKeyboardKey.arrowRight, 3);
      expect(focusedLabel(), 'Movies: all');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedLabel(), 'Series: poster 0');
      for (final section in ['Music', 'Podcasts', 'Extensions']) {
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(focusedOn(tester, 'Open $section'), isTrue, reason: section);
        // The screen scrolled to it, its title included.
        final screen = tester.getRect(find.byType(HomeSection));
        final title = tester.getRect(rowTitle(section));
        final button = tester.getRect(
          find.widgetWithText(DvlButton, 'Open $section'),
        );
        expect(title.top, greaterThanOrEqualTo(screen.top), reason: section);
        expect(
          button.bottom,
          lessThanOrEqualTo(screen.bottom),
          reason: section,
        );
      }
      await press(tester, LogicalKeyboardKey.arrowDown); // the last row
      expect(focusedOn(tester, 'Open Extensions'), isTrue);

      await pressTimes(tester, LogicalKeyboardKey.arrowUp, 4);
      expect(focusedLabel(), 'Movies: all');
    },
    variant: windows,
  );

  testWidgets(
    'the entry of a row opens its section, as its menu entry does, and Back returns to it',
    (tester) async {
      await openHome(tester, homeClient());

      await pressTimes(tester, LogicalKeyboardKey.arrowDown, 2);
      await pressTimes(tester, LogicalKeyboardKey.arrowRight, 2);
      expect(focusedLabel(), 'Movies: all');
      await press(tester, LogicalKeyboardKey.enter);
      expect(focusedLabel(), 'Poster 0'); // the first poster of the Movies grid

      await press(tester, LogicalKeyboardKey.escape);
      expect(focusedLabel(), 'Menu: Movies');
      await press(
        tester,
        LogicalKeyboardKey.escape,
      ); // Home, on the element focused last
      expect(focusedLabel(), 'Movies: all');

      await pressTimes(tester, LogicalKeyboardKey.arrowDown, 2);
      expect(focusedOn(tester, 'Open Music'), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Not available yet'), findsOneWidget);
      expect(focusedLabel(), 'Menu: Music'); // nothing to focus in it
    },
    variant: windows,
  );

  testWidgets('the header shows the active profile, its avatar and its name', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openHome(tester, homeClient()..activeId = 2);

    // Sam has an avatar: an image; Camille would have her initial.
    expect(find.text('Sam'), findsOneWidget);
    expect(find.bySemanticsLabel('Sam, profile, opens a menu'), findsOneWidget);
    semantics.dispose();
  }, variant: windows);

  testWidgets(
    'another active profile reads the rows again: Continue watching is its own',
    (tester) async {
      final client = homeClient();
      Widget shell(Profile profile) => MaterialApp(
        home: AppShell(
          client: client,
          profile: profile,
          onProfileChanged: (_) {},
          themes: ThemeSelection(ThemeCatalog.shipped),
          subtitles: SubtitleStyleSelection(),
        ),
      );
      useTvScreen(tester);
      await tester.pumpWidget(shell(client.household.first));
      await tester.pumpAndSettle();
      expect(countOf(tester, 'Continue watching'), '2 items');

      // What the switch of #303 does: the daemon gets another active profile, the shell gets it.
      client
        ..activeId = 2
        ..resumeEntries = [springResume];
      await tester.pumpWidget(shell(client.household.last));
      await tester.pumpAndSettle();

      expect(client.askedResume, 2);
      expect(countOf(tester, 'Continue watching'), '1 item');
      expect(find.text('Demo Show · S1 E1 · Pilot'), findsNothing);
      expect(find.text('Sam'), findsOneWidget);
    },
    variant: windows,
  );

  testWidgets(
    'back from the player, Continue watching is read again, in place, the focus on the row',
    (tester) async {
      final client = homeClient();
      await openHome(
        tester,
        client,
        playerBuilder: (media, url, start) => Text('playing ${media.title}'),
      );

      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.enter); // Resume
      expect(find.text('playing Demo Show · S1 E1 · Pilot'), findsOneWidget);
      // Watched to its end meanwhile: the daemon no longer lists it.
      client.resumeEntries = [springResume];
      await press(tester, LogicalKeyboardKey.escape);

      expect(client.askedResume, 2);
      expect(countOf(tester, 'Continue watching'), '1 item');
      expect(find.text('Demo Show · S1 E1 · Pilot'), findsNothing);
      expect(focusedLabel(), 'Continue watching: poster 0');
    },
    variant: windows,
  );

  testWidgets(
    'a playback started from the phone reads Continue watching again when it closes too',
    (tester) async {
      final client = homeClient();
      final link = FakeLink();
      await pumpApp(
        tester,
        SalonApp(
          client: client,
          link: link,
          playerBuilder: (media, url, start) => Text('playing ${media.title}'),
        ),
      );

      link.controller.add(
        const PlayCommand(url: 'http://nas/a.mp4', title: 'A'),
      );
      await tester.pumpAndSettle();
      expect(find.text('playing A'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);

      expect(client.askedResume, 2);
    },
    variant: windows,
  );

  testWidgets(
    'when a source changes, the rows are read again, then when its index and its enrichment end',
    (tester) async {
      final client = homeClient()
        ..movieItems = []
        ..seriesItems = []
        ..progress = [
          const IndexProgress('running', found: 1),
          const IndexProgress('running', found: 2),
          const IndexProgress('done', enrichment: Enrichment('running')),
          const IndexProgress('done', enrichment: Enrichment('done')),
        ];
      final sourcesChanged = SourcesChanged();
      addTearDown(sourcesChanged.dispose);
      useTvScreen(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeSection(
              client: client,
              profileId: 1,
              sourcesChanged: sourcesChanged,
              onPlay: (_, _, _) {},
              onOpenMovie: (_) {},
              onOpenSeries: (_) {},
              onOpenSection: (_) {},
              onLeftEdge: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(countOf(tester, 'Recently added'), isNull); // the library is empty

      sourcesChanged.notify(); // a source was added: its index starts
      await tester.pumpAndSettle();
      expect(
        client.askedNewest,
        4,
      ); // read again at once: the index has not ended
      expect(countOf(tester, 'Recently added'), isNull);

      // The index finds the movies; the catalogue has them once it ends.
      client.movieItems = [added(spring, DateTime.utc(2026, 11, 20))];
      await tester.pump(const Duration(seconds: 1)); // still running
      expect(client.askedNewest, 4);
      await tester.pump(const Duration(seconds: 1)); // done
      await tester.pump();
      expect(client.askedNewest, 6);
      await tester.pump(const Duration(seconds: 1)); // the posters are there
      await tester.pumpAndSettle();
      expect(client.askedNewest, 8);
      expect(countOf(tester, 'Recently added'), '1 item');
      expect(countOf(tester, 'Movies'), '1 item');
    },
    variant: windows,
  );

  testWidgets(
    'the theme orders the rows and hides the ones it does not list; Down follows its order',
    (tester) async {
      final theme = DvlTheme.fromJson(
        veillee((json) => json['home']['rows'] = ['movies', 'resume']),
      );
      final client = homeClient();
      final sourcesChanged = SourcesChanged();
      addTearDown(sourcesChanged.dispose);
      useTvScreen(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme.data,
          home: Scaffold(
            body: HomeSection(
              client: client,
              profileId: 1,
              sourcesChanged: sourcesChanged,
              onPlay: (_, _, _) {},
              onOpenMovie: (_) {},
              onOpenSeries: (_) {},
              onOpenSection: (_) {},
              onLeftEdge: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(client.askedNewest, 0); // a hidden row is not read
      expect(rowTitle('Recently added'), findsNothing);
      expect(rowTitle('Series'), findsNothing);
      expect(
        tester.getTopLeft(rowTitle('Movies')).dy,
        lessThan(tester.getTopLeft(rowTitle('Continue watching')).dy),
      );
      // The first row listed takes the initial focus, and Down goes to the next one listed.
      expect(focusedLabel(), 'Movies: poster 0');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(focusedLabel(), 'Continue watching: poster 0');
    },
    variant: windows,
  );

  testWidgets(
    'every row gives its posters their image and the token, with one TMDB notice, always in view',
    (tester) async {
      String image(int id) => 'http://daemon/images/$id?size=thumb';
      final client = homeClient()
        ..resumeEntries = [
          ResumeEntry(
            title: pilot.title,
            season: pilot.season,
            episode: pilot.episode,
            mediaId: pilot.mediaId,
            streamUrl: pilot.streamUrl,
            resumeAt: pilot.resumeAt,
            poster: image(1),
          ),
        ]
        ..movieItems = [
          CatalogueItem(id: 2, title: 'Alien', mediaId: 2, poster: image(2)),
        ]
        ..seriesItems = [CatalogueItem(id: 3, title: 'Show', poster: image(3))];
      await openHome(tester, client);

      final posters = tester.widgetList<Poster>(
        find.byType(Poster, skipOffstage: false),
      );
      expect(
        [for (final poster in posters) (poster.title, poster.image)],
        [
          ('Demo Show · S1 E1', image(1)), // Continue watching
          ('Alien', image(2)), // Recently added
          ('Show', image(3)),
          ('Alien', image(2)), // Movies
          ('Show', image(3)), // Series
        ],
      );
      expect(posters.map((p) => p.headers), everyElement(client.authHeaders));
      expect(find.text(tmdbNotice), findsOneWidget);
      expect(
        tester.getRect(find.text(tmdbNotice)).bottom,
        lessThanOrEqualTo(1080),
      );
    },
    variant: windows,
  );

  testWidgets('without TMDB data, Home shows no notice', (tester) async {
    await openHome(tester, homeClient());
    expect(find.text(tmdbNotice), findsNothing);
  }, variant: windows);
}
