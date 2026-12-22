import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/components.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/detail_page.dart';
import 'package:salon_desktop/device_settings.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/pairing_dialog.dart';
import 'package:salon_desktop/resume_dialog.dart';
import 'package:salon_desktop/sources_page.dart';
import 'package:salon_desktop/theme.dart';

import 'fake_client.dart';

const _up = LogicalKeyboardKey.arrowUp;
const _down = LogicalKeyboardKey.arrowDown;
const _left = LogicalKeyboardKey.arrowLeft;
const _right = LogicalKeyboardKey.arrowRight;
const _enter = LogicalKeyboardKey.enter;
const _back = LogicalKeyboardKey.escape;

final _screen = GlobalKey();

/// Starts the app on « Who is watching? », with « Reduce animations » on or off.
Future<void> _start(
  WidgetTester tester, {
  required bool reduced,
  FakeClient? client,
  List<String>? spoken,
}) async {
  useTvScreen(tester);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _screen,
      child: SalonApp(
        client: client ?? libraryClient(),
        settings: DeviceSettings(
          reduceAnimations: reduced,
          speech: spoken != null,
        ),
        speak: spoken == null ? null : (text) async => spoken.add(text),
        playerBuilder: (media, _, _) =>
            Scaffold(body: Text('playing ${media.title}')),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The screen as it is drawn now, at half its size.
Future<Uint8List> _picture(WidgetTester tester) async {
  final picture = await tester.runAsync(() async {
    final screen =
        _screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await screen.toImage(pixelRatio: 0.5);
    final bytes = await image.toByteData();
    image.dispose();
    return bytes!.buffer.asUint8List();
  });
  return picture!;
}

/// Presses [key], then says whether something moves after it: whether the first picture, once the
/// answers of the daemon are there, is not the one of a second later.
Future<bool> _moves(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  // No time passes: the answers come in, the animations stay at their start.
  for (var i = 0; i < 3; i++) {
    await tester.pump();
  }
  final first = await _picture(tester);
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  return !listEquals(first, await _picture(tester));
}

Future<void> _expectStill(
  WidgetTester tester,
  List<LogicalKeyboardKey> keys,
) async {
  for (final key in keys) {
    final from = FocusManager.instance.primaryFocus?.debugLabel;
    expect(
      await _moves(tester, key),
      isFalse,
      reason: '${key.keyLabel} from « $from » moves something',
    );
  }
}

void main() {
  testWidgets('without the setting, a page fades in, over 200 ms', (
    tester,
  ) async {
    await _start(tester, reduced: false);
    expect(await _moves(tester, _right), isTrue); // the focused card grows
    await tester.sendKeyEvent(_left);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(_enter);
    await tester.pumpAndSettle();

    double opacity() => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.byType(MoviePage),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    await tester.sendKeyEvent(_enter); // the first poster of « Recently added »
    await tester.pump();
    await tester.pump();
    expect(opacity(), 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacity(), inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacity(), 1);
    await tester.pumpAndSettle();
  }, variant: windows);

  group('with the setting, nothing moves:', () {
    testWidgets('the profiles, « Quit DVL? » and the profile menu', (
      tester,
    ) async {
      await _start(tester, reduced: true);
      await _expectStill(tester, [_right, _left]);
      await _expectStill(tester, [_back]);
      expect(find.text('Quit DVL?'), findsOneWidget);
      await _expectStill(tester, [_right, _back, _enter]);
      await _expectStill(tester, [_back, _up, _right, _enter, _back]);
    }, variant: windows);

    testWidgets('Home, a long grid, the resume question and the pages', (
      tester,
    ) async {
      final client = libraryClient()
        ..movieItems = manyMovies(60)
        ..resumeEntries = [
          const ResumeEntry(
            title: 'Movie 1',
            mediaId: 101,
            streamUrl: 'http://daemon/x',
            resumeAt: Duration(minutes: 5),
            duration: Duration(minutes: 9),
          ),
        ];
      await _start(tester, reduced: true, client: client);
      await _expectStill(tester, [_enter, _enter]);
      expect(find.byType(ResumeDialog), findsOneWidget);
      await _expectStill(tester, [_back, _down, _right, _down, _back]);
      // The Movies grid, scrolled row by row, then the page of a movie and back.
      await _expectStill(tester, [_down, _enter, _down, _down, _down, _up]);
      await _expectStill(tester, [_enter]);
      expect(find.byType(MoviePage), findsOneWidget);
      await _expectStill(tester, [_down, _up, _back, _back]);
      // The page of a series.
      await _expectStill(tester, [_down, _enter, _enter, _down, _back]);
    }, variant: windows);

    testWidgets('Settings, its dialogs and the sources', (tester) async {
      await _start(tester, reduced: true);
      await tester.sendKeyEvent(_enter);
      await tester.pumpAndSettle();
      await backToMenu(tester);
      while (FocusManager.instance.primaryFocus?.debugLabel !=
          'Menu: Settings') {
        await tester.sendKeyEvent(_down);
        await tester.pumpAndSettle();
      }
      await _expectStill(tester, [_enter, _down]);
      await openSettingsTab(tester, 'Subtitles');
      await _expectStill(tester, [_right, _down]);
      // Back to the tabs, then « Display and themes »: another theme, and the first one again.
      await _expectStill(tester, [_back, _down, _enter]);
      await _expectStill(tester, [_down, _enter, _up, _enter]);
      await openSettingsTab(tester, 'Devices and remote');
      // « Pair a phone » counts down in text: only its opening is looked at. A button that gets the
      // focus runs a fade of 50 ms that draws nothing with the still theme.
      await tester.sendKeyEvent(_enter);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byType(PairingDialog), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.sendKeyEvent(_back);
      await tester.pumpAndSettle();
      await _expectStill(tester, [_down, _enter, _right, _back]);
      await openSettingsTab(tester, 'Sources');
      await _expectStill(tester, [_enter]);
      expect(find.byType(SourcesPage), findsOneWidget);
      // « Scan again », then « Remove » and its question.
      await _expectStill(tester, [_down, _right, _enter]);
      expect(find.text('Cancel'), findsOneWidget);
      await _expectStill(tester, [_back, _up]);
      // « Add a source », a folder of this computer, its content, the folder picker.
      await _expectStill(tester, [_enter, _enter, _enter]);
      expect(find.byType(FolderPicker), findsOneWidget);
      await _expectStill(tester, [_back, _back]);
    }, variant: windows);
  });

  testWidgets(
    'the speech still reads a page, a dialog and the way back when they change at once',
    (tester) async {
      final spoken = <String>[];
      await _start(tester, reduced: true, spoken: spoken);
      spoken.clear();
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      await press(_back);
      expect(spoken.single, startsWith('Quit DVL? '));
      spoken.clear();
      await press(_back);
      expect(spoken, ['Who is watching? Camille, profile, 1 of 2, button']);
      await press(_enter);
      spoken.clear();
      await press(_enter); // the page of a movie
      expect(spoken.single, startsWith('Big Buck Bunny. '));
      spoken.clear();
      await press(_back);
      expect(spoken.single, contains('Big Buck Bunny, '));
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'Recently added: poster 0',
      );
    },
    variant: windows,
  );

  testWidgets('a loading sign turns, or is written with the setting', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    Future<void> show({required bool reduced}) => tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: const MaterialApp(
          home: Scaffold(body: LoadingSign('Loading the sources')),
        ),
      ),
    );

    await show(reduced: false);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.bySemanticsLabel('Loading the sources'), findsOneWidget);

    await show(reduced: true);
    expect(find.text('Loading the sources'), findsOneWidget);
    expect(find.bySemanticsLabel('Loading the sources'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
    semantics.dispose();
  });

  test('every dialog and loading sign goes through the shared ones', () {
    // Flutter's own ignore the setting. The startup screen writes its sentence in both cases, and
    // leaves its indicator out by itself.
    const allowed = {
      'showDialog': {'components.dart'},
      'CircularProgressIndicator': {'components.dart', 'daemon_gate.dart'},
      'LinearProgressIndicator': <String>{},
      'PageRouteBuilder': <String>{},
    };
    for (final file in Directory('lib').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      final code = file.readAsStringSync();
      for (final MapEntry(key: call, value: files) in allowed.entries) {
        if (files.contains(name)) continue;
        expect(
          RegExp('\\b$call[<(]').hasMatch(code),
          isFalse,
          reason:
              '$name uses $call: see « Motion » in docs/desktop/default-theme.md',
        );
      }
    }
  });

  test('the still theme only differs by its movements', () {
    final theme = ThemeCatalog.shipped.defaultTheme;
    expect(theme.stillData.colorScheme, theme.data.colorScheme);
    expect(theme.stillData.textTheme, theme.data.textTheme);
    expect(theme.stillData.extension<DvlTheme>(), same(theme));
  });
}
