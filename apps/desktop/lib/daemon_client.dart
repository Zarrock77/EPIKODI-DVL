import 'package:api_client/export.dart' as api;
import 'package:dio/dio.dart';

/// The daemon could not be reached or refused the request. [message] is meant for the user.
class DaemonException implements Exception {
  DaemonException(this.message, {this.code});

  final String message;

  /// The stable `code` of the daemon's answer (ADR 0003, `no_active_profile` for example); null when
  /// the daemon could not be reached or gave none.
  final String? code;

  @override
  String toString() => message;
}

class Source {
  const Source(
    this.id,
    this.url, {
    this.name = '',
    this.kind = 'webdav',
    this.content = 'mixed',
    this.lastScanAt,
  });

  factory Source.from(api.SourceOut s) => Source(
    s.id,
    s.url,
    name: s.name,
    kind: s.kind.json ?? '',
    content: s.content.json ?? '',
    lastScanAt: s.lastScanAt == null ? null : DateTime.parse(s.lastScanAt!),
  );

  final String id;

  /// The share URL, or the absolute folder of a local source.
  final String url;
  final String name;

  /// `local` or `webdav`.
  final String kind;

  /// `movies`, `series` or `mixed`.
  final String content;

  /// End of the last complete index; null before the first one.
  final DateTime? lastScanAt;
}

/// Where the index of a source stands (`GET /sources/{id}/index`).
class IndexProgress {
  const IndexProgress(this.state, {this.found = 0, this.error});

  /// `idle`, `running`, `done` or `failed`.
  final String state;
  final int found;
  final String? error;
}

/// A folder of the daemon's machine, as the folder picker lists it.
class Folder {
  const Folder(this.name, this.path);

  final String name;

  /// Absolute: it can be listed again or saved as a local source.
  final String path;
}

/// The sub folders of [path]; [path] is null for the roots (the drives on Windows).
class FolderList {
  const FolderList(this.path, this.parent, this.folders);

  final String? path;

  /// The folder above [path]; null at a root, whose parent is the list of roots.
  final String? parent;
  final List<Folder> folders;
}

/// A movie or a series as a grid shows it (`GET /movies`, `GET /series`).
class CatalogueItem {
  const CatalogueItem({
    required this.id,
    required this.title,
    this.year,
    this.mediaId,
    this.streamUrl,
    this.addedAt,
  });

  /// The movie id or the series id.
  final int id;
  final String title;
  final int? year;

  /// The file of a movie, and the absolute URL that streams it; null for a series.
  final int? mediaId;
  final String? streamUrl;

  /// When the file of a movie, or the newest episode of a series, entered the library.
  final DateTime? addedAt;
}

/// A movie or an episode the active profile stopped in the middle of (`GET /continue-watching`).
class ResumeEntry {
  const ResumeEntry({
    required this.title,
    this.year,
    this.season,
    this.episode,
    this.episodeTitle,
    required this.mediaId,
    required this.streamUrl,
    required this.resumeAt,
    this.duration,
  });

  /// The title of the movie, or of the series of the episode.
  final String title;

  /// Of the movie, or of the series of the episode.
  final int? year;

  /// The season and episode numbers of an episode; null for a movie.
  final int? season;
  final int? episode;
  final String? episodeTitle;
  final int mediaId;

  /// The absolute URL that streams the file.
  final String streamUrl;

  /// Where playback resumes.
  final Duration resumeAt;

  /// The duration the player reported; null when it reported none.
  final Duration? duration;

  bool get isEpisode => episode != null;

  /// What is left after [resumeAt]; null without a duration.
  Duration? get timeLeft {
    final total = duration;
    if (total == null || total <= Duration.zero) return null;
    return resumeAt < total ? total - resumeAt : Duration.zero;
  }

  /// The part watched, from 0 to 1; null without a duration.
  double? get progress {
    final total = duration;
    if (total == null || total <= Duration.zero) return null;
    return (resumeAt.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
  }
}

/// One page of a catalogue list: [items] from the offset asked, out of [total].
class CataloguePage {
  const CataloguePage(this.items, this.total);

  final List<CatalogueItem> items;
  final int total;
}

/// A season of a series, in a [SeriesDetail].
class SeasonSummary {
  const SeasonSummary({
    required this.id,
    required this.number,
    this.title,
    required this.episodeCount,
  });

  final int id;

  /// 0 holds the specials.
  final int number;

  /// From TMDB; null without one.
  final String? title;
  final int episodeCount;
}

/// A series with its seasons (`GET /series/{id}`).
class SeriesDetail {
  const SeriesDetail({
    required this.id,
    required this.title,
    this.year,
    this.overview,
    required this.seasons,
    this.attribution,
  });

