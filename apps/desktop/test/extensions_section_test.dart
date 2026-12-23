import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/canvas.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/event_link.dart' show DaemonChange;
import 'package:salon_desktop/extensions_section.dart';
import 'package:salon_desktop/focus_navigation.dart';
import 'package:salon_desktop/theme.dart';

import 'app_shell_test.dart' show focusedTile, openSection, openShell, press;
import 'daemon_gate_test.dart' show recordAnnouncements;
import 'fake_client.dart';
import 'semantics_check.dart';

const weather = InstalledExtension(
  'org.dvl.weather',
  'Weather',
  '1.2.0',
  'running',
);
const clock = InstalledExtension('org.dvl.clock', 'Clock', '0.1.0', 'failed');

const units = ExtensionSetting(
  id: 'units',
  type: 'choice',
  label: 'Units',
  value: 'metric',
  choices: [('metric', 'Metric'), ('imperial', 'Imperial')],
);
const refresh = ExtensionSetting(
  id: 'refresh',
  type: 'number',
  label: 'Refresh (minutes)',
  value: 15.0,
  min: 5,
  max: 60, // 55 steps: a value picker
);
const altitude = ExtensionSetting(
  id: 'altitude',
  type: 'number',
  label: 'Altitude (metres)',
  value: 200.0,
  min: 0,
  max: 9000,
);
const city = ExtensionSetting(
  id: 'city',
  type: 'text',
  label: 'City',
  value: 'Lyon',
);

/// A daemon with [weather] (its four settings, one of each kind) and [clock] (no setting).
FakeClient extensionsClient() => libraryClient()
  ..installed = [clock, weather]
  ..settingsOf = {
    weather.id: [units, refresh, altitude, city],
    clock.id: [],
  };

/// Opens the shell, then the Extensions section, then the page of [extension] if given.
Future<void> openExtensions(
  WidgetTester tester,
  FakeClient client, {
  InstalledExtension? extension,
}) async {
  await openShell(tester, client: client);
  await openSection(tester, ShellSection.extensions);
  if (extension == null) return;
  while (!focusedTile(tester, extension.name)) {
    await press(tester, LogicalKeyboardKey.arrowDown);
  }
  await press(tester, LogicalKeyboardKey.enter);
}

/// The value the row of [setting] shows, as the screen reader reads it.
String? valueOf(WidgetTester tester, String label) => tester
    .getSemantics(find.bySemanticsLabel(label).first)
    .getSemanticsData()
    .value;

Finder fieldOf(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);

bool fieldFocused(WidgetTester tester, String label) =>
    tester.widget<TextField>(fieldOf(label)).focusNode!.hasFocus;

/// The text in the field of the setting [label].
String typed(WidgetTester tester, String label) =>
    tester.widget<TextField>(fieldOf(label)).controller!.text;

