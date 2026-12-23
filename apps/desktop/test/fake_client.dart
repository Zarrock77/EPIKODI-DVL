import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/main.dart';
import 'package:salon_desktop/player_link.dart';
import 'package:salon_desktop/poster_grid.dart' show gridPageSize;
import 'package:salon_desktop/subtitle_style.dart';

const tmdbNotice =
    'This product uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.';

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

/// An episode of [demoShowSeasons], streamed from its own path.
EpisodeItem episode(
  int id,
  int number, {
  String? title,
  String? overview,
  WatchProgress progress = WatchProgress.none,
}) => EpisodeItem(
  id: id,
  number: number,
  title: title,
  overview: overview,
  mediaId: 200 + id,
  streamUrl: 'http://daemon/sources/1/stream?path=/Series/Demo/$id.mkv',
  progress: progress,
);

/// [demoShow] as the daemon details it: the specials first (season 0), then seasons 1 and 2.
const demoShowDetail = SeriesDetail(
  id: 1,
  title: 'Demo Show',
  year: 2019,
  overview: 'Two friends film their street.',
  seasons: [
    SeasonSummary(id: 30, number: 0, episodeCount: 1),
    SeasonSummary(id: 10, number: 1, episodeCount: 2),
    SeasonSummary(id: 20, number: 2, episodeCount: 1),
  ],
  attribution: tmdbNotice,
);

/// The episodes of each season of [demoShowDetail], by season id.
final demoShowSeasons = {
  10: SeasonEpisodes([
    episode(1, 1, title: 'Pilot', overview: 'The camera arrives.'),
    episode(2, 2),
  ]),
  20: SeasonEpisodes([episode(3, 1, title: 'Back again')]),
  30: SeasonEpisodes([episode(4, 1, title: 'Behind the scenes')]),
};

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
  seriesDetails: {1: demoShowDetail},
  seasonEpisodes: demoShowSeasons,
);

class FakeClient implements DaemonClient {
  FakeClient({
    this.known = const [],
    this.movieItems = const [],
    this.seriesItems = const [],
    this.movieDetails = const {},
    this.seriesDetails = const {},
    this.seasonEpisodes = const {},
    this.resumeEntries = const [],
    this.unreachable = false,
    this.addError,
    this.pairingError,
  });

  List<Source> known;
  List<CatalogueItem> movieItems;
  List<CatalogueItem> seriesItems;

  /// The answers of `movieDetail` by movie id: a movie missing here is detailed from [movieItems]
  /// alone, as the daemon does for a movie TMDB knows nothing of.
  Map<int, MovieDetail> movieDetails;

  /// How many times `movieDetail` was asked.
  int askedMovieDetails = 0;

  /// The answers of `seriesDetail` by series id, and of `episodes` by season id.
  Map<int, SeriesDetail> seriesDetails;
  Map<int, SeasonEpisodes> seasonEpisodes;

  /// The answer of `continueWatching`, the last saved first.
  List<ResumeEntry> resumeEntries;

  /// `continueWatching` answers `409` `no_active_profile`, as before the TV chose a profile.
  bool noActiveProfile = false;

  /// Refuses only `continueWatching`, or only the lists newest first (« Recently added »).
  String? resumeError;
  String? newestError;

  /// The seasons whose episodes were asked, in order.
  final askedSeasons = <int>[];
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
  String? revokeError;

  /// The daemon listens on loopback only: its pairing answer has no QR code content.
  bool loopbackOnly = false;
  final revoked = <String>[];

  /// The kind, content and name of each source added, in order.
  final addedAs = <(String, String, String)>[];

  /// The user name and password of each source added, in order.
  final addedLogins = <(String?, String?)>[];

  /// How a share fails its check, in `checkSource` and in `addSource` of a share as on the daemon;
  /// null: it answers.
  DaemonException? shareRefusal;

  /// When set, `addSource` answers only once it completes, as when the daemon checks a slow share.
  Completer<void>? addHeld;

  /// The url, user name and password of each check, in order.
  final checked = <(String, String?, String?)>[];
  final removed = <String>[];
  String? removeError;

  /// The pages asked by title, as `(offset, limit)`, movies and series together.
  final asked = <(int, int)>[];

  /// The pages of the grids only: the rows of the home screen ask for their first items by title too.
  List<(int, int)> get gridPages => [
    for (final page in asked)
      if (page.$2 == gridPageSize) page,
  ];

