import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/focus_navigation.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/player_link.dart';

import 'auto_hide_overlay_test.dart' show Player, settle, shown;
import 'fake_client.dart'
    show FakeLink, libraryClient, openSettingsTab, pumpApp, windows;
import 'focus_navigation_test.dart' show focused, openLibrary, openPushed, tile;

/// Presses [key] on the phone's remote: the daemon relays it on the player channel.
Future<void> remote(WidgetTester tester, FakeLink link, RemoteKey key) async {
  link.keyController.add(key);
  // Not pumpAndSettle: the pairing dialog counts its code down.
  await tester.pump();
  await tester.pump();
}

/// Presses the keyboard key of [key] as the app does for the phone, outside the app (no link).
Future<void> pressFromPhone(WidgetTester tester, RemoteKey key) async {
  final (logical, physical) = remoteKeyboardKeys[key]!;
  pressKey(logical, physical);
  await settle(tester);
}

/// Another window in front: the app is inactive, until the end of the test.
void loseWindowFocus(WidgetTester tester) {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  addTearDown(
    () => tester.binding.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    ),
  );
}

bool inHome() =>
    FocusManager.instance.primaryFocus?.ancestors.any(
      (node) => node.debugLabel == 'Content: Home',
    ) ??
    false;

void main() {
  test('every key of the remote stands for a keyboard key, except Home', () {
    expect(
      RemoteKey.values.where((key) => !remoteKeyboardKeys.containsKey(key)),
      [RemoteKey.home],
    );
  });

  testWidgets('down moves the focus on the home screen as the arrow key does', (
    tester,
  ) async {
    final link = FakeLink();
    await pumpApp(tester, SalonApp(client: libraryClient(), link: link));
    final start = FocusManager.instance.primaryFocus;
    expect(inHome(), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final byKeyboard = FocusManager.instance.primaryFocus;
    expect(byKeyboard, isNot(start));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, start);

    await remote(tester, link, RemoteKey.down);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, byKeyboard);
    await remote(tester, link, RemoteKey.up);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, start);
  }, variant: windows);

  testWidgets('OK activates the focused control and Back closes the dialog', (
    tester,
  ) async {
    final link = await openLibrary(tester, ShellSection.settings);
    await openSettingsTab(tester, 'Devices and remote');
    final pairRow = tile('Pair a phone');
    final close = find.widgetWithText(TextButton, 'Close');
    const dialogText = 'Enter this code in the phone app:';

    await remote(tester, link, RemoteKey.ok);
    expect(find.text(dialogText), findsOneWidget);
    expect(focused(tester, close), isTrue);

    await remote(tester, link, RemoteKey.back);
    await tester.pumpAndSettle();
    expect(find.text(dialogText), findsNothing);
    expect(focused(tester, pairRow), isTrue);

    // OK on the Close button of the dialog presses it.
    await remote(tester, link, RemoteKey.ok);
    expect(focused(tester, close), isTrue);
    await remote(tester, link, RemoteKey.ok);
    await tester.pumpAndSettle();
    expect(find.text(dialogText), findsNothing);
    expect(focused(tester, pairRow), isTrue);
  }, variant: windows);

  testWidgets('Home closes the pages above the shell and opens Home', (
    tester,
  ) async {
    final link = await openLibrary(tester);
    link.controller.add(const PlayCommand(url: 'http://nas/a', title: 'A'));
    await tester.pumpAndSettle();
    expect(find.text('playing A'), findsOneWidget);

    await remote(tester, link, RemoteKey.home);
    await tester.pumpAndSettle();
    expect(find.text('playing A'), findsNothing);
    expect(inHome(), isTrue);
  }, variant: windows);

  testWidgets('Home closes a video cast on « Who is watching? »', (
    tester,
  ) async {
    final link = FakeLink();
    // Not pumpApp: the profile is not chosen, so the app shell does not exist yet.
    await tester.pumpWidget(
      SalonApp(
        client: libraryClient(),
        link: link,
        playerBuilder: (media, url, _) => Text('playing ${media.title}'),
      ),
    );
    await tester.pumpAndSettle();
    link.controller.add(const PlayCommand(url: 'http://nas/a', title: 'A'));
    await tester.pumpAndSettle();
    expect(find.text('playing A'), findsOneWidget);

    await remote(tester, link, RemoteKey.home);
    await tester.pumpAndSettle();
    expect(find.text('playing A'), findsNothing);
    expect(find.text('Who is watching?'), findsOneWidget);
  }, variant: windows);

  testWidgets(
    'the keys of the phone still act while the window is not the foreground one',
    (tester) async {
      final link = FakeLink();
      await pumpApp(tester, SalonApp(client: libraryClient(), link: link));
      final start = FocusManager.instance.primaryFocus;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final below = FocusManager.instance.primaryFocus;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();

      // Another window in front: Flutter parks the focus on its root scope.
      loseWindowFocus(tester);
      expect(FocusManager.instance.primaryFocus, isNot(start));

      await remote(tester, link, RemoteKey.down);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, below);

      // Back in front, the window keeps the focus the phone moved.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, below);
    },
    variant: windows,
  );

  testWidgets(
    'Back from the phone closes the player while the window is not the foreground one',
    (tester) async {
      final link = await openLibrary(tester);
      link.controller.add(const PlayCommand(url: 'http://nas/a', title: 'A'));
      await tester.pumpAndSettle();
      loseWindowFocus(tester);

      await remote(tester, link, RemoteKey.back);
      await tester.pumpAndSettle();
      expect(find.text('playing A'), findsNothing);
    },
    variant: windows,
  );

  testWidgets(
    'in the player, the keys of the phone act as their keys and keep the controls shown',
    (tester) async {
      final player = Player();
      await player.open(tester);

      await tester.pump(const Duration(seconds: 4));
      await pressFromPhone(tester, RemoteKey.up); // to the seek bar
      await tester.pump(const Duration(seconds: 4));
      await pressFromPhone(tester, RemoteKey.right);
      await tester.pump(const Duration(seconds: 4));
      // The bar took Right, and the key restarted the delay all the same.
      expect(shown(tester), isTrue);
      expect(player.calls.list, ['seek 1:15']);

      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(shown(tester), isFalse);
      // Hidden, Play/Pause plays or pauses and shows the controls, as the keyboard key does.
      await pressFromPhone(tester, RemoteKey.playPause);
      expect(player.calls.list, ['seek 1:15', 'play']);
      expect(shown(tester), isTrue);
    },
    semanticsEnabled: false,
  );

  testWidgets(
    'a key of the phone never types into a text field, Down leaves it',
    (tester) async {
      await openPushed(
        tester,
        const Column(
          children: [
            TextField(key: Key('first'), autofocus: true),
            TextField(key: Key('second')),
          ],
        ),
      );
      await tester.enterText(find.byKey(const Key('first')), 'abc');
      await tester.pumpAndSettle();

      await pressFromPhone(tester, RemoteKey.ok);
      await pressFromPhone(tester, RemoteKey.down);
      expect(focused(tester, find.byKey(const Key('second'))), isTrue);
      expect(find.text('abc'), findsOneWidget);
    },
  );
}
