import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/player_link.dart';
import 'package:salon_desktop/player_page.dart';
import 'package:salon_desktop/subtitle_style.dart';

import 'fake_client.dart';
import 'player_overlay_test.dart' show listenToAnnouncements;

void main() {
  testWidgets(
    'a play command from the daemon opens the player, and a new one replaces it',
    (tester) async {
      final link = FakeLink();
      await pumpApp(
        tester,
        SalonApp(
          client: libraryClient(),
          link: link,
          playerBuilder: (media, url, _) =>
              Text('playing ${media.title} (${media.kind}) from $url'),
        ),
      );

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
    await pumpApp(tester, SalonApp(client: libraryClient(), link: link));
    expect(link.volumes, [(100, false)]);

    PlayerVolumeScope.of(tester.element(find.text('Home').first))
      ..setLevel(80)
      ..toggleMute();

    expect(link.volumes, [(100, false), (80, false), (80, true)]);
  }, variant: windows);

  testWidgets(
    'a volume from the phone becomes the volume of the app, is reported and is announced',
    (tester) async {
      final link = FakeLink();
      await pumpApp(tester, SalonApp(client: libraryClient(), link: link));
      final announced = listenToAnnouncements(tester);

      for (final (level, muted) in [
        (40, false),
        (40, true),
        (40, false),
        (35, false),
      ]) {
        link.playbackController.add(VolumeCommand(level: level, muted: muted));
      }
      await tester.pump();

      final volume = PlayerVolumeScope.of(
        tester.element(find.text('Home').first),
      );
      expect((volume.level, volume.muted), (35, false));
      expect(link.volumes, [
        (100, false),
        (40, false),
        (40, true),
        (40, false),
        (35, false),
      ]);
      // The words the keyboard keys give for the same change.
      expect(announced, [
        'Volume 40 %',
        'Muted',
        'Sound on, volume 40 %',
        'Volume 35 %',
      ]);
    },
    variant: windows,
  );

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

  test('the player of a video on a website never gets the token', () {
    final client = FakeClient();
    PlayerPage page(String url) => playerPageFor(
      client,
      const NowPlaying(title: 'x', kind: 'movie', mediaId: '1'),
      url,
      subtitleStyle: ValueNotifier(const SubtitleStyle()),
    );

    expect(page('https://videos.example.org/a.mp4').headers, isNull);
    expect(
      page('http://192.168.1.10:8000/sources/s1/stream?path=a.mp4').headers,
      {'Authorization': 'Bearer t0k'},
    );
  });
}
