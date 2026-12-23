import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/device_settings.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/player_link.dart';
import 'package:salon_desktop/player_page.dart';

import 'fake_client.dart';
import 'semantics_check.dart';

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

const attribution =
    'This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.';

/// [bunny] as TMDB details it.
final bunnyDetail = MovieDetail(
  id: 1,
  title: 'Big Buck Bunny',
  year: 2008,
  overview: 'A giant rabbit takes a gentle revenge on three bullies.',
  ageRating: 0,
  rating: 6.48,
  genres: const ['Animation', 'Comedy'],
  cast: const [
    CastMember('Ada Lune', character: 'Bunny'),
    CastMember('Noé Brun'),
  ],
  // The test HTTP client answers no image: the page falls back to the poster without image.
  poster: 'http://daemon/images/3?size=large',
  backdrop: 'http://daemon/images/4?size=large',
  attribution: attribution,
  mediaId: 11,
  streamUrl: bunny.streamUrl!,
  runtime: const Duration(hours: 1, minutes: 32),
);

/// [bunny] stopped at 2 min out of 11 min, or watched to its end.
const started = WatchProgress(
  resumeAt: Duration(minutes: 2),
  duration: Duration(minutes: 11),
);
const watched = WatchProgress(watched: true);

CatalogueItem bunnyWith(WatchProgress progress) => CatalogueItem(
  id: bunny.id,
  title: bunny.title,
  year: bunny.year,
  mediaId: bunny.mediaId,
  streamUrl: bunny.streamUrl,
  progress: progress,
);

/// Records what the player was asked to play, and shows it.
class Played {
  final items = <String>[];

  Widget build(NowPlaying media, String url, Duration start) {
    final text =
        'playing ${media.title} (${media.kind} ${media.mediaId}) at ${start.inSeconds} s';
    items.add(text);
    return TextButton(autofocus: true, onPressed: () {}, child: Text(text));
  }
}

/// Starts the app, opens Movies and presses Enter on its first poster ([bunny]).
Future<void> openMovie(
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
  for (var i = 0; i < ShellSection.movies.index; i++) {
    await press(tester, LogicalKeyboardKey.arrowDown);
  }
  await press(tester, LogicalKeyboardKey.enter); // the section
  await press(tester, LogicalKeyboardKey.enter); // its first poster
}

void expectFocused(WidgetTester tester, String label) => expect(
  tester.getSemantics(find.bySemanticsLabel(label)),
  isSemantics(isFocused: true),
);

