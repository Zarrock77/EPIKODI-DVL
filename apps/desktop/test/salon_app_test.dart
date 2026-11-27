import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/player_link.dart';
import 'package:salon_desktop/player_page.dart';

import 'fake_client.dart';

void main() {
  testWidgets(
    'a play command from the daemon opens the player, and a new one replaces it',
    (tester) async {
      final link = FakeLink();
      useTvScreen(tester);
      await tester.pumpWidget(
        SalonApp(
          client: libraryClient(),
          link: link,
          playerBuilder: (media, url, _) =>
              Text('playing ${media.title} (${media.kind}) from $url'),
        ),
      );
      await tester.pumpAndSettle();

      link.controller.add(
        const PlayCommand(url: 'http://nas/a.mp4', title: 'A'),
      );
      await tester.pumpAndSettle();
      // A command is a media from outside the library: no media id, kind « video ».
      expect(
        find.text('playing A (video) from http://nas/a.mp4'),
        findsOneWidget,
      );

      link.controller.add(
        const PlayCommand(url: 'http://nas/b.mp4', title: 'B'),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('playing B (video) from http://nas/b.mp4'),
        findsOneWidget,
      );
      expect(find.textContaining('playing A'), findsNothing);

      // One back gets to the app shell: the first video was not left under the second one.
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      expect(navigator.canPop(), isTrue);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(navigator.canPop(), isFalse);
      expect(find.text('Home'), findsWidgets);
    },
    variant: windows,
  );

  testWidgets('the app reports its volume at start and on each change', (
    tester,
  ) async {
    final link = FakeLink();
    useTvScreen(tester);
    await tester.pumpWidget(SalonApp(client: libraryClient(), link: link));
    await tester.pumpAndSettle();
    expect(link.volumes, [(100, false)]);

    PlayerVolumeScope.of(tester.element(find.text('Home').first))
      ..setLevel(80)
      ..toggleMute();

    expect(link.volumes, [(100, false), (80, false), (80, true)]);
  }, variant: windows);

  test(
    'a play command gets the token only for a URL that points to the daemon',
    () {
      final client = FakeClient();
      const auth = {'Authorization': 'Bearer t0k'};

      expect(
        headersFor(
          client,
          'http://192.168.1.10:8000/sources/s1/stream?path=a.mp4',
        ),
        auth,
      );
      expect(headersFor(client, 'http://nas/a.mp4'), isNull);
      expect(
        headersFor(client, 'http://192.168.1.10:8000.evil.com/a.mp4'),
        isNull,
      );
      expect(headersFor(client, 'http://192.168.1.10:80001/a.mp4'), isNull);
      expect(headersFor(client, 'http://192.168.1.10/a.mp4'), isNull);
      expect(headersFor(client, 'https://192.168.1.10:8000/a.mp4'), isNull);
      expect(headersFor(client, 'not a url'), isNull);
    },
  );
}
