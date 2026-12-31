import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/components.dart' show DvlButton;
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/device_settings.dart';
import 'package:salon_desktop/event_link.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/player_link.dart';
import 'package:salon_desktop/poster_row.dart' show PosterRow;
import 'package:salon_desktop/stopped_extensions.dart';

import 'app_shell_test.dart' show focusedLabel, focusedTile, openSection, press;
import 'fake_client.dart';
import 'home_section_test.dart' show focusedOn;
import 'home_widgets_test.dart' as cards show weather;
import 'semantics_check.dart';

const weatherStopped = 'Weather was stopped because it did not answer.';
const newsStopped = 'News was stopped because it used too much memory.';
const theRest = 'The rest of DVL still works.';

/// An extension of the daemon, stopped after a failure at [at] when [reason] is given.
InstalledExtension extension(String name, {String? reason, DateTime? at}) =>
    InstalledExtension(
      'org.dvl.${name.toLowerCase()}',
      name,
      '1.0.0',
      reason == null ? 'running' : 'failed',
      failure: reason == null
          ? null
          : (reason: reason, at: at ?? DateTime(2100)),
    );

void main() {
  setUpAll(loadFonts); // the height of the message depends on them

  // Synchronous: a change added reaches the app at once.
  late StreamController<DaemonChange> changes;
  setUp(() => changes = StreamController.broadcast(sync: true));
  tearDown(() => changes.close());

  test('each reason of the daemon has its words, also in the guide for the authors', () {
    const reasons = [
      'cannot_start',
      'crashed',
      'no_answer',
      'invalid_messages',
      'too_much_memory',
      'too_much_cpu',
    ];
    final page = File('../../docs/extensions/lifecycle.md').readAsStringSync();
    for (final reason in reasons) {
      expect(page, contains('| `$reason` | ${failureWords(reason)} |'));
    }
    expect(
      [for (final reason in reasons) failureWords(reason)],
      [
        'it could not start',
        'it crashed',
        'it did not answer',
        'it sent messages DVL cannot use',
        'it used too much memory',
        'it slowed this computer down',
      ],
    );
    expect(failureWords(''), 'something went wrong in it');
  });

  group('the messages', () {
    late FakeClient client;
    late StoppedExtensions stopped;
    final start = DateTime.utc(2026, 12, 22, 10);
    setUp(() {
      client = FakeClient();
      stopped = StoppedExtensions(client, changes.stream, since: start);
      addTearDown(stopped.dispose);
    });

    Future<void> change(List<InstalledExtension> installed) async {
      client.installed = installed;
      changes.add(DaemonChange.extensions);
      await pumpEventQueue();
    }

    InstalledExtension weather(int minute) => extension(
      'Weather',
      reason: 'no_answer',
      at: start.add(Duration(minutes: minute)),
    );

    test('one per failure, whatever the number of events', () async {
      await change([weather(1)]);
      await change([weather(1)]); // another connection
      expect(stopped.messages, [weatherStopped, theRest]);
      expect(stopped.takeUnread(), [weatherStopped, theRest]);
      expect(stopped.takeUnread(), isEmpty);

      stopped.close();
      await change([weather(1)]);
      expect(stopped.messages, isEmpty);
      await change([weather(9)]); // the user started it again: it failed again
      expect(stopped.messages, [weatherStopped, theRest]);
    });

    test('one per extension, the last one that failed at the end', () async {
      final news = extension(
        'News',
        reason: 'too_much_memory',
        at: start.add(const Duration(minutes: 2)),
      );
      await change([weather(1), news]);
      expect(stopped.messages, [weatherStopped, newsStopped, theRest]);
      await change([weather(3), news]);
      expect(stopped.messages, [newsStopped, weatherStopped, theRest]);
    });

    test('when many stop together, the last three are named', () async {
      InstalledExtension at(int minute) => extension(
        'E$minute',
        reason: 'cannot_start',
        at: start.add(Duration(minutes: minute)),
      );
      String named(int minute) =>
          'E$minute was stopped because it could not start.';
      await change([for (var i = 1; i <= 4; i++) at(i)]);
      expect(stopped.messages, [
        '1 other extension was stopped: see Extensions.',
        for (var i = 2; i <= 4; i++) named(i),
        theRest,
      ]);
      await change([for (var i = 1; i <= 5; i++) at(i)]);
      expect(
        stopped.messages.first,
        '2 other extensions were stopped: see Extensions.',
      );
    });

    test(
      'none for a running extension, nor for a failure older than the app',
      () async {
        await change([
          extension('News'),
          weather(-1),
          // It failed, then ran again.
          InstalledExtension(
            'org.dvl.radio',
            'Radio',
            '1.0.0',
            'running',
            failure: (
              reason: 'crashed',
              at: start.add(const Duration(minutes: 1)),
            ),
          ),
        ]);
        expect(stopped.messages, isEmpty);
      },
    );

    test('a change of the cards alone reads nothing', () async {
      client.installed = [weather(1)];
      changes.add(DaemonChange.widgets);
      await pumpEventQueue();
      expect(stopped.messages, isEmpty);
    });

    test(
      'a daemon that does not answer is read again at the next change',
      () async {
        client.extensionsError = 'Cannot reach the daemon.';
        await change([weather(1)]);
        expect(stopped.messages, isEmpty);
        client.extensionsError = null;
        await change([weather(1)]);
        expect(stopped.messages, [weatherStopped, theRest]);
      },
    );
  });

  group('on the TV', () {
    late FakeClient client;
    late FakeLink link;
    late List<String> spoken;

    /// Opens the app shell on Home, its first poster focused, with the built-in speech on.
    Future<void> open(WidgetTester tester) async {
      client = libraryClient();
      link = FakeLink();
      spoken = [];
      await pumpApp(
        tester,
        SalonApp(
          client: client,
          link: link,
          changes: changes.stream,
          speak: (text) async => spoken.add(text),
          settings: DeviceSettings(speech: true),
          playerBuilder: (media, _, _) =>
              Scaffold(body: Text('Player: ${media.title}')),
        ),
      );
      spoken.clear();
    }

    Future<void> stop(WidgetTester tester, List<InstalledExtension> all) async {
      client.installed = all;
      changes.add(DaemonChange.extensions);
      await tester.pumpAndSettle();
    }

    final weather = extension('Weather', reason: 'no_answer');
    final news = extension('News', reason: 'too_much_memory');

    testWidgets(
      'a message says that an extension was stopped, is read out once and leaves the focus alone',
      (tester) async {
        await open(tester);
        final before = focusedLabel();
        await stop(tester, [weather]);

        expect(find.text(weatherStopped), findsOne);
        expect(find.byIcon(Icons.error_outline), findsOne);
        expect(spoken, ['$weatherStopped $theRest']);
        expect(focusedLabel(), before);
        expectReadableFocus(tester);

        await stop(tester, [weather, news]);
        expect(find.text(weatherStopped), findsOne);
        expect(find.text(newsStopped), findsOne);
        expect(spoken.last, '$newsStopped $theRest');
        expect(spoken, hasLength(2));

        // It stays until the user closes it.
        await tester.pump(const Duration(minutes: 10));
        expect(find.text(weatherStopped), findsOne);
      },
      variant: windows,
    );

    testWidgets(
      'Up from the top of the content reaches Close, and Enter gives the focus back',
      (tester) async {
        await open(tester);
        final before = focusedLabel();
        await stop(tester, [weather]);
        await press(tester, LogicalKeyboardKey.arrowUp);
        expect(focusedLabel(), 'Message: close');
        expect(spoken.last, 'Close the message, button');
        expectReadableFocus(tester);
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(focusedLabel(), before);

        await press(tester, LogicalKeyboardKey.arrowUp);
        await press(tester, LogicalKeyboardKey.enter);
        expect(find.byType(StoppedExtensionsNotice), findsNothing);
        expect(focusedLabel(), before);
        await press(tester, LogicalKeyboardKey.arrowUp); // nothing above now
        expect(focusedLabel(), before);

        await stop(tester, [news]);
        await backToMenu(tester);
        await press(tester, LogicalKeyboardKey.arrowUp); // the profile chip
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(focusedLabel(), 'Message: close');
        await press(tester, LogicalKeyboardKey.enter);
        expect(focusedLabel(), before);
      },
      variant: windows,
    );

    testWidgets(
      'the arrows go from the message to the profile, the menu and a grid',
      (tester) async {
        await open(tester);
        await stop(tester, [weather]);
        await backToMenu(tester);
        await press(tester, LogicalKeyboardKey.arrowUp);
        expect(focusedLabel(), 'Header: profile');
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(focusedLabel(), 'Message: close');
        await press(tester, LogicalKeyboardKey.arrowUp);
        expect(focusedLabel(), 'Header: profile');
        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.arrowLeft);
        expect(focusedLabel(), 'Menu: Home');

        await openSection(tester, ShellSection.movies);
        expect(focusedTile(tester, 'Big Buck Bunny'), isTrue);
        await press(tester, LogicalKeyboardKey.arrowUp);
        expect(focusedLabel(), 'Message: close');
        await press(tester, LogicalKeyboardKey.escape);
        expect(focusedLabel(), 'Menu: Movies');

        final reached = <String?>{};
        for (var i = 0; i < 20; i++) {
          await press(tester, LogicalKeyboardKey.tab);
          reached.add(focusedLabel());
        }
        expect(reached, containsAll(['Message: close', 'Header: profile']));
      },
      variant: windows,
    );

    testWidgets(
      'during a film nothing is shown nor said: the message waits for its end',
      (tester) async {
        await open(tester);
        link.controller.add(
          const PlayCommand(url: 'http://nas/a.mp4', title: 'Spring'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Player: Spring'), findsOne);
        spoken.clear();
        await stop(tester, [weather]);
        expect(find.byType(StoppedExtensionsNotice), findsNothing);
        expect(spoken, isEmpty);

        // Another film replaces it: the shell is on top for no frame.
        link.controller.add(
          const PlayCommand(url: 'http://nas/b.mp4', title: 'Sintel'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Player: Sintel'), findsOne);
        expect(spoken.where((text) => text.contains('Weather')), isEmpty);

        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();
        expect(find.text(weatherStopped), findsOne);
        expect(
          spoken.where((text) => text.contains(weatherStopped)),
          hasLength(1),
        );
      },
      variant: windows,
    );

    testWidgets(
      'an extension stopped before a profile is chosen is said once the shell opens',
      (tester) async {
        useTvScreen(tester);
        final client = libraryClient()..installed = [weather];
        final spoken = <String>[];
        await tester.pumpWidget(
          SalonApp(
            client: client,
            changes: changes.stream,
            speak: (text) async => spoken.add(text),
            settings: DeviceSettings(speech: true),
          ),
        );
        await tester.pumpAndSettle();
        changes.add(DaemonChange.extensions);
        await tester.pumpAndSettle();
        expect(find.text(weatherStopped), findsNothing);
        await press(tester, LogicalKeyboardKey.enter); // the profile
        expect(find.text(weatherStopped), findsOne);
        expect(
          spoken.where((text) => text.contains(weatherStopped)),
          hasLength(1),
        );
      },
      variant: windows,
    );

    testWidgets(
      'the Extensions section shows the new state and its reason at once',
      (tester) async {
        await open(tester);
        client.installed = [extension('Weather')];
        await backToMenu(tester);
        await openSection(tester, ShellSection.extensions);
        expect(find.text('Version 1.0.0 · Running'), findsOne);
        await stop(tester, [weather]);
        expect(
          find.text('Version 1.0.0 · Stopped because it did not answer'),
          findsOne,
        );
        expect(focusedTile(tester, 'Weather'), isTrue);
        await press(tester, LogicalKeyboardKey.arrowUp);
        expect(focusedTile(tester, 'Install an extension'), isTrue);
        await press(tester, LogicalKeyboardKey.arrowUp);
        expect(focusedLabel(), 'Message: close');
      },
      variant: windows,
    );

    testWidgets(
      'the cards of Home are read again when one changes, once Home is in sight',
      (tester) async {
        await open(tester);
        await backToMenu(tester);
        final before = client.widgetReads;
        changes.add(DaemonChange.extensions); // not a card
        expect(client.widgetReads, before);
        client.homeWidgets = [cards.weather()];
        changes.add(DaemonChange.widgets);
        await tester.pumpAndSettle();
        expect(client.widgetReads, before + 1);
        expect(find.text('Lyon'), findsOne);

        await openSection(tester, ShellSection.movies);
        changes.add(DaemonChange.widgets);
        await tester.pumpAndSettle();
        expect(client.widgetReads, before + 1);
      },
      variant: windows,
    );

    testWidgets(
      'at 150 % text size what has the focus stays in sight, and long messages fit',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await open(tester);
        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.arrowDown);
        await stop(tester, [extension('W' * 40, reason: 'invalid_messages')]);
        final focused = tester.getRect(
          find.byElementPredicate(
            (e) => e == FocusManager.instance.primaryFocus!.context,
          ),
        );
        final content = tester.getRect(
          find.byKey(const ValueKey(ShellSection.home)),
        );
        expect(focused.top, greaterThanOrEqualTo(content.top));
        expect(focused.bottom, lessThanOrEqualTo(content.bottom));

        await stop(tester, [
          for (final letter in ['A', 'B', 'C', 'D', 'E'])
            extension(letter * 40, reason: 'invalid_messages'),
        ]);
        expect(tester.takeException(), isNull);
      },
      variant: windows,
    );

    testWidgets(
      'the buttons of Home scroll out from behind a message at 150 % text',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await open(tester);
        await stop(tester, [extension('Weather', reason: 'crashed')]);

        // Down to the last row, then up again: each one is in the part of the rows that shows.
        final rows = find
            .ancestor(
              of: find.byType(PosterRow).first,
              matching: find.byType(Scrollable),
            )
            .first;
        final area = find
            .ancestor(of: rows, matching: find.byType(CustomScrollView))
            .first;
        for (final (key, section) in [
          (LogicalKeyboardKey.arrowDown, 'Music'),
          (LogicalKeyboardKey.arrowDown, 'Podcasts'),
          (LogicalKeyboardKey.arrowDown, 'Extensions'),
          (LogicalKeyboardKey.arrowUp, 'Podcasts'),
          (LogicalKeyboardKey.arrowUp, 'Music'),
        ]) {
          final button = find.widgetWithText(DvlButton, 'Open $section');
          for (var i = 0; i < 6 && !focusedOn(tester, 'Open $section'); i++) {
            await tester.sendKeyEvent(key);
            await tester.pumpAndSettle();
          }
          expect(focusedOn(tester, 'Open $section'), isTrue, reason: section);
          final rect = tester.getRect(button);
          final shown = tester.getRect(rows).intersect(tester.getRect(area));
          expect(rect.top, greaterThanOrEqualTo(shown.top), reason: section);
          expect(rect.bottom, lessThanOrEqualTo(shown.bottom), reason: section);
        }
      },
      variant: windows,
    );

    for (final scale in [1.5, 2.0]) {
      testWidgets(
        'at ${(scale * 100).round()} % text no section overflows under the messages',
        (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          for (final section in ShellSection.values) {
            await tester.pumpWidget(const SizedBox()); // a new app each time
            await open(tester);
            await backToMenu(tester);
            await openSection(tester, section);
            for (final count in [1, 3, 5]) {
              await stop(tester, [
                for (final letter in ['A', 'B', 'C', 'D', 'E'].take(count))
                  extension(letter * 40, reason: 'invalid_messages'),
              ]);
              final where = '${section.label}, $count stopped';
              expect(tester.takeException(), isNull, reason: where);
              // What has the focus in the section is within the area shown below the header.
              final content = find.byKey(ValueKey(section));
              final focused = tester.getRect(
                find.byElementPredicate(
                  (e) => e == FocusManager.instance.primaryFocus!.context,
                ),
              );
              if (tester.getRect(content).contains(focused.center)) {
                final area = tester.getRect(
                  find
                      .ancestor(
                        of: content,
                        matching: find.byType(CustomScrollView),
                      )
                      .first,
                );
                expect(
                  focused.top,
                  greaterThanOrEqualTo(area.top),
                  reason: where,
                );
                expect(
                  focused.bottom,
                  lessThanOrEqualTo(area.bottom),
                  reason: where,
                );
              }
            }
          }
        },
        variant: windows,
      );
    }
  });
}
