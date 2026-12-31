import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/app_shell.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/sources_page.dart';

import 'fake_client.dart'
    show FakeClient, backToMenu, openSettingsTab, pumpApp, spring, windows;
import 'semantics_check.dart';

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

bool focused(WidgetTester tester, Finder finder) =>
    Focus.of(tester.element(finder)).hasFocus;

const tree = <String?, FolderList>{
  null: FolderList(null, null, [
    Folder('C:\\', 'C:\\'),
    Folder('D:\\', 'D:\\'),
  ]),
  'C:\\': FolderList('C:\\', null, [
    Folder('Films', 'C:\\Films'),
    Folder('Private', 'C:\\Private'),
  ]),
  'C:\\Films': FolderList('C:\\Films', 'C:\\', []),
};

/// Starts the app and opens [section] from the menu, with the keys only.
Future<void> open(
  WidgetTester tester,
  FakeClient client,
  ShellSection section,
) async {
  await pumpApp(tester, SalonApp(client: client));
  await backToMenu(tester);
  for (var i = 0; i < section.index; i++) {
    await press(tester, LogicalKeyboardKey.arrowDown);
  }
  await press(tester, LogicalKeyboardKey.enter);
}

/// From the « Sources » tab of Settings, the third one, with the keys only.
Future<void> openSources(WidgetTester tester, FakeClient client) async {
  await open(tester, client, ShellSection.settings);
  await openSettingsTab(tester, 'Sources');
  expect(focused(tester, find.text('Manage the sources')), isTrue);
  await press(tester, LogicalKeyboardKey.enter);
}