Future<void> type(WidgetTester tester, String label, String text) async {
  await tester.enterText(fieldOf(label), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'the installed extensions are listed with their version and their state in words',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await openExtensions(tester, extensionsClient());

      expect(find.text('Version 0.1.0 · Stopped after a failure'), findsOne);
      expect(find.text('Version 1.2.0 · Running'), findsOne);
      expect(focusedTile(tester, 'Clock'), isTrue); // the first one
      expect(
        find.bySemanticsLabel(
          'Clock, version 0.1.0, Stopped after a failure, 1 of 2',
        ),
        findsOne,
      );
      expectReadableFocus(tester);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'while the list loads its text is written, and nothing turns with « Reduce animations »',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final client = extensionsClient()..extensionsHeld = Completer();
      // pumpAndSettle in each key press: it would never settle with an indicator that turns.
      await openShell(tester, client: client, reduceAnimations: true);
      await openSection(tester, ShellSection.extensions);

      expect(find.text('Loading the extensions…'), findsOne);
      expect(find.bySemanticsLabel('Loading the extensions…'), findsOne);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      client.extensionsHeld!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Loading the extensions…'), findsNothing);
      expect(find.text('Version 1.2.0 · Running'), findsOne);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets('without an extension, the section says so', (tester) async {
    await openExtensions(tester, libraryClient());
    expect(find.text('No extension installed'), findsOne);
  }, variant: windows);

  testWidgets(
    'a daemon that does not answer is written, and Retry reads the list again',
    (tester) async {
      final client = extensionsClient()
        ..extensionsError = 'Cannot reach the daemon.';
      await openExtensions(tester, client);
      expect(find.text('The extensions cannot be read'), findsOne);
      await press(
        tester,
        LogicalKeyboardKey.arrowRight,
      ); // into the section: Retry
      client.extensionsError = null;
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Weather'), findsOne);
      expect(focusedTile(tester, 'Clock'), isTrue);
    },
    variant: windows,
  );

  testWidgets(
    'Enter opens the page of an extension on its first setting, Back returns to its row',
    (tester) async {
      await openExtensions(tester, extensionsClient(), extension: weather);

      expect(find.text('Version 1.2.0 · Running'), findsOne);
      expect(find.text('SETTINGS'), findsOne);
      expect(focusedTile(tester, 'Units'), isTrue);
      expectReadableFocus(tester);

      await press(tester, LogicalKeyboardKey.escape);
      expect(focusedTile(tester, 'Weather'), isTrue);
    },
    variant: windows,
  );

  testWidgets(
    'a choice changes with Right: applied at once, announced, saved, the focus kept',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final announced = recordAnnouncements(tester);
      final client = extensionsClient();
      await openExtensions(tester, client, extension: weather);
      expect(valueOf(tester, 'Units'), 'Metric');

      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(valueOf(tester, 'Units'), 'Imperial');
      expect(announced.last, 'Imperial. Setting applied.');
      expect(client.changedSettings, [(weather.id, 'units', 'imperial')]);
      expect(focusedTile(tester, 'Units'), isTrue);

      await press(
        tester,
        LogicalKeyboardKey.arrowRight,
      ); // the last choice: nothing more
      expect(client.changedSettings, hasLength(1));
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'a number of a small whole range is a value picker; a wide one is typed',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final client = extensionsClient();
      await openExtensions(tester, client, extension: weather);

      await press(tester, LogicalKeyboardKey.arrowDown); // Refresh (minutes)
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(valueOf(tester, 'Refresh (minutes)'), '14');
      expect(client.changedSettings.last, (weather.id, 'refresh', 14.0));

      await press(tester, LogicalKeyboardKey.arrowDown); // Altitude: a field
      expect(fieldFocused(tester, 'Altitude (metres)'), isTrue);
      expect(
        find.text('A number, from 0 to 9000. Enter applies it.'),
        findsOne,
      );
      await type(tester, 'Altitude (metres)', '1 500'); // not a number
      expect(
        find.text('Not applied: type a number, such as from 0 to 9000.'),
        findsOne,
      );
      expect(client.changedSettings, hasLength(1));
      await type(tester, 'Altitude (metres)', '1500,5');
      expect(client.changedSettings.last, (weather.id, 'altitude', 1500.5));
      expect(fieldFocused(tester, 'Altitude (metres)'), isTrue);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'a text is applied with Enter, and the focus stays in its field',
    (tester) async {
      final announced = recordAnnouncements(tester);
      final client = extensionsClient();
      await openExtensions(tester, client, extension: weather);
      for (var i = 0; i < 3; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(fieldFocused(tester, 'City'), isTrue);
      expect(find.text('Lyon'), findsOne);

      await type(tester, 'City', 'Paris');
      expect(client.changedSettings, [(weather.id, 'city', 'Paris')]);
      expect(announced.last, 'Paris. Setting applied.');
      expect(fieldFocused(tester, 'City'), isTrue);

      await press(tester, LogicalKeyboardKey.arrowUp); // Up leaves the field
      expect(fieldFocused(tester, 'City'), isFalse);
    },
    variant: windows,
  );

  testWidgets(
    'a refusal of the daemon is written under the row, read out, and the kept value shown',
    (tester) async {
      final announced = recordAnnouncements(tester);
      final client = extensionsClient()..settingRefusal = 'must be at most 120';
      await openExtensions(tester, client, extension: weather);
      await press(
        tester,
        LogicalKeyboardKey.arrowRight,
      ); // Units: Imperial, refused

      expect(find.text('Not applied: must be at most 120'), findsOne);
      expect(announced.last, 'Units. Not applied: must be at most 120');
      expect(find.text('Metric'), findsOne); // read again: what the daemon kept
      expect(focusedTile(tester, 'Units'), isTrue);

      client.settingRefusal = null;
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text('Not applied: must be at most 120'), findsNothing);
    },
    variant: windows,
  );

  testWidgets(
    'a refused text goes back to the kept one, what is typed in another field stays',
    (tester) async {
      final client = extensionsClient()
        ..settingRefusal = 'must be at most 200 characters';
      await openExtensions(tester, client, extension: weather);
      await tester.enterText(fieldOf('Altitude (metres)'), '1234'); // no Enter
      await type(tester, 'City', 'Nowhere');

      expect(
        find.text('Not applied: must be at most 200 characters'),
        findsOne,
      );
      expect(typed(tester, 'City'), 'Lyon');
      expect(typed(tester, 'Altitude (metres)'), '1234');
      expect(client.changedSettings, isEmpty);
    },
    variant: windows,
  );

  testWidgets(
    'a refused setting that the extension no longer has leaves the list',
    (tester) async {
      final client = extensionsClient()..settingRefusal = 'unknown setting';
      await openExtensions(tester, client, extension: weather);
      while (!fieldFocused(tester, 'City')) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      client.settingsOf[weather.id] = [
        for (final s in client.settingsOf[weather.id]!)
          if (s.id != 'city') s,
      ]; // updated meanwhile, to a version without it
      await type(tester, 'City', 'Paris');

      expect(tester.takeException(), isNull);
      expect(find.text('City'), findsNothing);
      expect(find.text('Units'), findsOne);
      // The focus goes back to the row it came from.
      expect(fieldFocused(tester, 'Altitude (metres)'), isTrue);
    },
    variant: windows,
  );

  testWidgets(
    'a change made while the kept value is read again is not replaced by it',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final client = extensionsClient()..settingRefusal = 'unknown city';
      await openExtensions(tester, client, extension: weather);
      client.settingsHeld = Completer();
      await type(tester, 'City', 'Nowhere'); // refused: the settings are read
      client.settingRefusal = null;
      await type(tester, 'City', 'Paris');
      while (!focusedTile(tester, 'Units')) {
        await press(tester, LogicalKeyboardKey.arrowUp);
      }
      await press(tester, LogicalKeyboardKey.arrowRight); // Imperial

      client.settingsHeld!.complete(); // with what the daemon had before both
      await tester.pumpAndSettle();
      expect(typed(tester, 'City'), 'Paris');
      expect(valueOf(tester, 'Units'), 'Imperial');
      expect(client.changedSettings, [
        (weather.id, 'city', 'Paris'),
        (weather.id, 'units', 'imperial'),
      ]);

      // The other row alone changed meanwhile: it keeps its value, the refused one goes back.
      client
        ..settingRefusal = 'unknown city'
        ..settingsHeld = Completer();
      await type(tester, 'City', 'Nowhere');
      client.settingRefusal = null;
      while (!focusedTile(tester, 'Units')) {
        await press(tester, LogicalKeyboardKey.arrowUp);
      }
      await press(tester, LogicalKeyboardKey.arrowLeft); // Metric
      client.settingsHeld!.complete();
      await tester.pumpAndSettle();
      expect(typed(tester, 'City'), 'Paris');
      expect(valueOf(tester, 'Units'), 'Metric');
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'an extension in a state this app does not know says so in words',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final client = libraryClient()
        ..installed = [
          const InstalledExtension('org.dvl.new', 'New', '1.0.0', ''),
        ];
      await openExtensions(tester, client);
      expect(find.text('Version 1.0.0 · Unknown state'), findsOne);
      expect(
        find.bySemanticsLabel('New, version 1.0.0, Unknown state, 1 of 1'),
        findsOne,
      );
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets(
    'an extension without settings says so, its Back button has the focus',
    (tester) async {
      await openExtensions(tester, extensionsClient(), extension: clock);
      expect(find.text('No settings'), findsOne);
      await press(tester, LogicalKeyboardKey.enter); // Back
      expect(focusedTile(tester, 'Clock'), isTrue);
    },
    variant: windows,
  );

  testWidgets('settings that cannot be read are written, with Retry focused', (
    tester,
  ) async {
    final client = extensionsClient();
    await openExtensions(tester, client);
    client.extensionsError = 'Cannot reach the daemon.';
    await press(tester, LogicalKeyboardKey.arrowDown); // Weather
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('The settings cannot be read'), findsOne);

    client.extensionsError = null;
    await press(tester, LogicalKeyboardKey.enter); // Retry
    expect(focusedTile(tester, 'Units'), isTrue);
  }, variant: windows);

  testWidgets(
    'long texts of the author wrap at 150 % text size, without overflow',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final long = 'W' * 40;
      final client = libraryClient()
        ..installed = [
          InstalledExtension('org.dvl.long', long, '1.0.0', 'running'),
        ]
        ..settingsOf = {
          'org.dvl.long': [
            ExtensionSetting(
              id: 'mode',
              type: 'choice',
              label: long,
              value: 'a',
              choices: [('a', 'M' * 40), ('b', 'b')],
            ),
            ExtensionSetting(id: 'note', type: 'text', label: long, value: ''),
          ],
        };
      await openExtensions(tester, client);
      await press(tester, LogicalKeyboardKey.enter);
      expect(tester.takeException(), isNull);
      expect(find.text('M' * 40), findsOne);
      // Every text is laid out within the screen.
      for (final text in tester.renderObjectList<RenderParagraph>(
        find.byType(RichText),
      )) {
        expect(text.didExceedMaxLines, isFalse);
      }
    },
    variant: windows,
  );

  group('reads after an event', () {
    /// Pumps the section alone, each read of the extensions answered when the test completes it.
    Future<List<Completer<List<InstalledExtension>>>> open(
      WidgetTester tester,
      Stream<DaemonChange> changes,
    ) async {
      final client = _HeldReads();
      useTvScreen(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeCatalog.shipped.defaultTheme.data,
          builder: (context, child) =>
              TvCanvas(child: FocusNavigation(child: child!)),
          home: Scaffold(
            body: ExtensionsSection(client: client, changes: changes),
          ),
        ),
      );
      return client.reads;
    }

    late StreamController<DaemonChange> changes;
    setUp(() => changes = StreamController.broadcast(sync: true));
    tearDown(() => changes.close());

    testWidgets('an answer older than the one shown is dropped', (
      tester,
    ) async {
      final reads = await open(tester, changes.stream);
      changes.add(
        DaemonChange.extensions,
      ); // a second read, while the first one waits
      final [first, second] = reads;
      second.complete([weather]);
      await tester.pumpAndSettle();
      first.complete([clock, weather]); // read before Clock was removed
      await tester.pumpAndSettle();
      expect(find.text('Clock'), findsNothing);
      expect(find.text('Weather'), findsOne);
    });

    testWidgets('an older read that fails shows no error', (tester) async {
      final reads = await open(tester, changes.stream);
      changes.add(DaemonChange.extensions);
      final [first, second] = reads;
      first.completeError(DaemonException('Cannot reach the daemon.'));
      await tester.pump(); // not settled: the loading indicator turns
      expect(find.text('The extensions cannot be read'), findsNothing);
      expect(find.text('Loading the extensions…'), findsOne);
      second.complete([weather]);
      await tester.pumpAndSettle();
      expect(find.text('Weather'), findsOne);
    });

    testWidgets(
      'a list on screen stays when it cannot be read again, and keeps the focus',
      (tester) async {
        final reads = await open(tester, changes.stream);
        reads.single.complete([clock, weather]);
        await tester.pumpAndSettle();
        expect(focusedTile(tester, 'Clock'), isTrue);
        changes.add(DaemonChange.extensions);
        reads.last.completeError(DaemonException('Cannot reach the daemon.'));
        await tester.pumpAndSettle();
        expect(find.text('The extensions cannot be read'), findsNothing);
        expect(find.text('Weather'), findsOne);
        expect(focusedTile(tester, 'Clock'), isTrue);
      },
      variant: windows,
    );
  });
}

/// Each read of the extensions waits for the test to complete its own completer, in any order.
class _HeldReads extends FakeClient {
  final reads = <Completer<List<InstalledExtension>>>[];

  @override
  Future<List<InstalledExtension>> extensions() {
    reads.add(Completer());
    return reads.last.future;
  }
}
