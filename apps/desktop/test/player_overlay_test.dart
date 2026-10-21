import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/home_page.dart';
import 'package:salon_desktop/player_page.dart';

Future<void> show(
  WidgetTester tester, {
  bool playing = false,
  Duration duration = const Duration(minutes: 90),
  VoidCallback? onPlayPause,
  ValueChanged<Duration>? onSeek,
  VoidCallback? onBack,
}) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlayerOverlay(
            title: 'Big Buck Bunny',
            playing: playing,
            position: const Duration(seconds: 65),
            duration: duration,
            onPlayPause: onPlayPause ?? () {},
            onSeek: onSeek ?? (_) {},
            onBack: onBack ?? () {},
          ),
        ),
      ),
    );

void main() {
  testWidgets('shows the title, the times and the action matching the state', (tester) async {
    await show(tester);

    expect(find.text('Big Buck Bunny'), findsOneWidget);
    expect(find.text('01:05'), findsOneWidget);
    expect(find.text('1:30:00'), findsOneWidget);
    expect(find.byTooltip('Play'), findsOneWidget);

    await show(tester, playing: true);
    expect(find.byTooltip('Pause'), findsOneWidget);
  });

  testWidgets('buttons call back, and are named for screen readers', (tester) async {
    final semantics = tester.ensureSemantics();
    var toggled = 0;
    var left = 0;
    await show(tester, onPlayPause: () => toggled++, onBack: () => left++);

    // IconButton exposes its tooltip as the spoken name.
    for (final name in ['Play', 'Back to the library']) {
      final data = tester.getSemantics(find.byTooltip(name)).getSemanticsData();
      expect(data.tooltip, name);
      expect(data.flagsCollection.isButton, isTrue);
    }
    await tester.tap(find.byTooltip('Play'));
    await tester.tap(find.byTooltip('Back to the library'));

    expect([toggled, left], [1, 1]);
    semantics.dispose();
  });

  testWidgets('the back button has the focus at start and a visible ring', (tester) async {
    await show(tester);
    await tester.pump();

    final back = tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.arrow_back));
    expect(back.autofocus, isTrue);
    final side = back.style!.side!.resolve({WidgetState.focused})!;
    expect(side.width, 4);
  });

  testWidgets('the seek bar reports the chosen position', (tester) async {
    Duration? sought;
    await show(tester, onSeek: (d) => sought = d);

    await tester.tap(find.byType(Slider));

    expect(sought, isNotNull);
    expect(sought, isNot(Duration.zero));
  });

  testWidgets('the seek bar is disabled while the duration is unknown', (tester) async {
    await show(tester, duration: Duration.zero);

    expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
  });

  test('playableUrl joins the source URL and the scanned path, encoded', () {
    expect(
      playableUrl('http://nas:8080/media/', '/Films/Big Buck Bunny.mkv'),
      'http://nas:8080/media/Films/Big%20Buck%20Bunny.mkv',
    );
  });
}