  final int id;
  final String title;
  final int? year;

  /// From TMDB; null without one.
  final String? overview;

  /// By number, as the daemon lists them: the specials (0) first.
  final List<SeasonSummary> seasons;

  /// The TMDB notice to show with the data, null when there is none.
  final String? attribution;
}

/// An episode of a season (`GET /seasons/{id}/episodes`).
class EpisodeItem {
  const EpisodeItem({
    required this.id,
    required this.number,
    this.title,
    this.overview,
    required this.mediaId,
    required this.streamUrl,
  });

  final int id;
  final int number;
  final String? title;
  final String? overview;
  final int mediaId;

  /// The absolute URL that streams the file.
  final String streamUrl;
}

/// Every episode of a season, by number, and the TMDB notice when they carry TMDB data.
class SeasonEpisodes {
  const SeasonEpisodes(this.items, {this.attribution});

  final List<EpisodeItem> items;
  final String? attribution;
}

/// A single-use code a phone types to pair itself (`POST /pairing`, ADR 0004).
class PairingCode {
  const PairingCode(this.code, this.expiresIn, {this.pairingUri});

  final String code;
  final Duration expiresIn;

  /// What the QR code holds (`mediad://pair?...`); null when the daemon only listens on loopback.
  final String? pairingUri;
}

/// A phone paired with the daemon (`GET /devices`).
class PairedDevice {
  const PairedDevice(this.id, this.name);

  final String id;
  final String name;
}

/// A member of the household (`GET /profiles`).
class Profile {
  const Profile(this.id, this.name, {this.avatar, this.avatarUrl});

  factory Profile.from(api.Profile p) =>
      Profile(p.id, p.name, avatar: p.avatar, avatarUrl: p.avatarUrl);

  final int id;
  final String name;

  /// The name of its [AvatarChoice]; null shows the initial of [name].
  final String? avatar;

  /// The image of [avatar], relative to the daemon, as it returned it; null with no avatar.
  final String? avatarUrl;
}

/// An image shipped with the daemon that a profile can take as its avatar (`GET /avatars`).
class AvatarChoice {
  const AvatarChoice(this.name, this.label, this.url);

  /// What [DaemonClient.createProfile] and [DaemonClient.changeProfile] send.
  final String name;

  /// Its spoken name, also written under the image.
  final String label;

  /// The image, relative to the daemon, as it returned it.
  final String url;
}

abstract class DaemonClient {
  /// Address of the daemon, `http(s)://host:port`.
  String get baseUrl;

  /// Headers a player must send to fetch a stream URL (the daemon refuses anonymous streams).
  Map<String, String> get authHeaders;

  /// The movies by title, or the last added first, [limit] of them from [offset].
  Future<CataloguePage> movies({
    required int offset,
    required int limit,
    bool newestFirst = false,
  });

  /// The series by title, or the one with the last added episode first, [limit] of them from
  /// [offset].
  Future<CataloguePage> series({
    required int offset,
    required int limit,
    bool newestFirst = false,
  });

  /// What the active profile stopped in the middle of, the last saved first, [limit] at most. Before
  /// the TV chose a profile: a [DaemonException] with the code `no_active_profile`.
  Future<List<ResumeEntry>> continueWatching({required int limit});

  /// One series and its seasons.
  Future<SeriesDetail> seriesDetail(int seriesId);

  /// Every episode of a season.
  Future<SeasonEpisodes> episodes(int seasonId);

  Future<List<Source>> sources();

  /// Saves a source: [kind] is `webdav` or `local`, [content] is `movies`, `series` or `mixed`.
  Future<Source> addSource(
    String url, {
    required String name,
    String kind = 'webdav',
    String content = 'mixed',
    String? username,
    String? password,
  });
  Future<void> removeSource(String id);
  Future<IndexProgress> indexProgress(String sourceId);

  /// The sub folders of the absolute [path] on the daemon's machine, or its roots when null.
  Future<FolderList> folders([String? path]);
  Future<PairingCode> createPairingCode();
  Future<List<PairedDevice>> devices();
  Future<void> revokeDevice(String id);

  /// In creation order. The daemon always keeps at least one.
  Future<List<Profile>> profiles();

  /// The profile every client acts for; null before the TV chose one (a fresh install).
  Future<Profile?> activeProfile();
  Future<Profile> activateProfile(int id);

  /// [avatar] is the name of an [AvatarChoice], or null for the initial of the name.
  Future<Profile> createProfile(String name, {String? avatar});

  /// What the profile should be: both fields are sent, a null [avatar] goes back to the initial.
  Future<Profile> changeProfile(int id, {required String name, String? avatar});

