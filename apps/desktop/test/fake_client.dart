import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/player_link.dart';

/// The movies of [libraryClient]: one with a year, one without.
const bunny = CatalogueItem(
  id: 1,
  title: 'Big Buck Bunny',
  year: 2008,
  mediaId: 11,
  streamUrl: 'http://daemon/sources/1/stream?path=/Films/Big.Buck.Bunny.mkv',
);
const spring = CatalogueItem(
  id: 2,
  title: 'Spring',
  mediaId: 12,
  streamUrl: 'http://daemon/sources/1/stream?path=/Films/Spring.mp4',
);

/// The series of [libraryClient].
const demoShow = CatalogueItem(id: 1, title: 'Demo Show', year: 2019);

/// [count] movies named « Movie 1 » to « Movie [count] ».
List<CatalogueItem> manyMovies(int count) => [
  for (var i = 1; i <= count; i++)
    CatalogueItem(
      id: i,
      title: 'Movie $i',
      mediaId: 100 + i,
      streamUrl: 'http://daemon/sources/1/stream?path=/Films/Movie.$i.mkv',
    ),
];

/// A daemon with one indexed source, two movies and one series.
FakeClient libraryClient() => FakeClient(
  known: [const Source('s1', 'http://nas/m')],
  movieItems: [bunny, spring],
  seriesItems: [demoShow],
);

class FakeClient implements DaemonClient {
  FakeClient({
    this.known = const [],
    this.movieItems = const [],
    this.seriesItems = const [],
    this.unreachable = false,
    this.addError,
    this.pairingError,
  });

  List<Source> known;
  List<CatalogueItem> movieItems;
  List<CatalogueItem> seriesItems;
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

  /// The pages asked, as `(offset, limit)`, movies and series together.
  final asked = <(int, int)>[];

  /// Answers of `indexProgress`, one per call; the last one stays.
  List<IndexProgress> progress = [const IndexProgress('done', found: 3)];

  /// The folder listings by path (null: the roots); a missing path is refused as unreadable.
  Map<String?, FolderList> tree = const {
    null: FolderList(null, null, [Folder(r'C:\', r'C:\')]),
  };

  @override
  String get baseUrl => 'http://192.168.1.10:8000';

  @override
  Map<String, String> get authHeaders => {'Authorization': 'Bearer t0k'};

  void _reach() {
    if (unreachable) {
      throw DaemonException('Cannot reach the daemon at http://test.');
    }
  }

  CataloguePage _page(List<CatalogueItem> items, int offset, int limit) {
    _reach();
    asked.add((offset, limit));
    return CataloguePage(items.skip(offset).take(limit).toList(), items.length);
  }

  @override
  Future<CataloguePage> movies({
    required int offset,
    required int limit,
  }) async => _page(movieItems, offset, limit);

  @override
  Future<CataloguePage> series({
    required int offset,
    required int limit,
  }) async => _page(seriesItems, offset, limit);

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
    _reach();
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
  Future<PairingCode> createPairingCode() async {
    if (pairingError != null) throw DaemonException(pairingError!);
    return PairingCode('12345${++pairings}', const Duration(seconds: 120));
  }
}

/// A slow daemon: the catalogue only answers when the test calls [answer].
class SlowClient extends FakeClient {
  SlowClient()
    : super(
        known: [const Source('s1', 'http://nas/m')],
        movieItems: [bunny, spring],
        seriesItems: [demoShow],
      );

  final _answered = Completer<void>();

  void answer() => _answered.complete();

  @override
  Future<CataloguePage> movies({
    required int offset,
    required int limit,
  }) async {
    await _answered.future;
    return super.movies(offset: offset, limit: limit);
  }

  @override
  Future<CataloguePage> series({
    required int offset,
    required int limit,
  }) async {
    await _answered.future;
    return super.series(offset: offset, limit: limit);
  }
}

/// The 1920 × 1080 design canvas, so that the menu and the library are laid out as on the TV.
void useTvScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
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
