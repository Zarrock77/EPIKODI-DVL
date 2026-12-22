import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/connection/daemon_session.dart';
import 'package:salon_mobile/connection/track_names.dart';
import 'package:salon_mobile/screens/remote_controls.dart';

import 'fakes.dart';

/// The controls on a session whose socket the test drives.
class _Tv {
  _Tv(this.tester);

  final WidgetTester tester;
  final socket = FakeSocket();
  final daemon = FakeDaemon({
    'POST /player/audio-track': (_) => reply({'status': 'sent'}),
    'POST /player/subtitles': (_) => reply({'status': 'sent'}),
  });
  late final session = DaemonSession(
    salon,
    'saved',
    httpAdapter: daemon,
    openSocket: (_, _) async => socket,
  );
  int _seq = 0;

  Future<void> pump([Map<String, Object?>? playback]) async {
    await tester.pumpWidget(
      themed(Scaffold(body: RemoteControls(session: session))),
    );
    session.player.start();
    addTearDown(session.player.stop);
    await send('snapshot', {
      'player_connected': true,
      'playback': playback,
      'volume': null,
    });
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
    await tester.pumpAndSettle();
  }

  Future<void> open(String button) async {
    await tester.ensureVisible(find.bySemanticsLabel(button));
    await tester.tap(find.bySemanticsLabel(button));
    await tester.pumpAndSettle();
  }

  List<Object?> sent(String path) => [
    for (final request in daemon.requests)
      if (request.uri.path == path) request.data,
  ];
}

Map<String, Object?> _tracks({
  String audioId = '1',
  String? subtitleId,
  int audio = 2,
  int subtitles = 1,
}) => {
  'audio': [
    {'id': '1', 'language': 'eng', 'title': null},
    {'id': '2', 'language': null, 'title': 'Commentary'},
  ].take(audio).toList(),
  'subtitles': [
    {'id': '3', 'language': 'fre', 'title': 'French'},
  ].take(subtitles).toList(),
  'audio_id': audioId,
  'subtitle_id': subtitleId,
};

Map<String, Object?> _film([Map<String, Object?>? tracks]) => {
  'media_id': '1',
  'title': 'Spring',
  'kind': 'movie',
  'position_ms': 0,
  'duration_ms': 888000,
  'playing': true,
  'tracks': tracks ?? _tracks(),
};

ListTile _row(WidgetTester tester, String name) =>
    tester.widget(find.widgetWithText(ListTile, name));

void main() {
  testWidgets('the audio tracks by name, the mark following the TV', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final tv = _Tv(tester);
    await tv.pump(_film());

    await tv.open('Audio');
    expect(_row(tester, 'English').selected, isTrue);
    expect(
      tester.getSemantics(find.widgetWithText(ListTile, 'English')),
      isSemantics(isSelected: true, hasTapAction: true),
    );

    await tester.tap(find.text('Track 2 · Commentary'));
    await tester.pumpAndSettle();
    expect(tv.sent('/player/audio-track'), [
      {'id': '2'},
    ]);
    expect(_row(tester, 'English').selected, isTrue); // the TV has not said yet

    await tv.send('playback.tracks', _tracks(audioId: '2'));
    expect(_row(tester, 'English').selected, isFalse);
    expect(_row(tester, 'Track 2 · Commentary').selected, isTrue);
    handle.dispose();
  });

  testWidgets('subtitles start with None, and None turns them off', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final tv = _Tv(tester);
    await tv.pump(_film(_tracks(subtitleId: '3')));

    await tv.open('Subtitles');
    final names = [
      for (final row in tester.widgetList<ListTile>(find.byType(ListTile)))
        (row.title! as Text).data,
    ];
    expect(names, ['None', 'French']);
    expect(_row(tester, 'French').selected, isTrue);

    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();
    expect(tv.sent('/player/subtitles'), [
      {'id': null},
    ]);
    handle.dispose();
  });

  testWidgets('a single audio track and no subtitles say why', (tester) async {
    final handle = tester.ensureSemantics();
    final tv = _Tv(tester);
    await tv.pump(_film(_tracks(audio: 1, subtitles: 0)));

    await tv.open('Audio');
    expect(find.text('There is no other audio track.'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tv.open('Subtitles');
    expect(find.text('There are no subtitles for this video.'), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
    handle.dispose();
  });

  testWidgets('nothing playing says why and stays open', (tester) async {
    final handle = tester.ensureSemantics();
    final tv = _Tv(tester);
    await tv.pump();

    await tv.open('Audio');
    expect(find.text('Nothing is playing on the TV.'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the list closes when the film stops', (tester) async {
    final handle = tester.ensureSemantics();
    final tv = _Tv(tester);
    await tv.pump(_film());
    await tv.open('Audio');

    await tv.send('playback.stopped', {'reason': 'stopped', 'position_ms': 0});

    expect(find.text('Close'), findsNothing);
    handle.dispose();
  });

  testWidgets('a film that stops while the list closes keeps the remote', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final tv = _Tv(tester);
    await tv.pump(_film());
    await tv.open('Audio');

    await tester.tap(find.text('Close'));
    await tester.pump(const Duration(milliseconds: 60));
    await tv.send('playback.stopped', {'reason': 'stopped', 'position_ms': 0});

    expect(find.text('Audio'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the list is readable at 200 % with 48 dp rows', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 740)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final handle = tester.ensureSemantics();
    final tv = _Tv(tester);
    await tv.pump(_film());

    await tv.open('Audio');

    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  testWidgets('Play/Pause says which of the two it will do', (tester) async {
    final handle = tester.ensureSemantics();
    final tv = _Tv(tester);
    await tv.pump(_film());
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);

    await tv.send('playback.paused', {'position_ms': 0});
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
    handle.dispose();
  });

  test('a track is named by its language, its title, else its number', () {
    expect(languageName('fre'), 'French');
    expect(languageName('und'), isNull);
    expect(languageName('tlh'), 'tlh');
  });
}
