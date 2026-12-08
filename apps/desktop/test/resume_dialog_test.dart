import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/home_section.dart';
import 'package:salon_desktop/library_section.dart' show SourcesChanged;
import 'package:salon_desktop/resume_dialog.dart';
import 'package:salon_desktop/theme.dart';

import 'detail_page_test.dart' show Played, expectFocused;
import 'fake_client.dart';
import 'home_section_test.dart'
    show focusedLabel, focusedOn, homeClient, openHome, pilot, press;
import 'semantics_check.dart';
import 'series_page_test.dart' show openSeries;

/// The dialog of [pilot], started from « Continue watching » (its first poster, focused on Home).
Future<void> openPilotDialog(
  WidgetTester tester,
  Played played, {
  List<String>? spoken,
}) async {
  await openHome(
    tester,
    homeClient(),
    playerBuilder: played.build,
    spoken: spoken,
  );
  await press(tester, LogicalKeyboardKey.enter);
}

/// Demo Show with an episode watched, one stopped at 1 min out of 10, and one never played.
FakeClient seasonClient() => libraryClient()
  ..seasonEpisodes = {
    ...demoShowSeasons,
    10: SeasonEpisodes([
      episode(
        1,
        1,
        title: 'Pilot',
        progress: const WatchProgress(watched: true),
      ),
      episode(
        2,
        2,
        progress: const WatchProgress(
          resumeAt: Duration(minutes: 1),
          duration: Duration(minutes: 10),
        ),
      ),
      episode(5, 3),
    ]),
  };

