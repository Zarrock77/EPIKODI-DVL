import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' show AudioTrack;
import 'package:salon_desktop/track_panel.dart';

import 'player_overlay_test.dart' show hasFocus, listenToAnnouncements, press;

const english = AudioTrack('1', null, 'eng', channelscount: 2);
const commentary = AudioTrack('2', 'Commentary', 'fre', channelscount: 6);
// Flagged by the file (libmpv's `visual-impaired`), with no word of it in its title.
const flagged = AudioTrack('3', null, 'eng', channelscount: 2);
// Not flagged, but named so.
const named = AudioTrack('4', 'English (Audio Description)', 'en');

/// The panel over a page, as the player opens it, with [audio]; the tracks chosen go to [chosen].
Future<void> open(
  WidgetTester tester,
  ValueNotifier<AudioTracks> audio, {
  List<String>? chosen,
}) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showTrackPanel(
            context,
            (_) => TrackPanel(
              audio: audio,
              onAudio: (track) {
                chosen?.add(track.id);
                // libmpv then reports the track it plays.
                audio.value = AudioTracks(
                  tracks: audio.value.tracks,
                  selectedId: track.id,
                  described: audio.value.described,
                );
              },
            ),
          ),
          child: const Text('Subtitles and audio'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Subtitles and audio'));
  await tester.pumpAndSettle();
}

Finder row(String text) => find.text(text);

void main() {
  group('the words of a track', () {
    test('the language is named from its ISO 639 code', () {
      expect(languageName('eng'), 'English');
      expect(languageName('en'), 'English');
      expect(languageName('fre'), 'French');
      expect(languageName('fra'), 'French');
      expect(languageName('pt-BR'), 'Portuguese');
      expect(languageName('ENG'), 'English');
      expect(languageName('tlh'), 'tlh'); // not listed: as written
      expect(languageName('und'), isNull); // undetermined
      expect(languageName(''), isNull);
      expect(languageName(null), isNull);
    });

    test('the channels are written as people say them', () {
      String? channels(int? count) =>
          channelsName(AudioTrack('1', null, null, channelscount: count));
      expect(
        [channels(1), channels(2), channels(6), channels(8), channels(3)],
        ['Mono', 'Stereo', '5.1', '7.1', '3 channels'],
      );
      expect(channels(null), isNull);
    });

    test('an audio description is found from its title', () {
      for (final title in [
        'Audio Description',
        'audiodescription',
        'Audio-description',
        'Described video',
        'Descriptive audio',
        'For the visually impaired',
        'English AD',
      ]) {
        expect(isDescriptionTitle(title), isTrue, reason: title);
      }
      for (final title in ['Commentary', 'Stereo', 'Headroom', 'Ad break']) {
        expect(isDescriptionTitle(title), isFalse, reason: title);
      }
      expect(isDescriptionTitle(null), isFalse);
    });

    test('language, title, channels and mark; the title only when it adds something', () {
      expect(describeAudioTrack(commentary, 2, description: false), (
        written: 'French · Commentary · 5.1',
        spoken: 'French, Commentary, 5.1',
      ));
      expect(
        describeAudioTrack(named, 4, description: true).written,
        'English · Audio description', // the title says nothing more
      );
      expect(
        describeAudioTrack(
          const AudioTrack('5', 'English', 'eng'),
          5,
          description: false,
        ).written,
        'English',
      );
      expect(
        describeAudioTrack(
          const AudioTrack('6', null, null, channelscount: 1),
          2,
          description: false,
        ).written,
        'Track 2 · Mono', // no language: its place in the list
      );
    });
  });

  testWidgets(
    'lists the tracks; the one that plays has a check and the focus',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final audio = ValueNotifier(
        const AudioTracks(tracks: [english, commentary], selectedId: '2'),
      );
      await open(tester, audio);

      expect(find.text('Subtitles and audio'), findsWidgets); // the title
      expect(row('English · Stereo'), findsOneWidget);
      expect(row('French · Commentary · 5.1'), findsOneWidget);
      expect(find.text('Audio description', findRichText: true), findsNothing);

      // Shown by a check icon, not by the colour alone, and told as selected.
      expect(
        find.descendant(
          of: find.ancestor(
            of: row('French · Commentary · 5.1'),
            matching: find.byType(Row),
          ),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(hasFocus(tester, row('French · Commentary · 5.1')), isTrue);

      // The row is one node: the check and the text are not read apart.
      expect(
        tester.getSemantics(row('French · Commentary · 5.1')),
        isSemantics(
          label: 'French, Commentary, 5.1, 2 of 2',
          isButton: true,
          isSelected: true,
          isFocused: true,
        ),
      );
      expect(
        tester.getSemantics(row('English · Stereo')),
        isSemantics(label: 'English, Stereo, 1 of 2', isSelected: false),
      );
      semantics.dispose();
    },
  );

  testWidgets('choosing a track plays it, marks it and announces it', (
    tester,
  ) async {
    final announced = listenToAnnouncements(tester);
    final chosen = <String>[];
    final audio = ValueNotifier(
      const AudioTracks(tracks: [english, commentary], selectedId: '2'),
    );
    await open(tester, audio, chosen: chosen);

    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(hasFocus(tester, row('English · Stereo')), isTrue);
    await press(tester, LogicalKeyboardKey.enter);

    expect(chosen, ['1']);
    expect(announced, ['Audio: English, Stereo']);
    expect(find.byType(TrackPanel), findsOneWidget); // it stays open
    expect(
      find.descendant(
        of: find.ancestor(
          of: row('English · Stereo'),
          matching: find.byType(Row),
        ),
        matching: find.byIcon(Icons.check),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'audio descriptions are marked, from the flag of the file or the title',
    (tester) async {
      final announced = listenToAnnouncements(tester);
      final audio = ValueNotifier(
        const AudioTracks(
          tracks: [english, flagged, named],
          selectedId: '1',
          described: {'3'},
        ),
      );
      await open(tester, audio);

      expect(row('English · Stereo'), findsOneWidget); // not one
      expect(row('English · Stereo · Audio description'), findsOneWidget);
      expect(row('English · Audio description'), findsOneWidget);

      await tester.tap(row('English · Stereo · Audio description'));
      await tester.pump();
      expect(announced, ['Audio: English, Stereo, Audio description']);
    },
  );

  testWidgets('with no track playing, the focus starts on the first one', (
    tester,
  ) async {
    final audio = ValueNotifier(
      const AudioTracks(tracks: [english, commentary]),
    );
    await open(tester, audio);

    expect(hasFocus(tester, row('English · Stereo')), isTrue);
    expect(find.byIcon(Icons.check), findsNothing);
  });

  testWidgets('a media with no audio says so', (tester) async {
    await open(tester, ValueNotifier(const AudioTracks()));

    expect(find.text('This media has no audio track.'), findsOneWidget);
  });

  testWidgets('follows the tracks while it is open', (tester) async {
    final audio = ValueNotifier(const AudioTracks(tracks: [english]));
    await open(tester, audio);

    audio.value = const AudioTracks(
      tracks: [english, commentary],
      selectedId: '2',
    );
    await tester.pump();

    expect(row('French · Commentary · 5.1'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
  });

  testWidgets('Back closes it, and the focus goes back to its button', (
    tester,
  ) async {
    await open(
      tester,
      ValueNotifier(const AudioTracks(tracks: [english], selectedId: '1')),
    );

    // The app's Back is Escape; the dialog closes on it by itself.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.byType(TrackPanel), findsNothing);
    expect(hasFocus(tester, find.text('Subtitles and audio')), isTrue);
  });
}