  /// How many times the lists newest first and `continueWatching` were asked (the home screen).
  int askedNewest = 0, askedResume = 0;

  /// The sources scanned again, and the refusal of the next scans.
  final scanned = <String>[];
  DaemonException? scanRefusal;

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
  String? activateErrorCode;

  /// The code of each child profile. Leaving one needs it, as on the daemon.
  final codes = <int, String>{};

  /// The wait of the daemon after too many wrong codes; null: it still takes one.
  Duration? codeBlockedFor;

  /// The wrong codes given, in order.
  final wrongCodes = <String>[];

  void _checkCode(int childId, String? code) {
    if (code == null) {
      throw DaemonException(
        'the code of this child profile is needed',
        code: 'pin_required',
      );
    }
    if (codeBlockedFor case final wait?) {
      throw DaemonException(
        'too many attempts',
        code: 'too_many_attempts',
        retryAfter: wait,
      );
    }
    if (code != codes[childId]) {
      wrongCodes.add(code);
      throw DaemonException('wrong code', code: 'wrong_pin');
    }
  }

  String? saveError;
  String? saveErrorCode;
  String? deleteError;
  String? deleteErrorCode;
  final activated = <int>[];

  /// The name and avatar of each profile created, in order.
  final created = <(String, String?)>[];

  /// For each profile created or changed, in order: whether it is a child, its maximum rating and its
  /// new code.
  final savedAs = <(bool, int?, String?)>[];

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
  Future<Profile> activateProfile(int id, {String? code}) async {
    if (activateError != null) {
      throw DaemonException(activateError!, code: activateErrorCode);
    }
    final active = await activeProfile();
    if (active != null && active.isChild && active.id != id) {
      _checkCode(active.id, code);
    }
    activated.add(id);
    activeId = id;
    return household.firstWhere((p) => p.id == id);
  }

  Profile _save(
    int id,
    String name, {
    String? avatar,
    required bool isChild,
    int? maxAgeRating,
    String? newCode,
  }) {
    savedAs.add((isChild, maxAgeRating, newCode));
    if (!isChild) codes.remove(id);
    if (newCode != null) codes[id] = newCode;
    return Profile(
      id,
      name,
      avatar: avatar,
      isChild: isChild,
      maxAgeRating: maxAgeRating,
    );
  }

  @override
  Future<Profile> createProfile(
    String name, {
    String? avatar,
    bool isChild = false,
    int? maxAgeRating,
    String? newCode,
  }) async {
    if (saveError != null) {
      throw DaemonException(saveError!, code: saveErrorCode);
    }
    created.add((name, avatar));
    final id = household.map((p) => p.id).fold(0, (a, b) => a > b ? a : b) + 1;
    final profile = _save(
      id,
      name,
      avatar: avatar,
      isChild: isChild,
      maxAgeRating: maxAgeRating,
      newCode: newCode,
    );
    household = [...household, profile];
    return profile;
  }

  @override
  Future<Profile> changeProfile(
    int id, {
    required String name,
    String? avatar,
    bool isChild = false,
    int? maxAgeRating,
    String? newCode,
    String? code,
  }) async {
    if (household.any((p) => p.id == id && p.isChild)) _checkCode(id, code);
    if (saveError != null) {
      throw DaemonException(saveError!, code: saveErrorCode);
    }
    changed.add((id, name, avatar));
    final profile = _save(
      id,
      name,
      avatar: avatar,
      isChild: isChild,
      maxAgeRating: maxAgeRating,
      newCode: newCode,
    );
    household = [for (final p in household) p.id == id ? profile : p];
    return profile;
  }

  @override
  Future<void> deleteProfile(int id, {String? code}) async {
    if (household.any((p) => p.id == id && p.isChild)) _checkCode(id, code);
    if (deleteError != null) {
      throw DaemonException(deleteError!, code: deleteErrorCode);
    }
    deleted.add(id);
    household = [...household.where((p) => p.id != id)];
    // As the daemon does: deleting the active profile makes the oldest remaining one active.
    if (activeId == id) activeId = household.first.id;
  }

  @override
  Future<List<AvatarChoice>> avatars() async {
    if (avatarsError != null) throw DaemonException(avatarsError!);
    return avatarChoices;
  }

