import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/device_settings.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/components.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/focus_style.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/player_link.dart';
import 'package:salon_desktop/player_page.dart';

import 'fake_client.dart';
import 'semantics_check.dart';

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Starts the app, opens Series and presses Enter on its first poster.
Future<void> openSeries(
  WidgetTester tester,
  FakeClient client, {
  PlayerBuilder? playerBuilder,
  List<String>? spoken,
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
  for (var i = 0; i < ShellSection.series.index; i++) {
    await press(tester, LogicalKeyboardKey.arrowDown);
  }
  await press(tester, LogicalKeyboardKey.enter); // the section
  await press(tester, LogicalKeyboardKey.enter); // its first poster
}

/// Whether the focused node is the one of the chip, row or poster that shows [text].
bool focusedOn(WidgetTester tester, String text) {
  final focus = FocusManager.instance.primaryFocus?.context;
  final target = find.widgetWithText(FocusableActionDetector, text);
  if (focus == null || target.evaluate().isEmpty) return false;
  final element = tester.element(target);
  var inside = focus == element;
  focus.visitAncestorElements((ancestor) {
    inside = inside || ancestor == element;
    return !inside;
  });
  return inside;
}

/// A daemon with [demoShow] only, whose seasons are [seasons].
FakeClient showWith(List<SeasonSummary> seasons) => libraryClient()
  ..seriesDetails = {
    1: SeriesDetail(id: 1, title: 'Demo Show', seasons: seasons),
  };

void main() {
  testWidgets(
    'a series shows its title, year, synopsis and seasons, the specials last, and focuses its first episode',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await openSeries(tester, libraryClient());

      // The poster without image repeats the title, but is not read out.
      expect(
        tester.getSemantics(find.bySemanticsLabel('Demo Show')),
        isSemantics(isHeader: true),
      );
      expect(find.text('2019 · 2 seasons'), findsOneWidget);
      expect(find.text('Two friends film their street.'), findsOneWidget);
      // The daemon lists the specials first: the page puts them after the seasons.
      final x = [
        for (final name in ['Season 1', 'Season 2', 'Specials'])
          tester.getTopLeft(find.widgetWithText(DvlChip, name)).dx,
      ];
      expect(x, orderedEquals([...x]..sort()));
      expect(
        tester.getSemantics(find.bySemanticsLabel('Season 1')),
        isSemantics(isButton: true, isSelected: true),
      );

      expect(find.text('Episode 1 · Pilot'), findsOneWidget);
      expect(find.text('The camera arrives.'), findsOneWidget);
      expect(find.text('Episode 2'), findsOneWidget); // no title from TMDB
      expect(focusedOn(tester, 'Episode 1 · Pilot'), isTrue);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Episode 1, Pilot, 1 of 2')),
        isSemantics(isButton: true, isFocusable: true, isFocused: true),
      );
      expect(
        find.textContaining('TMDB API'),
        findsOneWidget,
      ); // its data is shown
      expectReadableFocus(tester);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'an episode row fills the width of the list, so its ring is drawn around it',
    (tester) async {
      await openSeries(tester, libraryClient());

      Finder around(Type type) => find
          .ancestor(
            of: find.text('Episode 1 · Pilot'),
            matching: find.byType(type),
          )
          .first;
      // The list is as wide as the panel of the setting rows (ui-spec 6.8): 1048 px.
      expect(tester.getSize(around(FocusRing)).width, 1048);
      expect(
        tester.getSize(around(Container)),
        tester.getSize(around(FocusRing)),
      );
    },
    variant: windows,
  );

  testWidgets(
    'Up reaches the seasons, and Enter on one lists its episodes, each season asked once',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final client = libraryClient();
      await openSeries(tester, client);

      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focusedOn(tester, 'Season 1'), isTrue);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Episode 1 · Back again'), findsOneWidget);
      expect(find.text('Episode 1 · Pilot'), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Season 2')),
        isSemantics(isSelected: true, isFocused: true),
      );

      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Episode 1 · Behind the scenes'), findsOneWidget);

      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Episode 1 · Pilot'), findsOneWidget);
      expect(client.askedSeasons, [10, 20, 30]);

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedOn(tester, 'Episode 1 · Pilot'), isTrue);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'a series with one season shows its episodes at once, without choosing a season',
    (tester) async {
      await openSeries(
        tester,
        showWith([const SeasonSummary(id: 10, number: 1, episodeCount: 2)]),
      );

      expect(find.byType(DvlChip), findsNothing);
      expect(
        find.text('2019 · 1 season'),
        findsOneWidget,
      ); // the year of the poster
      expect(focusedOn(tester, 'Episode 1 · Pilot'), isTrue);
    },
    variant: windows,
  );

  testWidgets('a series of specials only lists them', (tester) async {
    await openSeries(
      tester,
      showWith([const SeasonSummary(id: 30, number: 0, episodeCount: 1)]),
    );

    expect(find.byType(DvlChip), findsNothing);
    expect(focusedOn(tester, 'Episode 1 · Behind the scenes'), isTrue);
  }, variant: windows);

  testWidgets('Back returns to the grid, on the poster it came from', (
    tester,
  ) async {
    const other = CatalogueItem(id: 2, title: 'Other Show');
    final client = libraryClient()
      ..seriesItems = [demoShow, other]
      ..seriesDetails = {
        1: demoShowDetail,
        2: const SeriesDetail(
          id: 2,
          title: 'Other Show',
          seasons: [SeasonSummary(id: 10, number: 1, episodeCount: 2)],
        ),
      };
    await openSeries(tester, client);
    await press(tester, LogicalKeyboardKey.escape); // back on Demo Show
    expect(focusedOn(tester, 'Demo Show'), isTrue);

    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Episode 1 · Pilot'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);

    expect(find.text('Episode 1 · Pilot'), findsNothing);
    expect(focusedOn(tester, 'Other Show'), isTrue);
  }, variant: windows);

  testWidgets(
    'Enter on an episode plays it as a library media, and Back from the player returns to it',
    (tester) async {
      final played = <(NowPlaying, String)>[];
      await openSeries(
        tester,
        libraryClient(),
        playerBuilder: (media, url, _) {
          played.add((media, url));
          return TextButton(
            autofocus: true,
            onPressed: () {},
            child: const Text('player'),
          );
        },
      );

      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('player'), findsOneWidget);
      final (media, url) = played.single;
      expect(
        (media.title, media.kind, media.mediaId),
        ('Demo Show · S1 E2', 'episode', '202'),
      );
      expect(url, 'http://daemon/sources/1/stream?path=/Series/Demo/2.mkv');

      await press(tester, LogicalKeyboardKey.escape);
      expect(find.text('player'), findsNothing);
      expect(focusedOn(tester, 'Episode 2'), isTrue);
    },
    variant: windows,
  );

  testWidgets(
    'each episode shows and says its state, the focus starts on the one to continue, and Enter then Resume resumes it',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final played = <Duration>[];
      const halfway = WatchProgress(
        resumeAt: Duration(minutes: 1),
        duration: Duration(minutes: 10),
      );
      const done = WatchProgress(watched: true);
      final client = libraryClient()
        ..seasonEpisodes = {
          ...demoShowSeasons,
          10: SeasonEpisodes([
            episode(1, 1, title: 'Pilot', progress: done),
            episode(2, 2, progress: halfway),
            episode(5, 3),
          ]),
        };
      await openSeries(
        tester,
        client,
        playerBuilder: (media, url, start) {
          played.add(start);
          return TextButton(
            autofocus: true,
            onPressed: () {},
            child: const Text('player'),
          );
        },
      );

      expect(
        find.bySemanticsLabel('Episode 1, Pilot, watched, 1 of 3'),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(
          find.bySemanticsLabel(
            'Episode 2, in progress, 9 minutes left, 2 of 3',
          ),
        ),
        isSemantics(isButton: true, isFocused: true),
      );
      expect(find.bySemanticsLabel('Episode 3, 3 of 3'), findsOneWidget);
      expect(find.text('Watched'), findsOneWidget);
      expect(find.text('Started'), findsOneWidget);
      expect(find.text('9 min left'), findsOneWidget);

      await press(tester, LogicalKeyboardKey.enter);
      await press(
        tester,
        LogicalKeyboardKey.enter,
      ); // Resume, focused in the dialog
      expect(played, [const Duration(minutes: 1)]);
      // Watched to its end meanwhile: the season is read again, in place.
      client.seasonEpisodes = {
        ...client.seasonEpisodes,
        10: SeasonEpisodes([
          episode(1, 1, title: 'Pilot', progress: done),
          episode(2, 2, progress: done),
          episode(5, 3),
        ]),
      };
      await press(tester, LogicalKeyboardKey.escape);

      expect(client.askedSeasons, [10, 10]);
      expect(find.text('Watched'), findsNWidgets(2));
      expect(
        tester.getSemantics(
          find.bySemanticsLabel('Episode 2, watched, 2 of 3'),
        ),
        isSemantics(isFocused: true),
      );
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets('with every episode watched, the focus starts on the first one', (
    tester,
  ) async {
    const done = WatchProgress(watched: true);
    await openSeries(
      tester,
      libraryClient()
        ..seasonEpisodes = {
          ...demoShowSeasons,
          10: SeasonEpisodes([
            episode(1, 1, title: 'Pilot', progress: done),
            episode(2, 2, progress: done),
          ]),
        },
    );

    expect(focusedOn(tester, 'Episode 1 · Pilot'), isTrue);
  }, variant: windows);

  testWidgets(
    'the built-in speech reads the episode or the season that gets the focus',
    (tester) async {
      final spoken = <String>[];
      await openSeries(tester, libraryClient(), spoken: spoken);
      expect(spoken.last, 'Demo Show. Episode 1, Pilot, 1 of 2, button');

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(spoken.last, 'Episode 2, 2 of 2, button');
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(spoken.last, 'Season 1, button, selected');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(spoken.last, 'Season 2, button');
    },
    variant: windows,
  );

  testWidgets(
    'a series that cannot be read is an alert, and Retry works; so is a season',
    (tester) async {
      final client = libraryClient()
        ..seasonEpisodes = {
          10: demoShowSeasons[10]!,
          30: demoShowSeasons[30]!,
        }; // season 2 cannot be read
      await pumpApp(tester, SalonApp(client: client));
      await backToMenu(tester);
      for (var i = 0; i < ShellSection.series.index; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      await press(tester, LogicalKeyboardKey.enter);
      client.unreachable = true;
      await press(tester, LogicalKeyboardKey.enter);

      expect(find.text('The series cannot be shown'), findsOneWidget);
      expect(
        find.textContaining('Cannot reach the daemon at http://test.'),
        findsOneWidget,
      );
      expect(focusedOn(tester, 'Retry'), isTrue);
      client.unreachable = false;
      await press(tester, LogicalKeyboardKey.enter);
      expect(focusedOn(tester, 'Episode 1 · Pilot'), isTrue);

      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('The episodes cannot be shown'), findsOneWidget);
      expect(find.textContaining('no such season'), findsOneWidget);
    },
    variant: windows,
  );
}
