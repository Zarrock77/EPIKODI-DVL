import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/canvas.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/poster_grid.dart';
import 'package:salon_desktop/theme.dart';

import 'fake_client.dart';
import 'fake_images.dart';

const url = 'http://daemon/images/3?size=thumb';
const alien = CatalogueItem(id: 1, title: 'Alien', year: 1979, poster: url);

Widget grid(CataloguePage first) => MaterialApp(
  theme: ThemeCatalog.shipped.defaultTheme.data,
  home: Scaffold(
    body: PosterGrid(
      first: first,
      load: ({required offset, required limit}) => throw StateError('one page'),
      icon: Icons.movie_outlined,
      headers: const {'Authorization': 'Bearer t0k'},
      onOpen: null,
    ),
  ),
);

/// The picture drawn on the poster; null while there is none (the gradient shows).
ui.Image? picture(WidgetTester tester) {
  final drawn = find.byType(RawImage);
  return drawn.evaluate().isEmpty ? null : tester.widget<RawImage>(drawn).image;
}

void main() {
  testWidgets(
    'a poster shows its image, asked with the token and decoded at the size shown; the spoken label stays the same',
    (tester) => FakeImages.serve(tester, (images) async {
      useTvScreen(tester);
      final semantics = tester.ensureSemantics();
      images.held = Completer<void>();
      await tester.pumpWidget(grid(const CataloguePage([alien], 1)));
      await FakeImages.settle(tester);

      // On its way: the gradient, its icon and the title.
      expect(picture(tester), isNull);
      expect(find.byIcon(Icons.movie_outlined), findsOneWidget);
      expect(find.text('Alien'), findsOneWidget);

      images.held!.complete();
      await FakeImages.settle(tester);

      expect(images.asked, [url]);
      expect(images.headers, {'Authorization': 'Bearer t0k'});
      // 185 wide as sent, 176 on this screen.
      expect(picture(tester)!.width, PosterMeasures.width);
      expect(find.text('Alien'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Alien, 1979, 1 of 1')),
        isSemantics(isButton: true, isImage: false),
      );
      semantics.dispose();
    }),
    variant: windows,
  );

  testWidgets(
    'on a 720p screen the image is decoded smaller',
    (tester) => FakeImages.serve(tester, (images) async {
      tester.view
        ..physicalSize = const Size(1280, 720)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData.fromView(tester.view),
          child: TvCanvas(child: grid(const CataloguePage([alien], 1))),
        ),
      );
      await FakeImages.settle(tester);

      expect(
        picture(tester)!.width,
        (PosterMeasures.width * 720 / 1080).ceil(),
      );
    }),
    variant: windows,
  );

  testWidgets(
    'without an image, nothing is asked and the gradient shows',
    (tester) => FakeImages.serve(tester, (images) async {
      useTvScreen(tester);
      await tester.pumpWidget(
        grid(const CataloguePage([CatalogueItem(id: 1, title: 'Alien')], 1)),
      );
      await FakeImages.settle(tester);

      expect(images.asked, isEmpty);
      expect(picture(tester), isNull);
      expect(find.byIcon(Icons.movie_outlined), findsOneWidget);
    }),
    variant: windows,
  );

  testWidgets(
    'an image that cannot be loaded leaves the gradient, and is asked again when the library is read again',
    (tester) => FakeImages.serve(tester, (images) async {
      useTvScreen(tester);
      images.missing = true;
      await tester.pumpWidget(grid(const CataloguePage([alien], 1)));
      await FakeImages.settle(tester);

      expect(images.asked, hasLength(1));
      expect(picture(tester), isNull);
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.movie_outlined), findsOneWidget);
      expect(find.text('Alien'), findsOneWidget);

      images.missing = false; // the daemon downloaded it meanwhile
      await tester.pumpWidget(grid(CataloguePage(List.of([alien]), 1)));
      await FakeImages.settle(tester);

      expect(images.asked, hasLength(2));
      expect(picture(tester), isNotNull);
    }),
    variant: windows,
  );

  // The lightest picture there can be, under the longest title, at its highest with a progress bar.
  for (final (name, size) in const [
    ('a grid', Size(PosterMeasures.width, PosterMeasures.height)),
    ('a row', Size(PosterMeasures.rowWidth, PosterMeasures.rowHeight)),
  ]) {
    testWidgets(
      'the title reads at 4.5:1 or more over a white image, in $name',
      (tester) => FakeImages.serve(tester, (images) async {
        useTvScreen(tester);
        const title = 'A long title that takes two whole lines';
        final boundary = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeCatalog.shipped.defaultTheme.data,
            home: Center(
              child: RepaintBoundary(
                key: boundary,
                child: SizedBox.fromSize(
                  size: size,
                  child: Poster(
                    title: title,
                    icon: Icons.movie_outlined,
                    image: url,
                    size: size,
                    progress: const WatchProgress(
                      resumeAt: Duration(minutes: 2),
                      duration: Duration(minutes: 11),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await FakeImages.settle(tester);
        expect(picture(tester), isNotNull);

        final box =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final pixels = (await tester.runAsync(() async {
          final shot = await box.toImage();
          return shot.toByteData();
        }))!;
        final text = tester.getRect(find.text(title));
        expect(text.height, greaterThan(50)); // two lines
        final top = (text.top - tester.getRect(find.byKey(boundary)).top)
            .floor();
        // Beside the text: the veil over the picture, which is the same all along a line.
        const x = PosterMeasures.titleInset ~/ 2;
        final at = (top * size.width.toInt() + x) * 4;
        final behind = Color.fromARGB(
          255,
          pixels.getUint8(at),
          pixels.getUint8(at + 1),
          pixels.getUint8(at + 2),
        );
        final ink = ThemeCatalog.shipped.defaultTheme.color(
          ColorRole.playerText,
        );
        expect(contrast(ink, behind), greaterThanOrEqualTo(4.5));
      }),
      variant: windows,
    );
  }
}