  /// The answer of `widgets`, read again at each call; [widgetReads] counts the calls.
  List<HomeWidget> homeWidgets = [];
  String? widgetsError;
  var widgetReads = 0;

  /// When set, `widgets` and `runWidgetAction` answer only once it completes, `widgets` with the cards
  /// of when it was asked.
  Completer<void>? widgetsHeld;

  /// Set: `runWidgetAction` refuses with it. [ranActions]: the actions run, as (extension, action).
  String? actionRefusal;
  final ranActions = <(String, String)>[];

  /// What an action changes: called once it runs, before it returns (the daemon asks the card again).
  void Function(String extensionId, String actionId)? onAction;

  @override
  Future<List<HomeWidget>> widgets() async {
    widgetReads++;
    if (widgetsError != null) throw DaemonException(widgetsError!);
    final cards = homeWidgets;
    if (widgetsHeld case final held?) await held.future;
    return cards;
  }

  @override
  Future<void> runWidgetAction(String extensionId, String actionId) async {
    if (widgetsHeld case final held?) await held.future;
    if (actionRefusal != null) throw DaemonException(actionRefusal!);
    ranActions.add((extensionId, actionId));
    onAction?.call(extensionId, actionId);
  }

  /// The answers of `subtitles` by media id; none for a media missing here.
  Map<int, List<SubtitleFile>> subtitleFiles = {};

  @override
  Future<List<SubtitleFile>> subtitles(int mediaId) async {
    _reach();
    return subtitleFiles[mediaId] ?? const [];
  }

  /// The theme saved for each profile; a profile not listed has the default one.
  final themes = <int, String>{};

  /// The reasons the daemon gives to refuse reading or saving the settings of a profile.
  String? settingsError;
  String? saveSettingsError;

  @override
  Future<String> profileTheme(int id) async {
    if (settingsError != null) throw DaemonException(settingsError!);
    return themes[id] ?? 'veillee';
  }

  @override
  Future<void> saveProfileTheme(int id, String theme) async {
    if (saveSettingsError != null) throw DaemonException(saveSettingsError!);
    themes[id] = theme;
  }

  /// The subtitle style saved for each profile; a profile not listed has the default one.
  final subtitleStyles = <int, SubtitleStyle>{};

  @override
  Future<SubtitleStyle> subtitleStyle(int id) async {
    if (settingsError != null) throw DaemonException(settingsError!);
    return subtitleStyles[id] ?? const SubtitleStyle();
  }

  @override
  Future<void> saveSubtitleStyle(int id, SubtitleStyle style) async {
    if (saveSettingsError != null) throw DaemonException(saveSettingsError!);
    subtitleStyles[id] = style;
  }

  @override
  String get baseUrl => 'http://192.168.1.10:8000';

  @override
  Map<String, String> get authHeaders => {'Authorization': 'Bearer t0k'};

  void _reach() {
    if (unreachable) {
      throw DaemonException('Cannot reach the daemon at http://test.');
    }
  }

  /// The TMDB notice of a list, as the daemon gives it: here, what came from TMDB is the poster.
  static String? _notice(Iterable<String?> posters) =>
      posters.nonNulls.isEmpty ? null : tmdbNotice;

  CataloguePage _page(
    List<CatalogueItem> items,
    int offset,
    int limit,
    bool newestFirst,
  ) {
    _reach();
    if (newestFirst) {
      askedNewest++;
      if (newestError != null) throw DaemonException(newestError!);
      final never = DateTime.utc(0);
      items = [...items]
        ..sort((a, b) => (b.addedAt ?? never).compareTo(a.addedAt ?? never));
    } else {
      asked.add((offset, limit));
    }
    final page = items.skip(offset).take(limit).toList();
    return CataloguePage(
      page,
      items.length,
      attribution: _notice(page.map((item) => item.poster)),
    );
  }

  @override
  Future<CataloguePage> movies({
    required int offset,
    required int limit,
    bool newestFirst = false,
  }) async => _page(movieItems, offset, limit, newestFirst);

  @override
  Future<CataloguePage> series({
    required int offset,
    required int limit,
    bool newestFirst = false,
  }) async => _page(seriesItems, offset, limit, newestFirst);