void main() {
  testWidgets(
    'a movie with TMDB data shows its title, facts, synopsis, cast and attribution, Play focused',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await openMovie(tester, libraryClient()..movieDetails = {1: bunnyDetail});

      expect(
        tester.getSemantics(find.bySemanticsLabel('Big Buck Bunny')),
        isSemantics(isHeader: true),
      );
      expect(
        find.text(
          '2008 · 1 h 32 · Animation, Comedy · All ages · Rated 6.5 out of 10',
        ),
        findsOneWidget,
      );
      expect(
        find.text('A giant rabbit takes a gentle revenge on three bullies.'),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Cast')),
        isSemantics(isHeader: true),
      );
      expect(find.text('Ada Lune (Bunny) · Noé Brun'), findsOneWidget);
      expect(find.text(attribution), findsOneWidget);
      // Never played: no state, one button.
      expect(find.text('Started'), findsNothing);
      expect(find.text('Watched'), findsNothing);
      expect(find.text('Start over'), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Play')),
        isSemantics(isButton: true, isFocused: true),
      );
      expectReadableFocus(tester);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'without TMDB data the page shows the file name data, says there is no description, and plays',
    (tester) async {
      final played = Played();
      await openMovie(tester, libraryClient(), playerBuilder: played.build);

      expect(find.text('2008'), findsOneWidget); // the year of the file name
      expect(find.text('No description available.'), findsOneWidget);
      expect(find.text('Cast'), findsNothing);
      expect(find.textContaining('TMDB'), findsNothing);

      await press(tester, LogicalKeyboardKey.enter);
      expect(played.items, ['playing Big Buck Bunny (movie 11) at 0 s']);
    },
    variant: windows,
  );

  testWidgets(
    'a started movie shows its state and time left, and offers Resume, focused, and Start over',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final played = Played();
      final client = libraryClient()..movieItems = [bunnyWith(started), spring];
      await openMovie(tester, client, playerBuilder: played.build);

      expect(find.text('Started'), findsOneWidget);
      expect(find.text('9 min left'), findsOneWidget);
      expect(
        find.bySemanticsLabel('In progress, 9 minutes left'),
        findsOneWidget,
      );
      expectFocused(tester, 'Resume at 2 minutes');
      expect(find.text('Resume'), findsOneWidget); // the visible label

      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.escape);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expectFocused(tester, 'Start over');
      await press(tester, LogicalKeyboardKey.enter);

      expect(played.items, [
        'playing Big Buck Bunny (movie 11) at 120 s',
        'playing Big Buck Bunny (movie 11) at 0 s',
      ]);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets('a watched movie says so, and offers Play from the start', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openMovie(
      tester,
      libraryClient()..movieItems = [bunnyWith(watched), spring],
    );

    expect(find.text('Watched'), findsOneWidget);
    expect(find.bySemanticsLabel('Watched'), findsOneWidget);
    expectFocused(tester, 'Play');
    expect(find.text('Resume'), findsNothing);
    expectReadableFocus(tester);
    semantics.dispose();
  }, variant: windows);

  testWidgets(
    'back from the player the details are read again, and Back from the page goes to its poster, updated',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final client = libraryClient();
      await openMovie(tester, client, playerBuilder: Played().build);
      expect(client.askedMovieDetails, 1);

      await press(tester, LogicalKeyboardKey.enter);
      // Watched to its end meanwhile.
      client.movieItems = [bunnyWith(watched), spring];
      await press(tester, LogicalKeyboardKey.escape);

      expect(client.askedMovieDetails, 2);
      expect(find.text('Watched'), findsOneWidget);
      expectFocused(tester, 'Play');

      await press(tester, LogicalKeyboardKey.escape);
      expectFocused(tester, 'Big Buck Bunny, 2008, watched, 1 of 2');
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'a long synopsis and a long cast at 150 % text do not overflow, and Down scrolls to the attribution',
    (tester) async {
      final long = MovieDetail(
        id: 1,
        title: 'Big Buck Bunny',
        year: 2008,
        overview: List.filled(
          40,
          'A giant rabbit takes a gentle revenge on three bullies.',
        ).join(' '),
        genres: const ['Animation', 'Comedy', 'Family', 'Short'],
        cast: [
          for (var i = 1; i <= 40; i++)
            CastMember('Actor number $i', character: 'Part number $i'),
        ],
        attribution: attribution,
        mediaId: 11,
        streamUrl: bunny.streamUrl!,
        runtime: const Duration(minutes: 10),
      );
      await openMovie(tester, libraryClient()..movieDetails = {1: long});
      // Only once the page covers the app shell: its menu is checked on its own.
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final screen = tester.view.physicalSize.height;
      double attributionBottom() =>
          tester.getRect(find.text(attribution)).bottom;
      expect(attributionBottom(), greaterThan(screen));
      // Nothing to focus below Play: each Down scrolls half a screen.
      var presses = 0;
      while (attributionBottom() > screen && presses < 50) {
        final before = attributionBottom();
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(attributionBottom(), lessThan(before));
        presses++;
      }
      expect(attributionBottom(), lessThanOrEqualTo(screen));
      for (var i = 0; i < presses; i++) {
        await press(tester, LogicalKeyboardKey.arrowUp);
      }
      expect(tester.getRect(find.text('Play')).top, greaterThan(0));
      expectFocused(tester, 'Play');
    },
    variant: windows,
  );

  testWidgets(
    'details that cannot be read are an alert; the movie can still be played, and Retry reads them',
    (tester) async {
      final client = libraryClient()..movieDetails = {1: bunnyDetail};
      await pumpApp(tester, SalonApp(client: client));
      await backToMenu(tester);
      for (var i = 0; i < ShellSection.movies.index; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      await press(tester, LogicalKeyboardKey.enter);
      client.unreachable = true;
      await press(tester, LogicalKeyboardKey.enter);

      expect(find.text('The details cannot be shown'), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
      client.unreachable = false;
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.enter); // Retry
      expect(find.text('The details cannot be shown'), findsNothing);
      expect(find.text('Ada Lune (Bunny) · Noé Brun'), findsOneWidget);
    },
    variant: windows,
  );

  testWidgets(
    'a film added by an extension shows its author and licence, and plays its address',
    (tester) async {
      final opened = <String>[];
      await openMovie(
        tester,
        playerBuilder: (media, url, start) {
          opened.add(url);
          return const SizedBox();
        },
        libraryClient()
          ..movieDetails = {
            1: const MovieDetail(
              id: 1,
              title: 'Big Buck Bunny',
              mediaId: 1,
              streamUrl: 'https://videos.example.org/a.mp4',
              author: 'Blender Foundation',
              license: 'CC BY 4.0',
              extension: 'Open films',
            ),
          },
      );

      expect(
        find.text(
          'Video by Blender Foundation · Licence: CC BY 4.0 · '
          'Added by the extension Open films',
        ),
        findsOneWidget,
      );

      await press(tester, LogicalKeyboardKey.enter);
      expect(opened, ['https://videos.example.org/a.mp4']);
    },
    variant: windows,
  );

  testWidgets('the built-in speech says the title with the first button', (
    tester,
  ) async {
    final spoken = <String>[];
    await openMovie(
      tester,
      libraryClient()..movieItems = [bunnyWith(started), spring],
      spoken: spoken,
    );
    expect(spoken.last, 'Big Buck Bunny. Resume at 2 minutes, button');

    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(spoken.last, 'Start over, button');
  }, variant: windows);
}