  /// Its history, progress and settings are deleted with it. The last profile is refused.
  Future<void> deleteProfile(int id);
  Future<List<AvatarChoice>> avatars();
}

class HttpDaemonClient implements DaemonClient {
  HttpDaemonClient(this.baseUrl, {this.token, HttpClientAdapter? adapter}) {
    const timeout = Duration(minutes: 2);
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: timeout,
        sendTimeout: timeout,
        receiveTimeout: timeout,
      ),
    );
    // Read on every call: the token changes when the daemon is started again.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers.addAll(authHeaders);
          handler.next(options);
        },
      ),
    );
    if (adapter != null) dio.httpClientAdapter = adapter;
    _api = api.RestClient(dio);
  }

  @override
  final String baseUrl;

  /// Local token sent as `Authorization: Bearer` on every call; null when the app does not know it.
  /// Set it again when the daemon was started with a new one.
  String? token;
  late final api.RestClient _api;

  @override
  Map<String, String> get authHeaders => {
    if (token != null) 'Authorization': 'Bearer $token',
  };

  /// The daemon route that streams [path] from the source [sourceId], for the measuring tools of
  /// `tool/` that play one file by its path; the app uses the `stream_url` of the catalogue.
  String streamUrl(String sourceId, String path) => Uri.parse(baseUrl)
      .replace(
        pathSegments: ['sources', sourceId, 'stream'],
        queryParameters: {'path': path},
      )
      .toString();

  /// The daemon gives routes of its own: the player needs the whole URL.
  String _absolute(String route) =>
      Uri.parse(baseUrl).resolve(route).toString();

  @override
  Future<CataloguePage> movies({
    required int offset,
    required int limit,
    bool newestFirst = false,
  }) async {
    final page = await _send(
      () => _api.catalogue.listMovies(
        offset: offset,
        limit: limit,
        sort: newestFirst ? api.Sort.addedAt : api.Sort.title,
        order: newestFirst ? api.Order.desc : api.Order.asc,
      ),
    );
    return CataloguePage([
      for (final m in page.items)
        CatalogueItem(
          id: m.id,
          title: m.title,
          year: m.year,
          mediaId: m.mediaId,
          streamUrl: _absolute(m.streamUrl),
          addedAt: DateTime.parse(m.addedAt),
        ),
    ], page.total);
  }

  @override
  Future<CataloguePage> series({
    required int offset,
    required int limit,
    bool newestFirst = false,
  }) async {
    final page = await _send(
      () => _api.catalogue.listSeries(
        offset: offset,
        limit: limit,
        sort: newestFirst ? api.Sort.addedAt : api.Sort.title,
        order: newestFirst ? api.Order.desc : api.Order.asc,
      ),
    );
    return CataloguePage([
      for (final s in page.items)
        CatalogueItem(
          id: s.id,
          title: s.title,
          year: s.year,
          addedAt: DateTime.parse(s.addedAt),
        ),
    ], page.total);
  }

  @override
  Future<List<ResumeEntry>> continueWatching({required int limit}) async {
    final page = await _send(
      () => _api.catalogue.continueWatching(limit: limit),
    );
    return [
      for (final r in page.items)
        ResumeEntry(
          title: r.title,
          year: r.year,
          season: r.seasonNumber,
          episode: r.episodeNumber,
          episodeTitle: r.episodeTitle,
          mediaId: r.mediaId,
          streamUrl: _absolute(r.streamUrl),
          // Never null in this list: the daemon lists only the media with a resume point.
          resumeAt: Duration(milliseconds: r.progress.resumePositionMs ?? 0),
          duration: switch (r.progress.durationMs) {
            final ms? => Duration(milliseconds: ms),
            null => null,
          },
        ),
    ];
  }

  @override
  Future<SeriesDetail> seriesDetail(int seriesId) async {
    final s = await _send(() => _api.catalogue.getSeries(seriesId: seriesId));
    return SeriesDetail(
      id: s.id,
      title: s.title,
      year: s.year,
      overview: s.overview,
      seasons: [
        for (final n in s.seasons)
          SeasonSummary(
            id: n.id,
            number: n.number,
            title: n.title,
            episodeCount: n.episodeCount,
          ),
      ],
      attribution: s.attribution,
    );
  }

  /// The most the daemon gives in one page.
  static const _episodesPage = 200;

  @override
  Future<SeasonEpisodes> episodes(int seasonId) async {
    final items = <EpisodeItem>[];
    String? attribution;
    var more = true;
    while (more) {
      final page = await _send(
        () => _api.catalogue.listEpisodes(
          seasonId: seasonId,
          offset: items.length,
          limit: _episodesPage,
        ),
      );
      attribution ??= page.attribution;
      items.addAll([
        for (final e in page.items)
          EpisodeItem(
            id: e.id,
            number: e.number,
            title: e.title,
            overview: e.overview,
            mediaId: e.mediaId,
            streamUrl: _absolute(e.streamUrl),
          ),
      ]);
      // An empty page ends it too: the season lost files since the first page.
      more = page.items.isNotEmpty && items.length < page.total;
    }
    return SeasonEpisodes(items, attribution: attribution);
  }

  @override
  Future<List<Source>> sources() async => [
    for (final s in await _send(_api.sources.listSources)) Source.from(s),
  ];

  @override
  Future<Source> addSource(
    String url, {
    required String name,
    String kind = 'webdav',
    String content = 'mixed',
    String? username,
    String? password,
  }) async {
    final s = await _send(
      () => _api.sources.addSource(
        body: api.SourceIn(
          kind: api.SourceInKind.fromJson(kind),
          url: url,
          name: name,
          content: api.SourceInContent.fromJson(content),
          username: username != null && username.isNotEmpty ? username : null,
          password: password != null && password.isNotEmpty ? password : null,
        ),
      ),
    );
    return Source.from(s);
  }

  @override
  Future<void> removeSource(String id) =>
      _send(() => _api.sources.deleteSource(sourceId: id));

  @override
  Future<IndexProgress> indexProgress(String sourceId) async {
    final p = await _send(() => _api.sources.indexProgress(sourceId: sourceId));
    return IndexProgress(p.state.json ?? '', found: p.found, error: p.error);
  }

  @override
  Future<FolderList> folders([String? path]) async {
    final l = await _send(() => _api.sources.listFolders(path: path));
    return FolderList(l.path, l.parent, [
      for (final f in l.folders) Folder(f.name, f.path),
    ]);
  }

  @override
  Future<PairingCode> createPairingCode() async {
    final c = await _send(_api.pairing.startPairing);
    return PairingCode(
      c.code,
      Duration(seconds: c.expiresIn),
      pairingUri: c.pairingUri,
    );
  }

  @override
  Future<List<PairedDevice>> devices() async => [
    for (final d in await _send(_api.devices.listDevices))
      PairedDevice(d.id, d.name),
  ];

  @override
  Future<void> revokeDevice(String id) =>
      _send(() => _api.devices.revokeDevice(deviceId: id));

  @override
  Future<List<Profile>> profiles() async => [
    for (final p in (await _send(_api.profiles.listProfiles)).items)
      Profile.from(p),
  ];

  @override
  Future<Profile?> activeProfile() async {
    try {
      return Profile.from(await _send(_api.profiles.activeProfile));
    } on DaemonException catch (e) {
      if (e.code == 'no_active_profile') return null;
      rethrow;
    }
  }

  @override
  Future<Profile> activateProfile(int id) async => Profile.from(
    await _send(() => _api.profiles.activateProfile(profileId: id)),
  );

  @override
  Future<Profile> createProfile(String name, {String? avatar}) async =>
      Profile.from(
        await _send(
          () => _api.profiles.createProfile(
            body: api.ProfileIn(name: name, avatar: avatar),
          ),
        ),
      );

  @override
  Future<Profile> changeProfile(
    int id, {
    required String name,
    String? avatar,
  }) async => Profile.from(
    await _send(
      () => _api.profiles.changeProfile(
        profileId: id,
        body: api.ProfileIn(name: name, avatar: avatar),
      ),
    ),
  );

  @override
  Future<void> deleteProfile(int id) =>
      _send(() => _api.profiles.deleteProfile(profileId: id));

  @override
  Future<List<AvatarChoice>> avatars() async => [
    for (final a in (await _send(_api.profiles.listAvatars)).items)
      AvatarChoice(a.name, a.label, a.url),
  ];

  Future<T> _send<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == null) {
        throw DaemonException('Cannot reach the daemon at $baseUrl.');
      }
      if (status == 401) {
        throw DaemonException(
          'The daemon refused the local token. Let this app start the daemon, or set MEDIAD_LOCAL_TOKEN '
          'to the token of the daemon that is running.',
        );
      }
      final data = e.response?.data;
      final (detail, code) = data is Map<String, dynamic>
          ? (data['detail'], data['code'])
          : (null, null);
      throw DaemonException(switch (detail) {
        String reason => reason,
        // A refused body (422) lists its errors; the first one is the reason to show.
        [{'msg': String reason}, ...] => reason.replaceFirst(
          'Value error, ',
          '',
        ),
        _ => 'The daemon refused the request ($status).',
      }, code: code is String ? code : null);
    }
  }
}