  @override
  Future<ResumeList> continueWatching({required int limit}) async {
    _reach();
    askedResume++;
    if (noActiveProfile) {
      throw DaemonException(
        'no active profile: choose one first',
        code: 'no_active_profile',
      );
    }
    if (resumeError != null) throw DaemonException(resumeError!);
    return ResumeList(
      resumeEntries.take(limit).toList(),
      attribution: _notice(resumeEntries.map((entry) => entry.poster)),
    );
  }

  @override
  Future<MovieDetail> movieDetail(int movieId) async {
    _reach();
    askedMovieDetails++;
    if (movieDetails[movieId] case final detail?) return detail;
    for (final m in movieItems.where((m) => m.id == movieId)) {
      return MovieDetail(
        id: m.id,
        title: m.title,
        year: m.year,
        mediaId: m.mediaId!,
        streamUrl: m.streamUrl!,
        progress: m.progress,
      );
    }
    throw DaemonException('no such movie');
  }

  @override
  Future<SeriesDetail> seriesDetail(int seriesId) async {
    _reach();
    return seriesDetails[seriesId] ?? (throw DaemonException('no such series'));
  }

  @override
  Future<SeasonEpisodes> episodes(int seasonId) async {
    _reach();
    askedSeasons.add(seasonId);
    return seasonEpisodes[seasonId] ??
        (throw DaemonException('no such season'));
  }

  @override
  Future<List<PairedDevice>> devices() async {
    if (devicesError != null) throw DaemonException(devicesError!);
    return List.of(paired);
  }

  @override
  Future<void> revokeDevice(String id) async {
    if (revokeError != null) throw DaemonException(revokeError!);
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
    if (addHeld case final held?) await held.future;
    if (addError != null) throw DaemonException(addError!);
    if (kind == 'webdav' && shareRefusal != null) throw shareRefusal!;
    added.add(url);
    addedAs.add((kind, content, name));
    addedLogins.add((username, password));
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
  Future<void> checkSource(
    String url, {
    required String name,
    String kind = 'webdav',
    String content = 'mixed',
    String? username,
    String? password,
  }) async {
    checked.add((url, username, password));
    if (shareRefusal != null) throw shareRefusal!;
  }

  @override
  Future<void> removeSource(String id) async {
    if (removeError != null) throw DaemonException(removeError!);
    removed.add(id);
    known = [...known.where((s) => s.id != id)];
  }

  @override
  Future<IndexProgress> startIndex(String sourceId) async {
    if (scanRefusal case final refusal?) throw refusal;
    scanned.add(sourceId);
    return const IndexProgress('running');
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
    final code = '12345${++pairings}';
    return PairingCode(
      code,
      const Duration(seconds: 120),
      pairingUri: loopbackOnly
          ? null
          : 'mediad://pair?v=1&host=192.168.1.10&port=8000&code=$code',
    );
  }

  /// The installed extensions, and the settings of each one by extension id.
  List<InstalledExtension> installed = const [];

  /// When set, `extensions` answers only once it completes.
  Completer<void>? extensionsHeld;
  Map<String, List<ExtensionSetting>> settingsOf = {};

  /// When set, `extensionSettings` answers only once it completes, with the settings of when it was asked.
  Completer<void>? settingsHeld;

  /// Refuses `extensions` and `extensionSettings`, as a daemon that does not answer.
  String? extensionsError;

  /// Refuses `changeExtensionSetting` with this reason.
  String? settingRefusal;

  /// Each setting changed, as `(extension id, setting id, value)`, in order.
  final changedSettings = <(String, String, Object)>[];

  @override
  Future<List<InstalledExtension>> extensions() async {
    if (extensionsHeld case final held?) await held.future;
    if (extensionsError != null) throw DaemonException(extensionsError!);
    return installed;
  }

  /// What `inspectExtension` answers, by path; another path is refused as an invalid package.
  Map<String, ExtensionPackage> packages = {};

  /// When set, `installExtension` answers only once it completes.
  Completer<void>? installHeld;

  /// Refuses `installExtension` with this reason.
  String? installError;

  /// Each installation asked, as `(path, package accepted)`.
  final installs = <(String, ExtensionPackage)>[];

  @override
  Future<ExtensionPackage> inspectExtension(String path) async =>
      packages[path] ??
      (throw DaemonException('the package has no manifest.json'));

  @override
  Future<void> installExtension(String path, ExtensionPackage package) async {
    installs.add((path, package));
    if (installHeld case final held?) await held.future;
    if (installError != null) throw DaemonException(installError!);
    installed = [
      ...installed,
      InstalledExtension(path, package.name, package.version, 'running'),
    ];
  }

  @override
  Future<List<ExtensionSetting>> extensionSettings(String id) async {
    if (extensionsError != null) throw DaemonException(extensionsError!);
    final settings = settingsOf[id];
    if (settingsHeld case final held?) await held.future;
    return settings ?? (throw DaemonException('unknown extension'));
  }

  @override
  Future<void> changeExtensionSetting(
    String id,
    String settingId,
    Object value,
  ) async {
    if (settingRefusal != null) throw DaemonException(settingRefusal!);
    changedSettings.add((id, settingId, value));
    settingsOf[id] = [
      for (final s in settingsOf[id]!)
        s.id != settingId
            ? s
            : ExtensionSetting(
                id: s.id,
                type: s.type,
                label: s.label,
                value: value,
                min: s.min,
                max: s.max,
                choices: s.choices,
              ),
    ];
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
    bool newestFirst = false,
  }) async {
    await _answered.future;
    return super.movies(offset: offset, limit: limit, newestFirst: newestFirst);
  }

