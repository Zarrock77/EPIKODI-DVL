import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/connection/daemon_session.dart';
import 'package:salon_mobile/widgets/now_playing_card.dart';

import 'fakes.dart';

/// The card on a session whose socket the test drives.
class _Tv {
  _Tv(this.tester);

  final WidgetTester tester;
  final socket = FakeSocket();
  late final session = DaemonSession(
    salon,
    'saved',
    httpAdapter: FakeDaemon(),
    openSocket: (_, _) async => socket,
  );
  int _seq = 0;

  Future<void> pump() async {
    await tester.pumpWidget(
      themed(Scaffold(body: NowPlayingCard(session: session))),
    );
    session.player.start();
    addTearDown(session.player.stop);
  }

  Future<void> send(
    String type, [
    Map<String, Object?> fields = const {},
  ]) async {
    socket.send({
      'type': type,
      'seq': type == 'snapshot' ? _seq : ++_seq,
      ...fields,
    });
    await tester.pump();
    await tester.pump();
  }

  Future<void> snapshot([
    Map<String, Object?>? playback,
    bool connected = true,
  ]) => send('snapshot', {
    'player_connected': connected,
    'playback': playback,
    'volume': null,
  });
}

Map<String, Object?> _spring({
  String title = 'Spring',
  int duration = 888000,
  String? artwork,
}) => {
  'media_id': '1',
  'title': title,
  'kind': 'movie',
  'position_ms': 372000,
  'duration_ms': duration,
  'playing': true,
  'artwork': artwork,
};

/// Counts the image requests, which all fail.
class _FailingImages {
  int requests = 0;
}

class _Client implements HttpClient {
  _Client(this._owner);

  final _FailingImages _owner;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    _owner.requests++;
    return _Request();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Request implements HttpClientRequest {
  @override
  HttpHeaders get headers => _Headers();

  @override
  Future<HttpClientResponse> close() async => _Response();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Headers implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Response implements HttpClientResponse {
  @override
  int get statusCode => HttpStatus.notFound;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Finder get _card =>
    find.bySemanticsLabel(RegExp('Spring|Nothing|closed|Reconn'));

void main() {
  testWidgets('each state is said in words', (tester) async {
    final tv = _Tv(tester);
    await tv.pump();
    expect(find.text('Reconnecting to the media center'), findsOneWidget);

    await tv.snapshot(null, false);
    expect(find.text('DVL is closed on the TV'), findsOneWidget);
    await tv.send('player.connected');
    expect(find.text('Nothing playing'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    await tv.send('playback.started', _spring()..remove('position_ms'));
    await tv.send('playback.position', {
      'position_ms': 372000,
      'duration_ms': 888000,
    });
    expect(find.text('Spring'), findsOneWidget);
    expect(find.text('Playing · 6:12 / 14:48'), findsOneWidget);
    await tv.send('playback.paused', {'position_ms': 3723000});
    expect(find.text('Paused · 1:02:03 / 14:48'), findsOneWidget);

    await tv.socket.close();
    await tester.pump();
    expect(find.text('Reconnecting · 1:02:03 / 14:48'), findsOneWidget);
    tv.session.player.stop();
  });

  testWidgets('one sentence; a new title is announced, not the position', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final tv = _Tv(tester);
    await tv.pump();
    await tv.snapshot(_spring());
    expect(
      tester.getSemantics(_card),
      isSemantics(label: 'Spring, playing', isLiveRegion: true),
    );

    await tv.send('playback.position', {
      'position_ms': 373000,
      'duration_ms': 888000,
    });
    expect(
      tester.getSemantics(_card),
      isSemantics(label: 'Spring, playing, 6:13 of 14:48', isLiveRegion: false),
    );
    handle.dispose();
  });

  testWidgets('no artwork: an icon; an artwork is read with the token', (
    tester,
  ) async {
    final tv = _Tv(tester);
    await tv.pump();
    await tv.snapshot(_spring());
    expect(find.byIcon(Icons.movie_outlined), findsOneWidget);
    expect(find.byType(Image), findsNothing);

    await tv.send('playback.started', _spring(artwork: '/images/7?size=thumb'));
    final image =
        tester.widget<Image>(find.byType(Image)).image as NetworkImage;
    expect(image.url, 'http://192.168.1.10:8000/images/7?size=thumb');
    expect(image.headers, {'Authorization': 'Bearer saved'});
    // The test binding answers 400: a missing image falls back on the icon.
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.movie_outlined), findsOneWidget);
  });

  testWidgets('no duration: no bar', (tester) async {
    final tv = _Tv(tester);
    await tv.pump();
    await tv.snapshot(_spring(duration: 0));

    expect(find.text('Playing · 6:12'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('a long title at 200 % is whole, with a readable contrast', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(360, 640)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final handle = tester.ensureSemantics();
    const title =
        'Spring, a very long title that goes on and on about a shepherd, her '
        'dog and the spirits of the mountain';
    final tv = _Tv(tester);
    await tv.pump();
    await tv.snapshot(_spring(title: title));

    expect(tester.takeException(), isNull);
    final text = tester.widget<Text>(find.text(title));
    expect(text.maxLines, isNull);
    expect(text.overflow, isNull);
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  testWidgets('a poster that failed is asked again after a reconnection', (
    tester,
  ) async {
    final images = _FailingImages();
    debugNetworkImageHttpClientProvider = () => _Client(images);
    final sockets = <FakeSocket>[];
    final session = DaemonSession(
      salon,
      'saved',
      httpAdapter: FakeDaemon(),
      openSocket: (_, _) async {
        sockets.add(
          FakeSocket()..send({
            'type': 'snapshot',
            'seq': 0,
            'player_connected': true,
            'playback': _spring(artwork: '/images/7?size=thumb'),
            'volume': null,
          }),
        );
        return sockets.last;
      },
    );
    await tester.pumpWidget(
      themed(Scaffold(body: NowPlayingCard(session: session))),
    );
    session.player.start();
    addTearDown(session.player.stop);
    await tester.pump();
    await tester.pump();
    expect(images.requests, 1); // refused

    await sockets.single.close(); // a cut: the link retries after 500 ms
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(sockets, hasLength(2));
    expect(images.requests, 2);
    debugNetworkImageHttpClientProvider =
        null; // the framework checks it before the tear-downs
  });
}