void main() {
  testWidgets(
    'from Continue watching, a dialog asks: Resume is focused, named with its position, and resumes there',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final played = Played();
      await openPilotDialog(tester, played);

      expect(find.byType(ResumeDialog), findsOneWidget);
      expect(played.items, isEmpty);
      expect(
        find.descendant(
          of: find.byType(ResumeDialog),
          matching: find.text('Demo Show · S1 E1 · Pilot'),
        ),
        findsOneWidget,
      );
      expect(find.text('Stopped at 30 min · 1 h 32 left'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Stopped at 30 minutes, 1 hour 32 minutes left'),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Resume at 30 minutes')),
        isSemantics(isButton: true, isFocused: true),
      );
      expect(find.text('Resume'), findsOneWidget); // the visible label
      expect(find.text('Start over'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expectReadableFocus(tester);

      await press(tester, LogicalKeyboardKey.enter);
      expect(find.byType(ResumeDialog), findsNothing);
      expect(played.items, [
        'playing Demo Show · S1 E1 · Pilot (episode 201) at 1800 s',
      ]);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets('Start over starts the player from the beginning', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final played = Played();
    await openPilotDialog(tester, played);

    await press(tester, LogicalKeyboardKey.arrowLeft);
    expectFocused(tester, 'Start over');
    await press(tester, LogicalKeyboardKey.enter);

    expect(played.items, [
      'playing Demo Show · S1 E1 · Pilot (episode 201) at 0 s',
    ]);
    semantics.dispose();
  }, variant: windows);

  testWidgets(
    'Cancel and Back close the dialog without playing, the focus back on the poster',
    (tester) async {
      final played = Played();
      await openPilotDialog(tester, played);

      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowLeft); // Cancel
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.byType(ResumeDialog), findsNothing);
      expect(focusedLabel(), 'Continue watching: poster 0');

      await press(tester, LogicalKeyboardKey.enter);
      expect(find.byType(ResumeDialog), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(ResumeDialog), findsNothing);
      expect(focusedLabel(), 'Continue watching: poster 0');

      expect(played.items, isEmpty);
    },
    variant: windows,
  );

  testWidgets(
    'Enter held on the poster opens the dialog but does not choose in it',
    (tester) async {
      final played = Played();
      await openHome(tester, homeClient(), playerBuilder: played.build);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.byType(ResumeDialog), findsOneWidget);
      expect(played.items, isEmpty);
    },
    variant: windows,
  );

  testWidgets(
    'rows read again while the dialog is open wait for it: the focus goes back to the poster, then follows the row',
    (tester) async {
      final client = homeClient();
      final sourcesChanged = SourcesChanged();
      addTearDown(sourcesChanged.dispose);
      useTvScreen(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeCatalog.shipped.defaultTheme.data,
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
      expect(focusedLabel(), 'Continue watching: poster 0');
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.byType(ResumeDialog), findsOneWidget);

      // A source changes behind the dialog; « Continue watching » can no longer be read.
      final asked = client.askedResume;
      client.resumeError = 'The daemon refused the request (500).';
      sourcesChanged.notify();
      await tester.pumpAndSettle();
      expect(client.askedResume, asked); // not yet: the poster stays
      expect(find.byType(ResumeDialog), findsOneWidget);

      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowLeft); // Cancel
      await press(tester, LogicalKeyboardKey.enter);

      // Read once the dialog is closed, from the poster: the focus stays in its row, on Retry.
      expect(client.askedResume, asked + 1);
      expect(focusedOn(tester, 'Retry'), isTrue);
    },
    variant: windows,
  );

  testWidgets('the screen reader reads the title of the dialog first', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openPilotDialog(tester, Played());

    final route = find.descendant(
      of: find.byType(ResumeDialog),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Semantics && widget.properties.scopesRoute == true,
      ),
    );
    final node = tester.getSemantics(route);
    expect(node, isSemantics(label: '', scopesRoute: true));
    // The title names the route; it is read once, as the heading, before the stop position.
    final labelled = <SemanticsNode>[];
    void collect(SemanticsNode node) {
      if (node.label.isNotEmpty) labelled.add(node);
      node.visitChildren((child) {
        collect(child);
        return true;
      });
    }

    collect(node);
    expect(
      labelled.first,
      isSemantics(
        label: 'Demo Show · S1 E1 · Pilot',
        isHeader: true,
        namesRoute: true,
      ),
    );
    expect(labelled.where((n) => n.label.contains('Demo Show')), hasLength(1));
    semantics.dispose();
  }, variant: windows);

  testWidgets(
    'the built-in speech says the title with Resume, then each button that gets the focus',
    (tester) async {
      final spoken = <String>[];
      await openPilotDialog(tester, Played(), spoken: spoken);
      expect(
        spoken.last,
        'Demo Show · S1 E1 · Pilot. Resume at 30 minutes, button',
      );

      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(spoken.last, 'Start over, button');
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(spoken.last, 'Cancel, button');
    },
    variant: windows,
  );

  testWidgets('at 150 % text the dialog does not overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    // The dialog alone: the menu of the app shell is checked on its own.
    useTvScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeCatalog.shipped.defaultTheme.data,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => chooseStart(
                context,
                title: 'Demo Show · S1 E1 · Pilot',
                progress: pilot.watch,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(ResumeDialog), findsOneWidget);
  });

  test(
    'the text of the dialog has a contrast of 4.5:1 at least on its box',
    () {
      final colors = ThemeCatalog.shipped.defaultTheme.data.colorScheme;
      for (final text in [colors.onSurface, colors.onSurfaceVariant]) {
        expect(
          contrast(text, colors.surfaceContainer),
          greaterThanOrEqualTo(4.5),
        );
      }
    },
  );

  testWidgets(
    'in a series, an episode never played or watched plays from the beginning without a question',
    (tester) async {
      final played = Played();
      await openSeries(tester, seasonClient(), playerBuilder: played.build);

      await press(
        tester,
        LogicalKeyboardKey.arrowDown,
      ); // Episode 3, never played
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.byType(ResumeDialog), findsNothing);
      await press(tester, LogicalKeyboardKey.escape);

      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowUp); // Episode 1, watched
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.byType(ResumeDialog), findsNothing);

      expect(played.items, [
        'playing Demo Show · S1 E3 (episode 205) at 0 s',
        'playing Demo Show · S1 E1 · Pilot (episode 201) at 0 s',
      ]);
    },
    variant: windows,
  );

  testWidgets(
    'in a series, an episode stopped in the middle asks, and Start over plays it from the beginning',
    (tester) async {
      final played = Played();
      // The focus starts on Episode 2, the one to continue.
      await openSeries(tester, seasonClient(), playerBuilder: played.build);

      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Stopped at 1 min · 9 min left'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.arrowLeft); // Start over
      await press(tester, LogicalKeyboardKey.enter);

      expect(played.items, ['playing Demo Show · S1 E2 (episode 202) at 0 s']);
    },
    variant: windows,
  );
}