void main() {
  testWidgets(
    'folder picker and content type: from the empty library, the arrows and Enter add a local folder',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final client = FakeClient()..tree = tree;
      await open(tester, client, ShellSection.movies);

      await press(
        tester,
        LogicalKeyboardKey.enter,
      ); // "Add a source" has the focus
      expect(focused(tester, find.text('A folder of this computer')), isTrue);
      expectReadableFocus(tester);
      await press(tester, LogicalKeyboardKey.enter);

      expect(find.text('What does this folder hold?'), findsOneWidget);
      expectReadableFocus(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);
      final series = find.descendant(
        of: find.byType(
          AlertDialog,
        ), // the menu of the app shell has a Series entry too
        matching: find.text('Series'),
      );
      expect(focused(tester, series), isTrue);
      await press(tester, LogicalKeyboardKey.enter);

      // The roots, then C:\ : each row is a button named after its folder, with its position.
      expect(find.text('Current folder: none, pick a drive'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('C:\\, 1 of 2')),
        isSemantics(isButton: true, isFocused: true),
      );
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Current folder: C:\\'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Current folder: C:\\')),
        isSemantics(isLiveRegion: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Films, 1 of 2')),
        isSemantics(isButton: true, isFocused: true),
      );
      await press(tester, LogicalKeyboardKey.enter);

      // An empty folder: the focus goes to "Up", and "Use this folder" is right above it.
      expect(find.text('Current folder: C:\\Films'), findsOneWidget);
      expect(find.text('This folder has no sub folder.'), findsOneWidget);
      expectReadableFocus(tester);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focused(tester, find.text('Use this folder')), isTrue);
      client.movieItems = [spring]; // what the index of the new folder found
      await press(tester, LogicalKeyboardKey.enter);

      expect(client.added, ['C:\\Films']);
      expect(client.addedAs.single, ('local', 'series', 'Films'));
      expect(
        find.text('Spring'),
        findsOneWidget,
      ); // back on the movies, read again
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets('Back leaves the folder picker without adding anything', (
    tester,
  ) async {
    final client = FakeClient()..tree = tree;
    await open(tester, client, ShellSection.movies);
    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Choose a folder'), findsOneWidget);

    await press(tester, LogicalKeyboardKey.escape);

    expect(client.added, isEmpty);
    expect(find.text('The library is empty'), findsOneWidget);
  }, variant: windows);

  testWidgets('an unreadable folder is written out, the folder shown stays', (
    tester,
  ) async {
    final client = FakeClient()..tree = tree;
    await tester.pumpWidget(
      MaterialApp(
        home: FolderPicker(client: client, content: 'mixed'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('C:\\'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Private'));
    await tester.pumpAndSettle();

    expect(find.text('this folder cannot be read'), findsOneWidget);
    expect(find.text('Current folder: C:\\'), findsOneWidget);
    expect(
      find.byIcon(Icons.error_outline),
      findsOneWidget,
    ); // not by colour alone
  });

  testWidgets('refusal by the daemon: the picker stays and says why', (
    tester,
  ) async {
    final client = FakeClient(
      addError: 'this folder does not exist or cannot be read',
    )..tree = tree;
    await tester.pumpWidget(
      MaterialApp(
        home: FolderPicker(client: client, content: 'mixed'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    ); // a list of drives is not a folder to save
    await tester.tap(find.text('C:\\'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Use this folder'));
    await tester.pumpAndSettle();

    expect(
      find.text('this folder does not exist or cannot be read'),
      findsOneWidget,
    );
    expect(find.text('Choose a folder'), findsOneWidget);
  });

  testWidgets(
    'the list shows each source with its kind, last scan and scan progress',
    (tester) async {
      final client =
          FakeClient(
              known: [
                Source(
                  's1',
                  'C:\\Films',
                  name: 'Films',
                  kind: 'local',
                  lastScanAt: DateTime.utc(2026, 11, 19, 10),
                ),
              ],
            )
            ..progress = [
              const IndexProgress('running', found: 2),
              const IndexProgress('done', found: 5),
            ];
      await openSources(tester, client);

      expect(find.text('Local folder · C:\\Films'), findsOneWidget);
      expect(find.text('Scan running: 2 files found so far'), findsOneWidget);
      expect(find.textContaining('Last scan: 2026-11-19'), findsOneWidget);

      await tester.pump(
        const Duration(seconds: 1),
      ); // asked again while it runs
      await tester.pumpAndSettle();
      expect(find.text('Scan done: 5 files found'), findsOneWidget);
    },
    variant: windows,
  );

  group('scan again', () {
    const films = Source('s1', 'C:\\Films', name: 'Films', kind: 'local');
    const shows = Source('s2', 'C:\\Shows', name: 'Shows', kind: 'local');
    const second = Duration(seconds: 1);

    IndexProgress done(String information, {int left = 0}) => IndexProgress(
      'done',
      found: 5,
      enrichment: Enrichment(information, left: left),
    );

    /// The messages sent to the screen reader.
    List<String> recordAnnouncements(WidgetTester tester) {
      final announced = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockDecodedMessageHandler<dynamic>(
        SystemChannels.accessibility,
        (m) async {
          if (m['type'] == 'announce') {
            announced.add(m['data']['message'] as String);
          }
        },
      );
      addTearDown(
        () => messenger.setMockDecodedMessageHandler<dynamic>(
          SystemChannels.accessibility,
          null,
        ),
      );
      return announced;
    }

    testWidgets(
      'keys only: unavailable while it runs, the focus stays, its start and its ends are announced',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final client = FakeClient(known: [films])
          ..progress = [const IndexProgress('idle')];
        await openSources(tester, client);
        final announced = recordAnnouncements(tester);

        await press(tester, LogicalKeyboardKey.arrowDown);
        final action = find.bySemanticsLabel('Scan Films again, 1 of 1');
        expect(
          tester.getSemantics(action),
          isSemantics(isButton: true, isFocused: true, isEnabled: true),
        );
        expectReadableFocus(tester);

        client.progress = [const IndexProgress('running', found: 2)];
        await press(tester, LogicalKeyboardKey.enter);
        expect(client.scanned, ['s1']);
        expect(announced, ['The scan of Films has started.']);
        expect(find.text('Scan running: 2 files found so far'), findsOneWidget);
        expect(
          tester.getSemantics(action),
          isSemantics(isButton: true, isFocused: true, isEnabled: false),
        );
        await press(tester, LogicalKeyboardKey.enter);
        expect(client.scanned, ['s1']); // not asked twice

        // The scan is over, its information is not: the page goes on asking.
        client.progress = [done('running')];
        await tester.pump(second);
        await tester.pumpAndSettle();
        expect(
          find.text('Fetching the information and the posters…'),
          findsOneWidget,
        );
        expect(
          announced.last,
          'Films. Scan done: 5 files found. Fetching the information and the posters…',
        );
        expect(
          tester.getSemantics(action),
          isSemantics(isButton: true, isFocused: true, isEnabled: true),
        );

        client.progress = [done('done')];
        await tester.pump(second);
        await tester.pumpAndSettle();
        expect(announced, hasLength(3));
        expect(announced.last, 'Films. Information and posters up to date');
        expect(focused(tester, find.text('Scan again')), isTrue);
        semantics.dispose();
      },
      variant: windows,
    );

    testWidgets(
      'a refused token says what to do without blaming the connection, and its end is announced',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final client = FakeClient(known: [films])..progress = [done('running')];
        await openSources(tester, client);
        final announced = recordAnnouncements(tester);

        client.progress = [done('token_refused', left: 3)];
        await tester.pump(second);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Install the latest version of DVL'),
          findsOneWidget,
        );
        expect(find.textContaining('personal TMDB token'), findsOneWidget);
        expect(find.textContaining('internet'), findsNothing);
        expect(
          announced.single,
          startsWith('Films. Information missing: TMDB refused the token'),
        );
        semantics.dispose();
      },
      variant: windows,
    );

    testWidgets('a 409 is written out, and the running scan shows', (
      tester,
    ) async {
      final client = FakeClient(known: [films])
        ..progress = [const IndexProgress('idle')]
        ..scanRefusal = DaemonException(
          'this source is already being indexed',
          code: 'conflict',
        );
      await openSources(tester, client);

      await press(tester, LogicalKeyboardKey.arrowDown);
      client.progress = [const IndexProgress('running', found: 4)];
      await press(tester, LogicalKeyboardKey.enter);

      final message = find.text(
        'Films is already being scanned: wait for the end of this scan.',
      );
      expect(message, findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Scan running: 4 files found so far'), findsOneWidget);
      expect(focused(tester, find.text('Scan again')), isTrue);
      client.progress = [done('done')];
      await tester.pump(second);
      await tester.pumpAndSettle();
      expect(find.text('Scan done: 5 files found'), findsOneWidget);
    }, variant: windows);

    for (final (name, progress, icon, text) in [
      (
        'no token',
        done('no_token', left: 3),
        Icons.key_off_outlined,
        'no TMDB token is set',
      ),
      (
        'no token, and no scan since the daemon started',
        const IndexProgress(
          'idle',
          enrichment: Enrichment('no_token', left: 3),
        ),
        Icons.key_off_outlined,
        'no TMDB token is set',
      ),
      (
        'a token TMDB refused',
        done('token_refused', left: 3),
        Icons.block,
        'TMDB refused the token of DVL',
      ),
      (
        'TMDB unreachable',
        done('unavailable', left: 3),
        Icons.cloud_off_outlined,
        'could not be fetched from TMDB',
      ),
      (
        'a failure of the daemon',
        done('failed'),
        Icons.cloud_off_outlined,
        'could not be fetched from TMDB',
      ),
    ]) {
      testWidgets('missing information is explained, with an icon: $name', (
        tester,
      ) async {
        await openSources(
          tester,
          FakeClient(known: [films])..progress = [progress],
        );

        expect(find.textContaining(text), findsOneWidget);
        expect(
          find.textContaining('Scan again'),
          findsNWidgets(2),
        ); // what to do
        expect(find.byIcon(icon), findsOneWidget);
      }, variant: windows);
    }

    testWidgets('the name of the action says which source, and where it is', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openSources(tester, FakeClient(known: [films, shows]));
      for (final name in [
        'Scan Films again, 1 of 2',
        'Scan Shows again, 2 of 2',
      ]) {
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(
          tester.getSemantics(find.bySemanticsLabel(name)),
          isSemantics(isButton: true, isFocused: true),
        );
      }
      semantics.dispose();
    }, variant: windows);

    testWidgets('nothing is said when no information is missing', (
      tester,
    ) async {
      // While a scan runs, the daemon still gives the state of the information of the one before.
      for (final progress in [
        done('no_token'),
        done('idle'),
        const IndexProgress(
          'running',
          enrichment: Enrichment('unavailable', left: 3),
        ),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: SourcesPage(
              key: UniqueKey(),
              client: FakeClient(known: [films])..progress = [progress],
              defaultShareUrl: '',
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(find.textContaining('Scan '), findsWidgets);
        expect(find.textContaining('nformation'), findsNothing);
      }
      await tester.pumpWidget(const SizedBox()); // stops the poll
    });
  });

  testWidgets(
    'removal confirmation: the focus is on Cancel, and Back returns to the settings',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final client = FakeClient(
        known: [const Source('s1', 'C:\\Films', name: 'Films', kind: 'local')],
      );
      await openSources(tester, client);
      expect(focused(tester, find.text('Add a source')), isTrue);
      expectReadableFocus(tester);

      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(
        tester,
        LogicalKeyboardKey.arrowRight,
      ); // after « Scan again »
      expect(focused(tester, find.text('Remove')), isTrue);
      // The source is named in the spoken label, not only in the tooltip NVDA does not read.
      expect(
        tester.getSemantics(find.bySemanticsLabel('Remove Films, 1 of 1')),
        isSemantics(isButton: true, isFocused: true),
      );
      await press(tester, LogicalKeyboardKey.enter);

      expect(find.text('Remove Films?'), findsOneWidget);
      expect(find.textContaining('will leave the library'), findsOneWidget);
      expect(focused(tester, find.text('Cancel')), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      expect(client.removed, isEmpty);

      await press(
        tester,
        LogicalKeyboardKey.enter,
      ); // Remove has the focus back
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.enter);

      expect(client.removed, ['s1']);
      expect(find.text('Films was removed.'), findsOneWidget);
      expect(find.text('No source yet: the library is empty.'), findsOneWidget);

      await press(tester, LogicalKeyboardKey.escape);
      expect(focused(tester, find.text('Manage the sources')), isTrue);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets('the source of an extension has no address and no Remove', (
    tester,
  ) async {
    await openSources(
      tester,
      FakeClient(
        known: [const Source('s1', '', name: 'Films', kind: 'extension')],
      ),
    );

    expect(
      find.text('Videos of an extension · removed with the extension'),
      findsOneWidget,
    );
    expect(find.text('Remove'), findsNothing);
    expect(find.text('Scan again'), findsOneWidget);
  }, variant: windows);

  testWidgets('a removal refused by the daemon is written out', (tester) async {
    final client =
        FakeClient(
            known: [
              const Source('s1', 'C:\\Films', name: 'Films', kind: 'local'),
            ],
          )
          ..removeError =
              'this source is being indexed: remove it once the index is done';
    await openSources(tester, client);

    await tester.tap(find.byTooltip('Remove Films'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();

    expect(find.textContaining('being indexed'), findsOneWidget);
    expect(find.text('Films'), findsOneWidget);
  }, variant: windows);

  group('network share', () {
    /// From the « Sources » tab of Settings to the share form, with the keys only.
    Future<void> openShareForm(WidgetTester tester, FakeClient client) async {
      await openSources(tester, client);
      await press(tester, LogicalKeyboardKey.enter); // "Add a source"
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester, find.text('A network share (WebDAV)')), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Add a network share'), findsOneWidget);
    }

    Finder field(String label) => find.widgetWithText(TextField, label);

    /// Types into the focused field, as a keyboard would (the arrows have moved the focus there).
    Future<void> type(WidgetTester tester, String label, String text) async {
      expect(focused(tester, field(label)), isTrue);
      await tester.enterText(field(label), text);
      await tester.pumpAndSettle();
    }

    /// Enter in the focused text field: the platform sends it as the field's action, not as a key.
    Future<void> submit(WidgetTester tester) async {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    bool hidden(WidgetTester tester, String label) => tester
        .widget<EditableText>(
          find.descendant(
            of: field(label),
            matching: find.byType(EditableText),
          ),
        )
        .obscureText;

    testWidgets(
      'a full add with a login, keys only: the name follows the host, Enter adds',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final client = FakeClient();
        await openShareForm(tester, client);

        expectReadableFocus(tester);
        // The address has the focus first, prefilled with the demo share; the name follows it.
        expect(find.text('http://127.0.0.1:8080/media'), findsOneWidget);
        await type(tester, 'Address', 'http://nas.local:5005/media');
        expect(find.text('nas.local'), findsOneWidget);

        await press(tester, LogicalKeyboardKey.arrowDown);
        await type(tester, 'User name (optional)', 'demo');
        await press(tester, LogicalKeyboardKey.arrowDown);
        await type(tester, 'Password (optional)', 'pw-123');
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(focused(tester, find.text('Show the password')), isTrue);
        await press(tester, LogicalKeyboardKey.arrowDown);
        await type(tester, 'Name', 'Living-room NAS');
        // Down reaches the chip nearest the middle of the field, the one chosen by default.
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(focused(tester, find.text('Movies and series')), isTrue);
        await press(tester, LogicalKeyboardKey.arrowLeft);
        await press(tester, LogicalKeyboardKey.arrowLeft);
        await press(tester, LogicalKeyboardKey.enter);
        expect(
          tester.getSemantics(find.text('Movies')),
          isSemantics(isButton: true, isSelected: true, isFocused: true),
        );

        await press(tester, LogicalKeyboardKey.arrowUp);
        expect(focused(tester, field('Name')), isTrue);
        await submit(tester);

        expect(client.added, ['http://nas.local:5005/media']);
        expect(client.addedAs.single, ('webdav', 'movies', 'Living-room NAS'));
        expect(client.addedLogins.single, ('demo', 'pw-123'));
        // Back on the sources, which list it and its scan.
        expect(
          find.text('The source was added and its scan has started.'),
          findsOneWidget,
        );
        expect(
          find.text('Network share · http://nas.local:5005/media'),
          findsOneWidget,
        );
        semantics.dispose();
      },
      variant: windows,
    );

    testWidgets(
      'the connection test writes its outcome with an icon and saves nothing',
      (tester) async {
        final client = FakeClient();
        await openShareForm(tester, client);
        await press(tester, LogicalKeyboardKey.arrowDown);
        await type(tester, 'User name (optional)', 'demo');

        await tester.tap(find.text('Test the connection'));
        await tester.pumpAndSettle();

        const works =
            'The connection works: the share accepts this login. It can be added.';
        expect(find.text(works), findsOneWidget);
        expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
        expect(client.checked.single, (
          'http://127.0.0.1:8080/media',
          'demo',
          '',
        ));
        expect(client.added, isEmpty);
      },
      variant: windows,
    );

    testWidgets(
      'a refused login is written under the user name, which takes the focus, and announced',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final client = FakeClient()
          ..shareRefusal = DaemonException(
            'http://127.0.0.1:8080/media refused the login (401)',
            code: 'share_login_refused',
          );
        await openShareForm(tester, client);
        tester.takeAnnouncements(); // the title, read on arrival

        await submit(
          tester,
        ); // Enter in the address adds; the daemon checks first

        expect(client.added, isEmpty);
        expect(find.text('Add a network share'), findsOneWidget); // still there
        final refused = find.textContaining('Login refused:');
        expect(
          refused,
          findsNWidgets(2),
        ); // under the field, and in the outcome line
        expect(find.byIcon(Icons.lock_outline), findsOneWidget);
        expect(focused(tester, field('User name (optional)')), isTrue);
        final announced = tester.takeAnnouncements().single;
        expect(announced.message, startsWith('Login refused:'));
        expect(announced.assertiveness, Assertiveness.assertive);
        expectReadableFocus(tester);
        semantics.dispose();
      },
      variant: windows,
    );

    testWidgets(
      'an unreachable share is written under the address, and says what to do',
      (tester) async {
        final client = FakeClient()
          ..shareRefusal = DaemonException(
            'cannot reach http://nas.local/media',
            code: 'source_unreachable',
          );
        await openShareForm(tester, client);
        await press(
          tester,
          LogicalKeyboardKey.arrowDown,
        ); // away from the address

        await tester.tap(find.text('Test the connection'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Unreachable: the share does not answer.'),
          findsNWidgets(2),
        );
        expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
        expect(find.textContaining('the NAS is on'), findsNWidgets(2));
        expect(focused(tester, field('Address')), isTrue);
        expect(client.added, isEmpty);
      },
      variant: windows,
    );

    testWidgets('Back closes the form without saving', (tester) async {
      final client = FakeClient();
      await openShareForm(tester, client);
      await type(tester, 'Address', 'http://nas.local/media');

      await press(tester, LogicalKeyboardKey.escape);

      expect(find.text('Add a network share'), findsNothing);
      expect(client.added, isEmpty);
      expect(client.checked, isEmpty);
      expect(find.text('No source yet: the library is empty.'), findsOneWidget);
    }, variant: windows);

    testWidgets(
      'a password without a user name is refused under the user name, before any call',
      (tester) async {
        final client = FakeClient();
        await openShareForm(tester, client);
        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.arrowDown);
        await type(tester, 'Password (optional)', 'pw-123');

        await tester.tap(find.text('Test the connection'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Type the user name that goes with this password, or clear the password.',
          ),
          findsNWidgets(2), // under the field, and in the outcome line
        );
        expect(focused(tester, field('User name (optional)')), isTrue);
        expect(client.checked, isEmpty);
        expect(client.added, isEmpty);
      },
      variant: windows,
    );

    testWidgets(
      'Cancel and Back wait while the share is being added, then the list shows it',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final client = FakeClient()..addHeld = Completer<void>();
        await openShareForm(tester, client);
        await tester.tap(find.text('Add the share'));
        await tester.pumpAndSettle();
        tester.takeAnnouncements();

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await press(tester, LogicalKeyboardKey.escape);

        expect(find.text('Add a network share'), findsOneWidget); // still there
        final waits = tester.takeAnnouncements();
        expect(waits, hasLength(2));
        for (final announcement in waits) {
          expect(
            announcement.message,
            'The share is being added: wait for the answer.',
          );
          expect(announcement.assertiveness, Assertiveness.assertive);
        }

        client.addHeld!.complete();
        await tester.pumpAndSettle();
        expect(find.text('Add a network share'), findsNothing);
        expect(
          find.text('The source was added and its scan has started.'),
          findsOneWidget,
        );
        expect(
          find.text('Network share · http://127.0.0.1:8080/media'),
          findsOneWidget,
        );
        semantics.dispose();
      },
      variant: windows,
    );

    testWidgets('the password stays hidden until « Show the password »', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final client = FakeClient();
      await openShareForm(tester, client);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await type(tester, 'Password (optional)', 'pw-123');
      expect(hidden(tester, 'Password (optional)'), isTrue);
      expect(
        tester.getSemantics(find.text('Show the password')),
        isSemantics(isButton: true, isSelected: false),
      );

      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.enter);

      expect(hidden(tester, 'Password (optional)'), isFalse);
      expect(
        tester.getSemantics(find.text('Show the password')),
        isSemantics(isButton: true, isSelected: true, isFocused: true),
      );
      expectReadableFocus(tester);
      semantics.dispose();
    }, variant: windows);
  });
}
