import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/canvas.dart';

void main() {
  /// Lays a box that fills the canvas out in a window of [window] pixels; returns its size on the
  /// screen and the size the widgets inside see.
  Future<(Size, Size)> layOut(WidgetTester tester, Size window) async {
    tester.view.physicalSize = window;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late Size inside;
    final box = GlobalKey();
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData.fromView(tester.view),
        child: TvCanvas(
          child: Builder(
            builder: (context) {
              inside = MediaQuery.sizeOf(context);
              return SizedBox.expand(key: box);
            },
          ),
        ),
      ),
    );
    return (tester.getRect(find.byKey(box)).size, inside);
  }

  final windows = {
    '1080p': (const Size(1920, 1080), const Size(1920, 1080)),
    '720p': (const Size(1280, 720), const Size(1920, 1080)),
    '4K': (const Size(3840, 2160), const Size(1920, 1080)),
    // Another ratio keeps the height of 1080; the width follows.
    'a square window': (const Size(1080, 1080), const Size(1080, 1080)),
  };
  for (final MapEntry(key: name, value: (window, canvas)) in windows.entries) {
    testWidgets(
      '$name: the canvas is ${canvas.width} × ${canvas.height}, scaled to the window',
      (tester) async {
        final (onScreen, inside) = await layOut(tester, window);
        expect(inside, canvas);
        expect(onScreen, window);
      },
    );
  }

  testWidgets('text grows with the screen: 24 on the canvas is 48 in 4K', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(3840, 2160);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData.fromView(tester.view),
        child: const TvCanvas(
          child: Align(
            alignment: Alignment.topLeft,
            child: Text(
              'A',
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 24, height: 1),
            ),
          ),
        ),
      ),
    );
    expect(tester.getRect(find.text('A')).height, 48);
  });
}
