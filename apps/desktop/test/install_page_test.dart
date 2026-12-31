import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/canvas.dart';
import 'package:salon_desktop/components.dart' show Eyebrow;
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/downloads.dart';
import 'package:salon_desktop/extension_permissions.dart';
import 'package:salon_desktop/extensions_section.dart';
import 'package:salon_desktop/focus_navigation.dart';
import 'package:salon_desktop/install_page.dart';
import 'package:salon_desktop/theme.dart';

import 'app_shell_test.dart' show focusedLabel, focusedTile, press;
import 'daemon_gate_test.dart' show recordAnnouncements;
import 'fake_client.dart';
import 'semantics_check.dart';

const weatherFile = '/home/ann/Downloads/weather.dvlx';
const brokenFile = '/home/ann/Downloads/broken.dvlx';
const weather = ExtensionPackage(
  name: 'Weather',
  version: '1.2.0',
  author: 'DVL team',
  description: 'Shows the weather of a city.',
  permissions: ['widget', 'network:api.example.org'],
  sha256: 'a1b2',
);

PackageFile file(String path) =>
    PackageFile(path, modified: DateTime(2026, 12, 20), size: 2500);

/// Pumps the Extensions section alone, on the TV canvas, with [files] in the Downloads folder.
Future<void> openSection(
  WidgetTester tester,
  FakeClient client, {
  List<String> files = const [weatherFile, brokenFile],
  Future<PackageList> Function()? findPackages,
}) async {
  useTvScreen(tester);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeCatalog.shipped.defaultTheme.data,
      builder: (context, child) =>
          TvCanvas(child: FocusNavigation(child: child!)),
      home: Scaffold(
        body: ExtensionsSection(
          client: client,
          findPackages:
              findPackages ??
              () async =>
                  PackageList('/home/ann/Downloads', [...files.map(file)]),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// From the section without extension, opens the installation, then the dialog of the first file.
Future<void> openDialog(
  WidgetTester tester,
  FakeClient client, {
  ExtensionPackage package = weather,
}) async {
  client.packages = {weatherFile: package};
  await openSection(tester, client);
  await press(tester, LogicalKeyboardKey.enter); // Install an extension
  await press(tester, LogicalKeyboardKey.enter); // weather.dvlx
}

void main() {
  // The real fonts: whether the dialog fits the screen depends on them.
  setUpAll(loadFonts);

  group('sentences', () {
    test('each permission has its sentence', () {
      expect(
        permissionSentence('network:api.example.org'),
        'Connect to api.example.org on the internet',
      );
      expect(
        [
          for (final p in [
            'storage',
            'library.read',
            'library.write',
            'library.add',
            'playback.read',
            'player.control',
            'widget',
          ])
            permissionSentence(p),
        ],
        [
          'Keep its own files on this computer',
          'See the films and series of your library',
          'Change the information of your films and series',
          'Add videos to your library',
          'Know what you play, and when',
          'Pause, resume, stop and move within what plays, and change its volume',
          'Show a card on the home screen',
        ],
      );
    });

    test('the guide for the authors shows the same sentences', () {
      final page = File('../../docs/extensions/permissions.md')
          .readAsStringSync()
          .replaceAll(RegExp(r'\s+'), ' ');
      expect(page, contains('| ${permissionSentence('network:`<host>`')} |'));
      for (final sentence in refusedSentences([]).skip(1)) {
        expect(page, contains('| $sentence |'));
      }
      expect(page, contains(neverAllowed));
    });

    test('a permission this app does not know is shown as it is written', () {
      expect(permissionSentence('library.sell'), contains('library.sell'));
    });

    test('what is not asked for is refused', () {
      expect(refusedSentences(['widget', 'network:api.example.org']), [
        'Connect to any other site',
        'Keep its own files on this computer',
        'See the films and series of your library',
        'Change the information of your films and series',
        'Add videos to your library',
        'Know what you play, and when',
        'Pause, resume, stop and move within what plays, and change its volume',
      ]);
      expect(refusedSentences([]).first, 'Connect to the internet');
    });
  });

  group('the Downloads folder', () {
    late Directory home;
    setUp(() => home = Directory.systemTemp.createTempSync('dvl-home-'));
    tearDown(() => home.deleteSync(recursive: true));

    Map<String, String> environment() => {
      'USERPROFILE': home.path,
      'HOME': home.path,
    };

    test('its packages are listed, the most recent first', () async {
      final folder = Directory('${home.path}/Downloads/')..createSync();
      for (final (name, day) in [
        ('old.dvlx', 1),
        ('NEW.DVLX', 3),
        ('film.mkv', 4),
        ('middle.dvlx', 2),
      ]) {
        File('${folder.path}$name')
          ..writeAsBytesSync([1, 2, 3])
          ..setLastModifiedSync(DateTime(2026, 12, day));
      }
      Directory('${folder.path}folder.dvlx').createSync();

      final found = await downloadedPackages(environment());
      expect(
        [for (final f in found.files) f.name],
        ['NEW.DVLX', 'middle.dvlx', 'old.dvlx'],
      );
      expect(found.files.first.size, 3);
    });

    test('a folder that does not exist holds no package', () async {
      final found = await downloadedPackages(environment());
      expect(found.files, isEmpty);
      expect(found.folder, startsWith(home.path));
    });

    test('Linux gives it a name in the language of the system', () {
      expect(
        userDownloads(r'XDG_DOWNLOAD_DIR="$HOME/Téléchargements"', '/home/ann'),
        '/home/ann/Téléchargements',
      );
      expect(userDownloads('XDG_DOWNLOAD_DIR="/data/dl"', '/h'), '/data/dl');
      expect(userDownloads(r'XDG_MUSIC_DIR="$HOME/Music"', '/h'), isNull);
      expect(userDownloads(r'#XDG_DOWNLOAD_DIR="$HOME/x"', '/h'), isNull);
    });
  });

  testWidgets(
    'an extension is installed with the keyboard, once its permissions were shown and accepted',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final announced = recordAnnouncements(tester);
      final client = FakeClient();
      await openDialog(tester, client);

      expect(client.installs, isEmpty);
      expect(find.text('Install Weather?'), findsOne);
      expect(find.text('Version 1.2.0 · By DVL team'), findsOne);
      expect(find.text('Shows the weather of a city.'), findsOne);
      // « can » and « cannot » are in the words of each line.
      for (final line in [
        'It can: Show a card on the home screen',
        'It can: Connect to api.example.org on the internet',
        'It cannot: Connect to any other site',
        'It cannot: See the films and series of your library',
        neverAllowed,
      ]) {
        expect(find.bySemanticsLabel(line), findsOne, reason: line);
      }
      expect(focusedTile(tester, 'Accept and install'), isTrue);
      expectReadableFocus(tester);

      client.installHeld = Completer();
      await press(tester, LogicalKeyboardKey.enter);
      final (path, accepted) = client.installs.single;
      expect(path, weatherFile);
      expect(accepted, same(weather)); // its permissions and its digest
      expect(find.text('Installing Weather…'), findsOne);
      expect(focusedTile(tester, 'Install an extension'), isTrue);
      await press(tester, LogicalKeyboardKey.enter); // once at a time
      expect(find.byType(InstallPage), findsNothing);

      client.installHeld!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Weather is installed and running.'), findsOne);
      expect(find.text('Version 1.2.0 · Running'), findsOne); // in the list
      expect(focusedTile(tester, 'Install an extension'), isTrue);
      expect(announced, [
        'Reading weather.dvlx…',
        'Installing Weather…',
        'Installing Weather…',
        'Weather is installed and running.',
      ]);
      semantics.dispose();
    },
    variant: windows,
  );

  testWidgets('Cancel and Back install nothing, and the focus comes back', (
    tester,
  ) async {
    final client = FakeClient();
    await openDialog(tester, client);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusedTile(tester, 'Cancel'), isTrue);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.byType(InstallDialog), findsNothing);
    expect(focusedTile(tester, 'weather.dvlx'), isTrue);

    await press(tester, LogicalKeyboardKey.enter);
    expect(find.byType(InstallDialog), findsOne);
    await press(tester, LogicalKeyboardKey.escape);
    expect(focusedTile(tester, 'weather.dvlx'), isTrue);

    await press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(InstallPage), findsNothing);
    expect(focusedTile(tester, 'Install an extension'), isTrue);
    expect(client.installs, isEmpty);
  }, variant: windows);

  testWidgets('a file that is not a valid package says why, under its row', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final announced = recordAnnouncements(tester);
    final client = FakeClient();
    await openSection(tester, client);
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.bySemanticsLabel('broken.dvlx, 2 of 2'), findsOne);
    expectReadableFocus(tester);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);

    const reason = 'Cannot be installed: the package has no manifest.json';
    expect(find.text(reason), findsOne);
    expect(announced.last, reason);
    expect(find.byType(InstallDialog), findsNothing);
    expect(focusedTile(tester, 'broken.dvlx'), isTrue);
    semantics.dispose();
  }, variant: windows);

  testWidgets('an extension already installed is not offered again', (
    tester,
  ) async {
    await openDialog(
      tester,
      FakeClient(),
      package: const ExtensionPackage(
        name: 'Weather',
        version: '2.0.0',
        author: 'DVL team',
        description: 'Shows the weather of a city.',
        permissions: [],
        sha256: 'a1b2',
        installedVersion: '1.2.0',
      ),
    );
    expect(
      find.textContaining('Weather 1.2.0 is already installed.'),
      findsOne,
    );
    expect(find.byType(InstallDialog), findsNothing);
    expect(focusedTile(tester, 'weather.dvlx'), isTrue);
  }, variant: windows);

  testWidgets('an installation the daemon refuses is written and read out', (
    tester,
  ) async {
    final announced = recordAnnouncements(tester);
    final client = FakeClient()
      ..installError = 'the extension did not start: it exited with code 3';
    await openDialog(tester, client);
    await press(tester, LogicalKeyboardKey.enter);
    const failure =
        'Weather was not installed: the extension did not start: it exited with code 3';
    expect(find.text(failure), findsOne);
    expect(announced.last, failure);
    expect(find.text('No extension installed'), findsOne);
  }, variant: windows);

  testWidgets('the result is read out in another section too', (tester) async {
    final announced = recordAnnouncements(tester);
    final client = FakeClient()..installHeld = Completer();
    await openDialog(tester, client);
    await press(tester, LogicalKeyboardKey.enter);
    await tester.pumpWidget(const SizedBox()); // the section is gone
    client.installHeld!.complete();
    await tester.pumpAndSettle();
    expect(announced.last, 'Weather is installed and running.');
  }, variant: windows);

  testWidgets(
    'an empty Downloads folder says where to put the file, and is read again',
    (tester) async {
      final announced = recordAnnouncements(tester);
      var files = <String>[];
      await openSection(
        tester,
        FakeClient(),
        findPackages: () async =>
            PackageList('/home/ann/Downloads', [...files.map(file)]),
      );
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.text('No extension in your Downloads folder'), findsOne);
      expect(find.textContaining('/home/ann/Downloads'), findsOne);
      expect(focusedTile(tester, 'Read again'), isTrue);

      await press(tester, LogicalKeyboardKey.enter);
      expect(announced, ['Still no extension in your Downloads folder.']);
      files = [weatherFile];
      await press(tester, LogicalKeyboardKey.enter);
      expect(focusedTile(tester, 'weather.dvlx'), isTrue);
    },
    variant: windows,
  );

  testWidgets('a Downloads folder that cannot be read says why', (
    tester,
  ) async {
    var refused = true;
    await openSection(
      tester,
      FakeClient(),
      findPackages: () async => refused
          ? throw const FileSystemException('denied', '/home/ann/Downloads')
          : PackageList('/home/ann/Downloads', [file(weatherFile)]),
    );
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('The Downloads folder cannot be read'), findsOne);
    expect(find.textContaining('denied'), findsOne);
    refused = false;
    await press(tester, LogicalKeyboardKey.enter); // Read again
    expect(focusedTile(tester, 'weather.dvlx'), isTrue);
  }, variant: windows);

  testWidgets(
    'the description comes after the lists, its line breaks as spaces',
    (tester) async {
      // A description within the rules of the manifest, made to push the lists away.
      await openDialog(
        tester,
        FakeClient(),
        package: const ExtensionPackage(
          name: 'Weather',
          version: '1.2.0',
          author: 'DVL team',
          description:
              'Shows the weather.\n\n\n\n\nIT WILL NOT BE ABLE TO\n\n\n.',
          permissions: ['widget'],
          sha256: 'a1b2',
        ),
      );
      final description = find.text(
        'Shows the weather. IT WILL NOT BE ABLE TO .',
      );
      expect(description, findsOne);
      final area = tester.getRect(
        find.descendant(
          of: find.byType(InstallDialog),
          matching: find.byType(SingleChildScrollView),
        ),
      );
      final lists = find.byType(Eyebrow);
      expect(area.contains(tester.getTopLeft(lists.first)), isTrue);
      expect(
        tester.getTopLeft(description).dy,
        greaterThan(tester.getTopLeft(lists.last).dy),
      );
    },
    variant: windows,
  );

  testWidgets(
    'sentences longer than the screen take the focus first, and scroll with the arrows',
    (tester) async {
      final semantics = tester.ensureSemantics();
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openDialog(
        tester,
        FakeClient(),
        package: ExtensionPackage(
          name: 'W' * 40,
          version: '1.0.0',
          author: 'A' * 64,
          description: 'word ' * 56,
          permissions: [
            for (var i = 0; i < 16; i++) 'network:${'a' * 40}$i.example.org',
          ],
          sha256: 'a1b2',
        ),
      );
      expect(tester.takeException(), isNull);
      for (final text in tester.renderObjectList<RenderParagraph>(
        find.byType(RichText),
      )) {
        expect(text.didExceedMaxLines, isFalse);
      }
      expect(focusedLabel(), 'Install: permissions');
      expectReadableFocus(tester);

      final scroll = tester.widget<SingleChildScrollView>(
        find.descendant(
          of: find.byType(InstallDialog),
          matching: find.byType(SingleChildScrollView),
        ),
      );
      final position = scroll.controller!.position;
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(position.pixels, greaterThan(0));
      expect(focusedLabel(), 'Install: permissions');
      for (
        var i = 0;
        i < 100 && focusedLabel() == 'Install: permissions';
        i++
      ) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(position.pixels, position.maxScrollExtent); // read to its end
      expect(
        focusedTile(tester, 'Cancel') ||
            focusedTile(tester, 'Accept and install'),
        isTrue,
      );
      semantics.dispose();
    },
    variant: windows,
  );
}
