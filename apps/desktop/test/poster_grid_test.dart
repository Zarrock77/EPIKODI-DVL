import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/poster_grid.dart';

import 'daemon_gate_test.dart' show contrast;
import 'fake_client.dart';

/// A grid of [first], 1000 px wide: four columns (on the TV screen of [useTvScreen]).
Widget grid(CataloguePage first, PageLoader load) => MaterialApp(
  theme: appTheme,
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 1000,
        child: PosterGrid(
          first: first,
          load: load,
          icon: Icons.movie_outlined,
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
      final colors = appTheme.colorScheme;
      expect(
        contrast(colors.onSurface, colors.surfaceContainerHigh),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(colors.onSurfaceVariant, colors.surfaceContainerHigh),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(colors.error, colors.surfaceContainerHigh),
        greaterThanOrEqualTo(3),
      );
    },
    variant: windows,
  );
}