  @override
  Future<CataloguePage> series({
    required int offset,
    required int limit,
    bool newestFirst = false,
  }) async {
    await _answered.future;
    return super.series(offset: offset, limit: limit, newestFirst: newestFirst);
  }
}

/// The 1920 × 1080 design canvas, so that the menu and the library are laid out as on the TV.
void useTvScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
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

/// The app shell opens with the focus in Home, on its first poster once its rows are read. Back
/// brings it to the Home entry of the menu (and does nothing there), where the tests that go to
/// another section start.
Future<void> backToMenu(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

/// From a row of Settings that is not a value picker, opens the tab [name] with the arrows and Enter: the
/// focus is then in its panel.
Future<void> openSettingsTab(WidgetTester tester, String name) async {
  Future<void> press(LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  await press(LogicalKeyboardKey.arrowLeft); // to the open tab
  final tab = tester
      .widget<FocusableActionDetector>(
        find.byWidgetPredicate(
          (widget) =>
              widget is FocusableActionDetector &&
              widget.focusNode?.debugLabel == 'Settings tab: $name',
        ),
      )
      .focusNode!;
  final rows =
      (tab.rect.top - FocusManager.instance.primaryFocus!.rect.top) /
      tab.rect.height;
  for (var i = 0; !tab.hasFocus && i < rows.abs(); i++) {
    await press(
      rows > 0 ? LogicalKeyboardKey.arrowDown : LogicalKeyboardKey.arrowUp,
    );
  }
  expect(tab.hasFocus, isTrue, reason: 'the tab « $name » is not reached');
  await press(LogicalKeyboardKey.enter);
}

/// The daemon side of the player channel, replaced by a controller the test pushes commands into.
class FakeLink implements PlayerLink {
  final controller = StreamController<PlayCommand>.broadcast();

  @override
  Stream<PlayCommand> get commands => controller.stream;

  /// The commands for the media and the volume, as the daemon relays them. Synchronous, as
  /// [keyController].
  final playbackController = StreamController<PlaybackCommand>.broadcast(
    sync: true,
  );

  @override
  Stream<PlaybackCommand> get playback => playbackController.stream;

  /// The keys of the phone's remote, as the daemon relays them. Synchronous: a key added is pressed
  /// at once, as `sendKeyEvent` does with a keyboard key.
  final keyController = StreamController<RemoteKey>.broadcast(sync: true);

  @override
  Stream<RemoteKey> get keys => keyController.stream;

  @override
  String? token;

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

/// Loads the real fonts of the app, for the tests of a text that has to fit: every character of the font
/// of the tests is as wide as it is high.
Future<void> loadFonts() async {
  for (final (family, files) in [
    ('Fraunces', ['Fraunces-Variable']),
    (
      'Atkinson Hyperlegible Next',
      ['AtkinsonHyperlegibleNext-Regular', 'AtkinsonHyperlegibleNext-Bold'],
    ),
  ]) {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(rootBundle.load('assets/fonts/$file.ttf'));
    }
    await loader.load();
  }
}

final windows = TargetPlatformVariant.only(TargetPlatform.windows);
