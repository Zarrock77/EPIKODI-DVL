import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/poster_grid.dart';
import 'package:salon_desktop/theme.dart';
import 'package:salon_desktop/watch_marks.dart';

import 'fake_client.dart';

/// A grid of [first], 1000 px wide: four columns (on the TV screen of [useTvScreen]).
Widget grid(CataloguePage first, PageLoader load) => MaterialApp(
  theme: ThemeCatalog.shipped.defaultTheme.data,
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 1000,
        child: PosterGrid(
          first: first,
          load: load,
          icon: Icons.movie_outlined,
          headers: const {'Authorization': 'Bearer t0k'},
          onOpen: null,
        ),
      ),
    ),
  ),
);

/// [count] items named « [prefix] 1 » to « [prefix] [count] ».
List<CatalogueItem> named(String prefix, int count) => [
  for (var i = 1; i <= count; i++) CatalogueItem(id: i, title: '$prefix $i'),
];

Future<CataloguePage> neverAsked({required int offset, required int limit}) =>
    throw StateError('no page should be asked');

String? focusedLabel() => FocusManager.instance.primaryFocus?.debugLabel;

void main() {
  testWidgets(
    'a page answered after the library was read again is dropped, and does not end the newer request',
    (tester) async {
      useTvScreen(tester);
      final answers = <Completer<CataloguePage>>[];
      Future<CataloguePage> load({required int offset, required int limit}) {
        final answer = Completer<CataloguePage>();
        answers.add(answer);
        return answer.future;
      }

      // Two items of 30 known: the rest of the first page is asked.
      await tester.pumpWidget(grid(CataloguePage(named('Old', 2), 30), load));
      expect(answers, hasLength(1));

      // The library is read again while that page is on its way: the page is asked anew.
      await tester.pumpWidget(grid(CataloguePage(named('New', 2), 30), load));
      expect(answers, hasLength(2));

      answers[0].complete(CataloguePage(named('Old', 30), 30));
      await tester.pump();
      expect(find.text('Old 3'), findsNothing);
      expect(find.text('New 1'), findsOneWidget);
      expect(
        answers,
        hasLength(2),
      ); // the newer request is still the one in flight

      answers[1].complete(CataloguePage(named('New', 30), 30));
      await tester.pump();
      expect(find.text('New 3'), findsOneWidget);
    },
    variant: windows,
  );

  testWidgets(
    'when the list read again is shorter than the focused poster, the focus goes to the last one',
    (tester) async {
      useTvScreen(tester);
      await tester.pumpWidget(
        grid(CataloguePage(named('Movie', 8), 8), neverAsked),
      );
      await tester.pumpAndSettle();
      // Through 0, 4, 5, 6 and 7: poster 2 was never focused, so only the grid can send the focus
      // there (Flutter would give it back to poster 0, the last one focused that remains).
      for (final key in [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowRight,
      ]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }
      expect(focusedLabel(), 'Poster 7');

      await tester.pumpWidget(
        grid(CataloguePage(named('Movie', 3), 3), neverAsked),
      );
      await tester.pumpAndSettle();
      expect(focusedLabel(), 'Poster 2');
    },
    variant: windows,
  );

  testWidgets(
    'a page that failed is written on its posters, with an icon, at a readable contrast',
    (tester) async {
      useTvScreen(tester);
      Future<CataloguePage> fails({required int offset, required int limit}) =>
          Future.error(DaemonException('the daemon is busy'));
      await tester.pumpWidget(
        grid(CataloguePage(named('Movie', 2), 30), fails),
      );
      await tester.pump();

      expect(find.text('Not loaded'), findsWidgets);
      expect(find.text('Focus it to try again'), findsWidgets);
      expect(find.byIcon(Icons.error_outline), findsWidgets);
      final color = ThemeCatalog.shipped.defaultTheme.color;
      final box = color(ColorRole.surface2);
      expect(contrast(color(ColorRole.text), box), greaterThanOrEqualTo(4.5));
      expect(
        contrast(color(ColorRole.textSecondary), box),
        greaterThanOrEqualTo(4.5),
      );
      expect(contrast(color(ColorRole.error), box), greaterThanOrEqualTo(3));
    },
    variant: windows,
  );

  testWidgets(
    'a poster shows and says its state: not started, in progress with the time left, or watched',
    (tester) async {
      useTvScreen(tester);
      final semantics = tester.ensureSemantics();
      const items = [
        CatalogueItem(id: 1, title: 'Fresh', year: 2020),
        CatalogueItem(
          id: 2,
          title: 'Half',
          progress: WatchProgress(
            resumeAt: Duration(minutes: 2),
            duration: Duration(minutes: 11),
          ),
        ),
        CatalogueItem(
          id: 3,
          title: 'Done',
          progress: WatchProgress(watched: true),
        ),
      ];
      await tester.pumpWidget(grid(const CataloguePage(items, 3), neverAsked));
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Fresh, 2020, 1 of 3'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Half, in progress, 9 minutes left, 2 of 3'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Done, watched, 3 of 3'), findsOneWidget);

      Finder on(String title, Finder what) => find.descendant(
        of: find.widgetWithText(Poster, title),
        matching: what,
      );
      // Each mark is an icon and a word, never a colour alone.
      expect(on('Fresh', find.byType(WatchBadge)), findsNothing);
      expect(on('Half', find.text('Started')), findsOneWidget);
      expect(
        on('Half', find.byIcon(Icons.play_circle_outline)),
        findsOneWidget,
      );
      expect(on('Done', find.text('Watched')), findsOneWidget);
      expect(on('Done', find.byIcon(Icons.check)), findsOneWidget);
      // The bar of the part watched: 2 min out of 11, only on the started one.
      final bars = tester.widgetList<FractionallySizedBox>(
        find.byType(FractionallySizedBox),
      );
      expect(bars.map((bar) => bar.widthFactor), [2 / 11]);
      semantics.dispose();
    },
    variant: windows,
  );

  test(
    'the marks read at 4.5:1 or more on a light poster and on a dark one',
    () {
      final color = ThemeCatalog.shipped.defaultTheme.color;
      for (final poster in [Colors.white, Colors.black]) {
        final backing = Color.alphaBlend(color(ColorRole.scrim), poster);
        expect(
          contrast(color(ColorRole.playerText), backing),
          greaterThanOrEqualTo(4.5),
        );
      }
    },
  );
}
