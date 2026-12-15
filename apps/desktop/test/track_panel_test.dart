import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' show AudioTrack, SubtitleTrack;
import 'package:salon_desktop/daemon_client.dart' show SubtitleFile;
import 'package:salon_desktop/track_panel.dart';

import 'player_overlay_test.dart' show hasFocus, listenToAnnouncements, press;
import 'semantics_check.dart';

const english = AudioTrack('1', null, 'eng', channelscount: 2);
const commentary = AudioTrack('2', 'Commentary', 'fre', channelscount: 6);
// Flagged by the file (libmpv's `visual-impaired`), with no word of it in its title.
const flagged = AudioTrack('3', null, 'eng', channelscount: 2);
// Not flagged, but named so.
const named = AudioTrack('4', 'English (Audio Description)', 'en');

// Inside the media.
const frenchSubtitles = SubtitleTrack('1', null, 'fre');
const signs = SubtitleTrack('2', 'Signs', 'eng');
// Next to the video, from the daemon.
const englishFile = SubtitleFile(
  id: 7,
  fileName: 'Tears of Steel (2012).en.srt',
  url: 'http://192.168.1.10:8000/sources/s1/stream?path=a.en.srt',
  language: 'en',
);
const frenchFile = SubtitleFile(
  id: 10,
  fileName: 'Tears of Steel (2012).fr.srt',
  url: 'http://192.168.1.10:8000/sources/s1/stream?path=a.fr.srt',
  language: 'fr',
);
const forcedFile = SubtitleFile(
  id: 8,
  fileName: 'Tears of Steel (2012).fr.forced.srt',
  url: 'http://192.168.1.10:8000/sources/s1/stream?path=a.fr.forced.srt',
  language: 'fr',
  forced: true,
);

