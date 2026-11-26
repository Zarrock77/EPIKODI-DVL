import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/player_link.dart';
import 'package:salon_desktop/player_page.dart';

class FakeClient implements DaemonClient {
  FakeClient({
    this.known = const [],
    this.result,
    this.unreachable = false,
    this.addError,
    this.pairingError,
  });

  List<Source> known;
  ScanResult? result;
  bool unreachable;
  String? addError;
  String? pairingError;
  int pairings = 0;
  final added = <String>[];
  List<PairedDevice> paired = [
    const PairedDevice('d1', 'Pixel 8'),
    const PairedDevice('d2', 'Galaxy'),
  ];
  String? devicesError;
  final revoked = <String>[];

  /// The kind, content and name of each source added, in order.
  final addedAs = <(String, String, String)>[];
  final removed = <String>[];
  String? removeError;

  /// Answers of `indexProgress`, one per call; the last one stays.
  List<IndexProgress> progress = [const IndexProgress('done', found: 3)];

  /// The folder listings by path (null: the roots); a missing path is refused as unreadable.
  Map<String?, FolderList> tree = const {
    null: FolderList(null, null, [Folder(r'C:\', r'C:\')]),
  };

  /// The profiles of the daemon, in creation order.
  List<Profile> household = [
    const Profile(1, 'Camille'),
    const Profile(2, 'Sam', avatar: 'fox', avatarUrl: '/avatars/fox'),
  ];

  /// The active profile; null before the TV chose one.
  int? activeId = 1;
  String? profilesError;

  /// The reasons the daemon gives to refuse an activation, a creation or change, a deletion.
  String? activateError;
  String? saveError;
  String? deleteError;
  final activated = <int>[];

  /// The name and avatar of each profile created, in order.
  final created = <(String, String?)>[];

  /// The id, name and avatar of each change, in order.
  final changed = <(int, String, String?)>[];
  final deleted = <int>[];
  List<AvatarChoice> avatarChoices = const [
    AvatarChoice('dvl', 'DVL logo', '/avatars/dvl'),
    AvatarChoice('fox', 'Fox', '/avatars/fox'),
    AvatarChoice('owl', 'Owl', '/avatars/owl'),
  ];
  String? avatarsError;

  @override
  Future<List<Profile>> profiles() async {
    if (profilesError != null) throw DaemonException(profilesError!);
    return List.of(household);
  }

  @override
  Future<Profile?> activeProfile() async =>
      household.where((p) => p.id == activeId).firstOrNull;

  @override
  Future<Profile> activateProfile(int id) async {
    if (activateError != null) throw DaemonException(activateError!);
    activated.add(id);
    activeId = id;
    return household.firstWhere((p) => p.id == id);
  }

  @override
  Future<Profile> createProfile(String name, {String? avatar}) async {
    if (saveError != null) throw DaemonException(saveError!);
    created.add((name, avatar));
    final id = household.map((p) => p.id).fold(0, (a, b) => a > b ? a : b) + 1;
    final profile = Profile(id, name, avatar: avatar);
    household = [...household, profile];
    return profile;
  }

  @override
  Future<Profile> changeProfile(
    int id, {
    required String name,
    String? avatar,
  }) async {
    if (saveError != null) throw DaemonException(saveError!);
    changed.add((id, name, avatar));
    final profile = Profile(id, name, avatar: avatar);
    household = [for (final p in household) p.id == id ? profile : p];
    return profile;
  }

  @override
  Future<void> deleteProfile(int id) async {
    if (deleteError != null) throw DaemonException(deleteError!);
    deleted.add(id);
    household = [...household.where((p) => p.id != id)];
  }

  @override
  Future<List<AvatarChoice>> avatars() async {
    if (avatarsError != null) throw DaemonException(avatarsError!);
    return avatarChoices;
  }

  @override
  String get baseUrl => 'http://192.168.1.10:8000';

  @override
  Map<String, String> get authHeaders => {'Authorization': 'Bearer t0k'};

  @override
  String streamUrl(String sourceId, String path) =>
      'http://daemon/sources/$sourceId/stream?path=$path';

  @override
  Future<List<PairedDevice>> devices() async {
    if (devicesError != null) throw DaemonException(devicesError!);
    return List.of(paired);
  }

  @override
  Future<void> revokeDevice(String id) async {
    revoked.add(id);
    paired.removeWhere((d) => d.id == id);
  }

  @override
  Future<List<Source>> sources() async {
    if (unreachable) {
      throw DaemonException('Cannot reach the daemon at http://test.');
    }
    return known;
  }

  @override
  Future<Source> addSource(
    String url, {
    required String name,
    String kind = 'webdav',
    String content = 'mixed',
    String? username,
    String? password,
  }) async {
    if (addError != null) throw DaemonException(addError!);
    added.add(url);
    addedAs.add((kind, content, name));
    final source = Source(
      's${known.length + 1}',
      url,
      name: name,
      kind: kind,
      content: content,
    );
    known = [...known, source];
    return source;
  }

  @override
  Future<void> removeSource(String id) async {
    if (removeError != null) throw DaemonException(removeError!);
    removed.add(id);
    known = [...known.where((s) => s.id != id)];
  }

  @override
  Future<IndexProgress> indexProgress(String sourceId) async =>
      progress.length > 1 ? progress.removeAt(0) : progress.single;

  @override
  Future<FolderList> folders([String? path]) async =>
      tree[path] ?? (throw DaemonException('this folder cannot be read'));

  @override
  Future<ScanResult> scan(String sourceId) async => result!;

  @override
  Future<PairingCode> createPairingCode() async {
    if (pairingError != null) throw DaemonException(pairingError!);
    return PairingCode('12345${++pairings}', const Duration(seconds: 120));
  }
}

ScanResult scan({List<String> errors = const [], String tmdb = 'ok'}) =>
    ScanResult(
      items: const [
        MediaItem(
          path: '/Films/Big.Buck.Bunny.2008.mkv',
          kind: 'movie',
          title: 'Big Buck Bunny',
          year: 2008,
          metadata: Metadata(
            title: 'Big Buck Bunny',
            year: 2008,
            overview: 'A giant rabbit.',
            rating: 6.4,
          ),
        ),
        MediaItem(path: '/Films/Spring.mp4', kind: 'movie', title: 'Spring'),
        MediaItem(
          path: '/Series/Demo.Show.S01E02.mkv',
          kind: 'episode',
          title: 'Demo Show',
          season: 1,
          episode: 2,
        ),
      ],
      errors: errors,
      tmdb: tmdb,
      attribution: 'This product uses the TMDB API but is not endorsed or certified by TMDB.',
    );

/// The 1920 × 1080 design canvas, so that the menu and the library are laid out as on the TV.
void useTvScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// From the Home entry of the menu, opens Movies: the library lives there until #115.
Future<void> openMovies(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
  await tester.pumpAndSettle();
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
}

/// Pumps the whole app on the TV canvas, then chooses the profile that has the focus on « Who is
/// watching? » (the active one), as a user would, to reach the app shell.
Future<void> pumpApp(WidgetTester tester, SalonApp app) async {
  useTvScreen(tester);
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
}

/// Opens the app, chooses the active profile, then opens Movies.
Future<void> open(WidgetTester tester, FakeClient client) async {
  await pumpApp(tester, SalonApp(client: client));
  await openMovies(tester);
}

/// The daemon side of the player channel, replaced by a controller the test pushes commands into.
class FakeLink implements PlayerLink {
  final controller = StreamController<PlayCommand>.broadcast();

  @override
  Stream<PlayCommand> get commands => controller.stream;

  @override
  Stream<bool> get pauses => const Stream.empty();

  @override
  String? token;

  @override
  Duration get retryDelay => Duration.zero;

  @override
  void start() {}

  /// Every volume reported, as `(level, muted)`.
  final volumes = <(int, bool)>[];

  @override
  void reportVolume(int level, bool muted) => volumes.add((level, muted));

  // Only a real PlayerPage starts a session, and the tests replace it (no libmpv there).
  @override
  PlaybackSession started(
    NowPlaying media, {
    Duration duration = Duration.zero,
  }) => throw UnimplementedError();

  @override
  Future<void> close() async {}
}

final windows = TargetPlatformVariant.only(TargetPlatform.windows);

void main() {
  testWidgets('lists the scanned media and details the first one', (
    tester,
  ) async {
    await open(
      tester,
      FakeClient(known: [const Source('s1', 'http://nas/m')], result: scan()),
    );

    expect(find.text('Big Buck Bunny (2008)'), findsWidgets);
    expect(find.text('Spring'), findsOneWidget);
    expect(find.text('Demo Show, season 01 episode 02'), findsOneWidget);
    expect(find.text('A giant rabbit.'), findsOneWidget);
    expect(
      find.textContaining('TMDB API'),
      findsOneWidget,
    ); // attribution is required
  }, variant: windows);

  testWidgets(
    'arrow keys move the focus and update the details, no mouse needed',
    (tester) async {
      await open(
        tester,
        FakeClient(known: [const Source('s1', 'http://nas/m')], result: scan()),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();

      expect(
        find.text('No description available.'),
        findsOneWidget,
      ); // "Spring" has no metadata
      expect(find.text('File: /Films/Spring.mp4'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(find.text('A giant rabbit.'), findsOneWidget);
    },
    variant: windows,
  );

  testWidgets(
    'the arrow keys reach the last of 20 movies, which scrolls into view',
    (tester) async {
      final movies = [
        for (var i = 1; i <= 20; i++)
          MediaItem(
            path: '/Films/Movie.$i.mkv',
            kind: 'movie',
            title: 'Movie $i',
          ),
      ];
      await open(
        tester,
        FakeClient(
          known: [const Source('s1', 'http://nas/m')],
          result: ScanResult(
            items: movies,
            errors: const [],
            tmdb: 'ok',
            attribution: 'TMDB',
          ),
        ),
      );

      for (var i = 1; i < 20; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
      }

      expect(find.text('File: /Films/Movie.20.mkv'), findsOneWidget);
      final tile = tester.getRect(find.widgetWithText(InkWell, 'Movie 20'));
      expect(
        tile.bottom,
        lessThanOrEqualTo(
          tester.view.physicalSize.height / tester.view.devicePixelRatio,
        ),
      );
    },
    variant: windows,
  );

  testWidgets(
    'the built-in speech synthesis reads each item that gets the focus',
    (tester) async {
      final spoken = <String>[];
      await pumpApp(
        tester,
        SalonApp(
          client: FakeClient(
            known: [const Source('s1', 'http://nas/m')],
            result: scan(),
          ),
          speak: (text) async => spoken.add(text),
        ),
      );
      await openMovies(tester);
      expect(spoken, [
        'Camille, profile',
        'Home, selected',
        'Movies',
        'Big Buck Bunny (2008)',
      ]);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(spoken.last, 'Spring');
    },
    variant: windows,
  );

  testWidgets('the focused item is flagged as focused for the screen reader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(
      tester,
      FakeClient(known: [const Source('s1', 'http://nas/m')], result: scan()),
    );

    expect(
      tester.getSemantics(
        find.bySemanticsLabel('Big Buck Bunny (2008), rated 6.4 out of 10'),
      ),
      isSemantics(
        isButton: true,
        isFocusable: true,
        isFocused: true,
        isSelected: true,
      ),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(
        find.widgetWithText(InkWell, 'Spring'),
      ), // the details title is also 'Spring'
      isSemantics(isFocused: true, isSelected: true),
    );
    expect(
      tester.getSemantics(
        find.bySemanticsLabel('Big Buck Bunny (2008), rated 6.4 out of 10'),
      ),
      isSemantics(isFocused: false, isSelected: false),
    );
    semantics.dispose();
  }, variant: windows);

  testWidgets('every item has a spoken label with its rating', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(
      tester,
      FakeClient(known: [const Source('s1', 'http://nas/m')], result: scan()),
    );

    expect(
      find.bySemanticsLabel('Big Buck Bunny (2008), rated 6.4 out of 10'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('Demo Show, season 01 episode 02'),
      findsOneWidget,
    );
    semantics.dispose();
  }, variant: windows);

  testWidgets(
    'warnings are written out when part of the library or TMDB is missing',
    (tester) async {
      await open(
        tester,
        FakeClient(
          known: [const Source('s1', 'http://nas/m')],
          result: scan(
            errors: ['http://nas/m/private/ answered 403'],
            tmdb: 'unavailable',
          ),
        ),
      );

      expect(
        find.textContaining('1 folder(s) could not be read'),
        findsOneWidget,
      );
      expect(find.textContaining('TMDB cannot be reached'), findsOneWidget);
    },
    variant: windows,
  );

  testWidgets(
    'an empty library offers to add a source, and a network share still uses the WebDAV form',
    (tester) async {
      final client = FakeClient(result: scan());
      await open(tester, client);

      expect(find.text('The library is empty.'), findsOneWidget);
      final add = find.text('Add a source');
      expect(Focus.of(tester.element(add)).hasFocus, isTrue);

      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('A network share (WebDAV)'));
      await tester.pumpAndSettle();
      expect(find.text('Add a WebDAV source'), findsOneWidget);
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();

      expect(client.added, ['http://127.0.0.1:8080/media']);
      expect(client.addedAs.single.$1, 'webdav');
      expect(find.text('Spring'), findsOneWidget);
    },
    variant: windows,
  );

  testWidgets('a refused share keeps the form and says why', (tester) async {
    await open(
      tester,
      FakeClient(
        addError: 'put the login in username and password, not in the url',
      ),
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Add a source'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A network share (WebDAV)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    expect(find.text('Add a WebDAV source'), findsOneWidget);
    expect(find.textContaining('not in the url'), findsOneWidget);
  }, variant: windows);

  testWidgets('every source is scanned, and one that fails is written out', (
    tester,
  ) async {
    final client = _FailingScan(
      known: const [
        Source('s1', 'http://nas/m', name: 'nas'),
        Source('s2', r'C:\Films', name: 'Films', kind: 'local'),
      ],
      result: scan(),
    );
    await open(tester, client);

    expect(find.text('Spring'), findsOneWidget);
    expect(
      find.text(
        'This source could not be scanned: nas: the share cannot be reached',
      ),
      findsOneWidget,
    );
  }, variant: windows);

  testWidgets('an unreachable daemon shows a message and Retry works', (
    tester,
  ) async {
    final client = FakeClient(unreachable: true, result: scan());
    await open(tester, client);

    expect(find.textContaining('Cannot reach the daemon'), findsOneWidget);

    client
      ..unreachable = false
      ..known = [const Source('s1', 'http://nas/m')];
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Spring'), findsOneWidget);
  }, variant: windows);

  testWidgets(
    'a play command from the daemon opens the player, and a new one replaces it',
    (tester) async {
      final link = FakeLink();
      await pumpApp(
        tester,
        SalonApp(
          client: FakeClient(
            known: [const Source('s1', 'http://nas/m')],
            result: scan(),
          ),
          link: link,
          playerBuilder: (command) =>
              Text('playing ${command.title} from ${command.url}'),
        ),
      );
      await openMovies(tester);

      link.controller.add(
        const PlayCommand(url: 'http://nas/a.mp4', title: 'A'),
      );
      await tester.pumpAndSettle();
      expect(find.text('playing A from http://nas/a.mp4'), findsOneWidget);

      link.controller.add(
        const PlayCommand(url: 'http://nas/b.mp4', title: 'B'),
      );
      await tester.pumpAndSettle();
      expect(find.text('playing B from http://nas/b.mp4'), findsOneWidget);
      expect(find.textContaining('playing A'), findsNothing);

      // One back gets to the library: the first video was not left under the second one.
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      expect(navigator.canPop(), isTrue);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(navigator.canPop(), isFalse);
      expect(find.text('Spring'), findsOneWidget);
    },
    variant: windows,
  );

  testWidgets('the app reports its volume at start and on each change', (
    tester,
  ) async {
    final link = FakeLink();
    await pumpApp(
      tester,
      SalonApp(
        client: FakeClient(
          known: [const Source('s1', 'http://nas/m')],
          result: scan(),
        ),
        link: link,
      ),
    );
    expect(link.volumes, [(100, false)]);
    await openMovies(tester);

    PlayerVolumeScope.of(tester.element(find.text('Spring')))
      ..setLevel(80)
      ..toggleMute();

    expect(link.volumes, [(100, false), (80, false), (80, true)]);
  }, variant: windows);

  test(
    'a play command gets the token only for a URL that points to the daemon',
    () {
      final client = FakeClient();
      const auth = {'Authorization': 'Bearer t0k'};

      expect(
        headersFor(
          client,
          'http://192.168.1.10:8000/sources/s1/stream?path=a.mp4',
        ),
        auth,
      );
      expect(headersFor(client, 'http://nas/a.mp4'), isNull);
      expect(
        headersFor(client, 'http://192.168.1.10:8000.evil.com/a.mp4'),
        isNull,
      );
      expect(headersFor(client, 'http://192.168.1.10:80001/a.mp4'), isNull);
      expect(headersFor(client, 'http://192.168.1.10/a.mp4'), isNull);
      expect(headersFor(client, 'https://192.168.1.10:8000/a.mp4'), isNull);
      expect(headersFor(client, 'not a url'), isNull);
    },
  );

  testWidgets(
    'the library has a button that opens the pairing dialog with the code',
    (tester) async {
      await open(
        tester,
        FakeClient(known: [const Source('s1', 'http://nas/m')], result: scan()),
      );

      await tester.tap(find.text('Pair a phone'));
      await tester.pump();
      await tester.pump();

      expect(find.text('1 2 3 4 5 1'), findsOneWidget);
    },
    variant: windows,
  );

  testWidgets('the library has a button that opens the paired phones dialog', (
    tester,
  ) async {
    await open(
      tester,
      FakeClient(known: [const Source('s1', 'http://nas/m')], result: scan()),
    );

    await tester.tap(find.text('Paired phones'));
    await tester.pumpAndSettle();

    expect(find.text('Pixel 8'), findsOneWidget);
  }, variant: windows);
}

/// The first source answers 502, the others scan normally.
class _FailingScan extends FakeClient {
  _FailingScan({super.known, super.result});

  @override
  Future<ScanResult> scan(String sourceId) async => sourceId == 's1'
      ? throw DaemonException('the share cannot be reached')
      : super.scan(sourceId);
}