/// The panel over a page, as the player opens it. The choices go to [chosen]; an audio choice and a
/// delay are then reported back as the player does. [answer] is what came of a choice of subtitles;
/// null: applied.
Future<void> open(
  WidgetTester tester, {
  ValueNotifier<AudioTracks>? audio,
  ValueNotifier<SubtitleTracks>? subtitles,
  ValueNotifier<Duration>? delay,
  List<String>? chosen,
  Future<bool?> Function()? answer,
}) async {
  final audioTracks = audio ?? ValueNotifier(const AudioTracks());
  final subtitleDelay = delay ?? ValueNotifier(Duration.zero);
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
              subtitles: subtitles ?? ValueNotifier(const SubtitleTracks()),
              audio: audioTracks,
              delay: subtitleDelay,
              onSubtitles: (choice) async {
                chosen?.add(switch (choice) {
                  SubtitlesOff() => 'off',
                  EmbeddedSubtitles(:final track) => 'track ${track.id}',
                  ExternalSubtitles(:final file) => 'file ${file.id}',
                });
                return answer == null ? true : await answer();
              },
              onAudio: (track) {
                chosen?.add('audio ${track.id}');
                audioTracks.value = AudioTracks(
                  tracks: audioTracks.value.tracks,
                  selectedId: track.id,
                  described: audioTracks.value.described,
                );
              },
              onDelay: (value) {
                chosen?.add('delay ${value.inMilliseconds}');
                subtitleDelay.value = value;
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

/// Whether the row written [text] has the check icon.
bool checked(String text) => find
    .descendant(
      of: find.ancestor(of: row(text), matching: find.byType(Row)).first,
      matching: find.byIcon(Icons.check),
    )
    .evaluate()
    .isNotEmpty;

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

    test('audio: language, title, channels and mark; the title only when it adds something', () {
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

    test('subtitles: language and title, or a file with its flags', () {
      expect(describeEmbeddedSubtitles(signs, 2), (
        written: 'English · Signs',
        spoken: 'English, Signs',
      ));
      expect(
        describeEmbeddedSubtitles(
          const SubtitleTrack('3', null, null),
          3,
        ).written,
        'Track 3',
      );
      expect(describeSubtitleFile(englishFile), (
        written: 'English',
        spoken: 'English',
      ));
      expect(describeSubtitleFile(forcedFile).written, 'French · Forced');
      expect(
        describeSubtitleFile(
          const SubtitleFile(
            id: 9,
            fileName: 'Tears of Steel (2012).srt',
            url: 'http://x/y',
            hearingImpaired: true,
          ),
        ).written,
        'Tears of Steel (2012).srt · Hearing impaired',
      );
    });

    test('« External file » only tells a file from a track of the media that reads the same', () {
      expect(describeSubtitleFile(englishFile, inTheMedia: {'English'}), (
        written: 'English · External file',
        spoken: 'English, External file',
      ));
      expect(
        describeSubtitleFile(
          forcedFile,
          inTheMedia: {'French · Forced'},
        ).written,
        'French · External file · Forced',
      );
      // A forced file and a full track of the same language already differ.
      expect(
        describeSubtitleFile(forcedFile, inTheMedia: {'French'}).written,
        'French · Forced',
      );
      expect(
        describeSubtitleFile(
          englishFile,
          inTheMedia: {'English · Signs'},
        ).written,
        'English',
      );
    });

    test(
      'the subtitles shown: off, a track of the media, or a loaded file',
      () {
        const tracks = SubtitleTracks(
          embedded: [frenchSubtitles],
          files: [englishFile],
          loaded: {7: '3'},
        );
        expect(tracks.selected, isA<SubtitlesOff>());
        expect(
          const SubtitleTracks(
            embedded: [frenchSubtitles],
            files: [englishFile],
            selectedId: '1',
            loaded: {7: '3'},
          ).selected,
          isA<EmbeddedSubtitles>(),
        );
        final file = const SubtitleTracks(
          embedded: [frenchSubtitles],
          files: [englishFile],
          selectedId: '3',
          loaded: {7: '3'},
        ).selected;
        expect(file, isA<ExternalSubtitles>());
        expect((file as ExternalSubtitles).file.id, 7);
      },
    );
  });

  group('subtitles', () {
    testWidgets(
      'Off, the tracks of the media, then the files; what is shown has a check and the focus',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await open(
          tester,
          subtitles: ValueNotifier(
            const SubtitleTracks(
              embedded: [frenchSubtitles, signs],
              files: [englishFile, forcedFile],
              selectedId: '2',
            ),
          ),
        );

        final rows = [
          'Off',
          'French',
          'English · Signs',
          'English',
          'French · Forced',
        ];
        final tops = [for (final text in rows) tester.getTopLeft(row(text)).dy];
        expect(tops, [...tops]..sort()); // in this order, top to bottom
        expect(rows.where(checked), ['English · Signs']);
        expect(hasFocus(tester, row('English · Signs')), isTrue);

        expect(
          tester.getSemantics(row('English · Signs')),
          isSemantics(
            label: 'English, Signs, 3 of 5',
            isButton: true,
            isSelected: true,
            isFocused: true,
          ),
        );
        expect(
          tester.getSemantics(row('Off')),
          isSemantics(label: 'Off, 1 of 5', isSelected: false),
        );
        expect(
          tester.getSemantics(row('French · Forced')),
          isSemantics(label: 'French, Forced, 5 of 5', isSelected: false),
        );
        expectReadableFocus(tester); // and « This media has no audio track. »
        semantics.dispose();
      },
    );

    testWidgets(
      'a file in the language of a track of the media says « External file », on screen and spoken',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final announced = listenToAnnouncements(tester);
        await open(
          tester,
          subtitles: ValueNotifier(
            const SubtitleTracks(
              embedded: [frenchSubtitles, signs],
              files: [englishFile, frenchFile],
            ),
          ),
        );

        // English · Signs and English already differ; French and French do not.
        for (final text in [
          'French',
          'English · Signs',
          'English',
          'French · External file',
        ]) {
          expect(row(text), findsOneWidget, reason: text);
        }
        expect(
          tester.getSemantics(row('French · External file')),
          isSemantics(label: 'French, External file, 5 of 5', isButton: true),
        );
        await tester.tap(row('French · External file'));
        await tester.pump();
        expect(announced, ['Subtitles: French, External file']);
        semantics.dispose();
      },
    );

    testWidgets('with no subtitles shown, Off has the check and the focus', (
      tester,
    ) async {
      await open(
        tester,
        subtitles: ValueNotifier(
          const SubtitleTracks(embedded: [frenchSubtitles]),
        ),
        audio: ValueNotifier(
          const AudioTracks(tracks: [english], selectedId: '1'),
        ),
      );

      expect(checked('Off'), isTrue);
      expect(hasFocus(tester, row('Off')), isTrue);
    });

    testWidgets('a choice calls back and is announced; Off too', (
      tester,
    ) async {
      final announced = listenToAnnouncements(tester);
      final chosen = <String>[];
      await open(
        tester,
        subtitles: ValueNotifier(
          const SubtitleTracks(
            embedded: [frenchSubtitles],
            files: [englishFile],
          ),
        ),
        chosen: chosen,
      );

      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(hasFocus(tester, row('English')), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      await tester.tap(row('French'));
      await tester.tap(row('Off'));
      await tester.pump();

      expect(chosen, ['file 7', 'track 1', 'off']);
      expect(announced, [
        'Subtitles: English',
        'Subtitles: French',
        'Subtitles off',
      ]);
      expect(find.byType(TrackPanel), findsOneWidget); // it stays open
    });

    testWidgets(
      'a file that cannot be loaded is announced and marked so; what was shown keeps the check',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final announced = listenToAnnouncements(tester);
        final chosen = <String>[];
        const before = SubtitleTracks(
          embedded: [frenchSubtitles],
          files: [englishFile],
          selectedId: '1',
        );
        final subtitles = ValueNotifier(before);
        final loading = Completer<bool?>();
        await open(
          tester,
          subtitles: subtitles,
          chosen: chosen,
          answer: () => loading.future,
        );

        await tester.tap(row('English'));
        await tester.pump();
        expect(announced, isEmpty); // nothing is claimed before the answer

        subtitles.value = SubtitleTracks(
          embedded: before.embedded,
          files: before.files,
          selectedId: before.selectedId,
          failed: {englishFile.id},
        );
        loading.complete(false);
        await tester.pump();

        expect(announced, ['Subtitles could not be loaded: English']);
        expect(checked('French'), isTrue);
        const failed = 'English · Could not be loaded';
        expect(checked(failed), isFalse);
        expect(
          tester.getSemantics(row(failed)),
          isSemantics(
            label: 'English, Could not be loaded, 3 of 3',
            isButton: true,
            isSelected: false,
          ),
        );
        expectReadableFocus(tester);
        await tester.tap(row(failed)); // it can be tried again
        expect(chosen, ['file 7', 'file 7']);
        semantics.dispose();
      },
    );

    testWidgets('a player closed before the answer announces nothing', (
      tester,
    ) async {
      final announced = listenToAnnouncements(tester);
      await open(tester, answer: () async => null);

      await press(tester, LogicalKeyboardKey.enter); // Off
      expect(announced, isEmpty);
    });

    testWidgets('follows what libmpv shows while it is open', (tester) async {
      final subtitles = ValueNotifier(
        const SubtitleTracks(embedded: [frenchSubtitles], files: [englishFile]),
      );
      await open(tester, subtitles: subtitles);

      // The file was loaded as libmpv's track 2, and is shown.
      subtitles.value = const SubtitleTracks(
        embedded: [frenchSubtitles],
        files: [englishFile],
        selectedId: '2',
        loaded: {7: '2'},
      );
      await tester.pump();

      expect(checked('English'), isTrue);
      expect(checked('Off'), isFalse);
    });
  });

  group('audio', () {
    testWidgets('lists the tracks; the one that plays has a check', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await open(
        tester,
        audio: ValueNotifier(
          const AudioTracks(tracks: [english, commentary], selectedId: '2'),
        ),
      );

      expect(find.text('Subtitles and audio'), findsWidgets); // the title
      expect(row('English · Stereo'), findsOneWidget);
      // Shown by a check icon, not by the colour alone, and told as selected.
      expect(checked('French · Commentary · 5.1'), isTrue);
      expect(checked('English · Stereo'), isFalse);

      // The row is one node: the check and the text are not read apart.
      expect(
        tester.getSemantics(row('French · Commentary · 5.1')),
        isSemantics(
          label: 'French, Commentary, 5.1, 2 of 2',
          isButton: true,
          isSelected: true,
        ),
      );
      expect(
        tester.getSemantics(row('English · Stereo')),
        isSemantics(label: 'English, Stereo, 1 of 2', isSelected: false),
      );
      semantics.dispose();
    });

    testWidgets(
      'Right goes from the subtitles to the audio; a choice plays, marks and announces it',
      (tester) async {
        final announced = listenToAnnouncements(tester);
        final chosen = <String>[];
        await open(
          tester,
          audio: ValueNotifier(
            const AudioTracks(tracks: [english, commentary], selectedId: '2'),
          ),
          chosen: chosen,
        );

        await press(tester, LogicalKeyboardKey.arrowRight); // from Off
        expect(hasFocus(tester, row('English · Stereo')), isTrue);
        await press(tester, LogicalKeyboardKey.enter);

        expect(chosen, ['audio 1']);
        expect(announced, ['Audio: English, Stereo']);
        expect(checked('English · Stereo'), isTrue);
        expect(checked('French · Commentary · 5.1'), isFalse);
      },
    );

    testWidgets(
      'audio descriptions are marked, from the flag of the file or the title',
      (tester) async {
        final announced = listenToAnnouncements(tester);
        await open(
          tester,
          audio: ValueNotifier(
            const AudioTracks(
              tracks: [english, flagged, named],
              selectedId: '1',
              described: {'3'},
            ),
          ),
        );

        expect(row('English · Stereo'), findsOneWidget); // not one
        expect(row('English · Stereo · Audio description'), findsOneWidget);
        expect(row('English · Audio description'), findsOneWidget);

        await tester.tap(row('English · Stereo · Audio description'));
        await tester.pump();
        expect(announced, ['Audio: English, Stereo, Audio description']);
      },
    );

    testWidgets('a media with no audio says so', (tester) async {
      await open(tester);

      expect(find.text('This media has no audio track.'), findsOneWidget);
    });

    testWidgets('follows the tracks while it is open', (tester) async {
      final audio = ValueNotifier(const AudioTracks(tracks: [english]));
      await open(tester, audio: audio);

      audio.value = const AudioTracks(
        tracks: [english, commentary],
        selectedId: '2',
      );
      await tester.pump();

      expect(checked('French · Commentary · 5.1'), isTrue);
    });
  });

  group('subtitle delay', () {
    /// The delay row, found by its value.
    Finder delayRow(String value) =>
        find.widgetWithText(FocusableActionDetector, value);

    testWidgets('shows the delay of the video as an adjustable row', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await open(
        tester,
        delay: ValueNotifier(const Duration(milliseconds: 300)),
      );

      expect(find.text('SUBTITLE DELAY'), findsOneWidget);
      expect(
        tester.getSemantics(delayRow('+0.3 s')),
        isSemantics(
          label: 'Subtitle delay, For this video',
          hint: 'Later: the subtitles show after the speech.',
          value: '0.3 seconds later',
          increasedValue: '0.4 seconds later',
          decreasedValue: '0.2 seconds later',
          isSlider: true,
          hasIncreaseAction: true,
          hasDecreaseAction: true,
        ),
      );
      semantics.dispose();
    });

    testWidgets(
      'Down reaches it; Right and Left change it by 0.1 s, announced, the focus kept',
      (tester) async {
        final announced = listenToAnnouncements(tester);
        final chosen = <String>[];
        await open(tester, chosen: chosen);

        await press(tester, LogicalKeyboardKey.arrowDown); // from Off
        expect(hasFocus(tester, delayRow('0 s')), isTrue);
        await press(tester, LogicalKeyboardKey.arrowRight);
        await press(tester, LogicalKeyboardKey.arrowLeft);
        await press(tester, LogicalKeyboardKey.arrowLeft);

        expect(chosen, ['delay 100', 'delay 0', 'delay -100']);
        expect(announced, [
          'Subtitle delay: 0.1 seconds later',
          'Subtitle delay: No delay',
          'Subtitle delay: 0.1 seconds earlier',
        ]);
        expect(hasFocus(tester, delayRow('-0.1 s')), isTrue);
        expect(find.byType(TrackPanel), findsOneWidget); // it stays open
      },
    );

    testWidgets('stops at +5 s: Right does nothing, its chevron is gone', (
      tester,
    ) async {
      final chosen = <String>[];
      await open(
        tester,
        delay: ValueNotifier(const Duration(seconds: 5)),
        chosen: chosen,
      );

      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowRight);

      expect(chosen, isEmpty);
      expect(hasFocus(tester, delayRow('+5.0 s')), isTrue);
      expect(
        find.descendant(
          of: delayRow('+5.0 s'),
          matching: find.byIcon(Icons.chevron_right),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: delayRow('+5.0 s'),
          matching: find.byIcon(Icons.chevron_left),
        ),
        findsOneWidget,
      );
    });
  });

  testWidgets('Back closes it, and the focus goes back to its button', (
    tester,
  ) async {
    await open(tester);

    // The app's Back is Escape; the dialog closes on it by itself.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.byType(TrackPanel), findsNothing);
    expect(hasFocus(tester, find.text('Subtitles and audio')), isTrue);
  });
}
