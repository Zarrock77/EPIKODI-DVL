import 'dart:io' show File, FileSystemException;

import 'package:api_client/export.dart' as api;
import 'package:dio/dio.dart';

import 'subtitle_style.dart';

/// The daemon could not be reached or refused the request. [message] is meant for the user.
class DaemonException implements Exception {
  DaemonException(this.message, {this.code, this.retryAfter});

  final String message;

  /// The stable `code` of the daemon's answer (ADR 0003, `no_active_profile` for example); null when
  /// the daemon could not be reached or gave none.
  final String? code;

  /// How long to wait before asking again, when the daemon says it (`Retry-After`): too many wrong
  /// codes of a child profile.
  final Duration? retryAfter;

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
  const IndexProgress(
    this.state, {
    this.found = 0,
    this.error,
    this.enrichment = const Enrichment('idle'),
  });

  /// `idle`, `running`, `done` or `failed`.
  final String state;
  final int found;
  final String? error;

  /// While the index runs, where the one of the run before ended.
  final Enrichment enrichment;

  bool get indexing => state == 'running';

  /// The information and the posters are being fetched: it starts once the index is done.
  bool get enriching => !indexing && enrichment.state == 'running';
}

/// Where the information that follows an index stands (synopses, posters...).
class Enrichment {
  const Enrichment(this.state, {this.left = 0});

  /// `idle`, `running`, `done`, `no_token`, `token_refused`, `unavailable` or `failed`.
  final String state;

  /// The titles and the seasons still to look up.
  final int left;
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

/// Where the active profile is in a movie or an episode (the `progress` of the catalogue).
class WatchProgress {
  const WatchProgress({this.resumeAt, this.duration, this.watched = false});

  factory WatchProgress.from(api.Progress p) => WatchProgress(
    resumeAt: _milliseconds(p.resumePositionMs),
    duration: _milliseconds(p.durationMs),
    watched: p.watched,
  );

  /// Never played.
  static const none = WatchProgress();

  /// Where playback resumes; null: from the beginning.
  final Duration? resumeAt;

  /// The duration the player reported; null when it reported none.
  final Duration? duration;
  final bool watched;

  /// Stopped in the middle. It wins over [watched]: a movie watched once and started again is in
  /// progress.
  bool get inProgress => resumeAt != null;

  /// What is left after [resumeAt]; null without both.
  Duration? get timeLeft {
    final (at, total) = (resumeAt, duration);
    if (at == null || total == null || total <= Duration.zero) return null;
    return at < total ? total - at : Duration.zero;
  }

  /// The part watched, from 0 to 1; null without [resumeAt] and a duration.
  double? get part {
    final (at, total) = (resumeAt, duration);
    if (at == null || total == null || total <= Duration.zero) return null;
    return (at.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
  }
}

Duration? _milliseconds(int? ms) =>
    ms == null ? null : Duration(milliseconds: ms);

/// A movie or a series as a grid shows it (`GET /movies`, `GET /series`).
class CatalogueItem {
  const CatalogueItem({
    required this.id,
    required this.title,
    this.year,
    this.mediaId,
    this.streamUrl,
    this.addedAt,
    this.progress = WatchProgress.none,
    this.poster,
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

  /// Of a movie; [WatchProgress.none] for a series.
  final WatchProgress progress;

  /// The absolute URL of the thumbnail the daemon keeps; null when it has none.
  final String? poster;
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
    this.poster,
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

  /// The absolute URL of the thumbnail of the movie, or of the series of the episode; null when the
  /// daemon has none.
  final String? poster;

  bool get isEpisode => episode != null;

  WatchProgress get watch =>
      WatchProgress(resumeAt: resumeAt, duration: duration);

  /// What is left after [resumeAt]; null without a duration.
  Duration? get timeLeft => watch.timeLeft;

  /// The part watched, from 0 to 1; null without a duration.
  double? get progress => watch.part;
}

/// What the active profile can continue, and the TMDB notice when it carries TMDB data.
class ResumeList {
  const ResumeList(this.items, {this.attribution});

  final List<ResumeEntry> items;
  final String? attribution;
}

/// One page of a catalogue list: [items] from the offset asked, out of [total], and the TMDB notice
/// when one of them carries TMDB data.
class CataloguePage {
  const CataloguePage(this.items, this.total, {this.attribution});

  final List<CatalogueItem> items;
  final int total;
  final String? attribution;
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

/// A member of the main cast, from TMDB.
class CastMember {
  const CastMember(this.name, {this.character});

  final String name;

  /// The part played; null when TMDB gives none.
  final String? character;
}

/// What a detail page shows of a movie or a series (`GET /movies/{id}`, `GET /series/{id}`). Every
/// field but [id], [title] and [year] comes from TMDB, or from an extension: empty until the item was
/// looked up there, or when none knows it.
abstract class TitleDetail {
  const TitleDetail({
    required this.id,
    required this.title,
    this.year,
    this.overview,
    this.ageRating,
    this.rating,
    this.genres = const [],
    this.cast = const [],
    this.poster,
    this.backdrop,
    this.attribution,
  });

  final int id;
  final String title;
  final int? year;
  final String? overview;

  /// The minimum age: 0 (all ages), 10, 12, 16 or 18.
  final int? ageRating;

  /// The TMDB vote average, from 0 to 10.
  final double? rating;
  final List<String> genres;

  /// In billing order.
  final List<CastMember> cast;

  /// Absolute URLs of the large images the daemon keeps; null when it has none.
  final String? poster;
  final String? backdrop;

  /// The notice to show with the data (of TMDB or of an extension), null when there is none.
  final String? attribution;
}

/// A movie and its file (`GET /movies/{id}`).
class MovieDetail extends TitleDetail {
  const MovieDetail({
    required super.id,
    required super.title,
    super.year,
    super.overview,
    super.ageRating,
    super.rating,
    super.genres,
    super.cast,
    super.poster,
    super.backdrop,
    super.attribution,
    required this.mediaId,
    required this.streamUrl,
    this.runtime,
    this.progress = WatchProgress.none,
    this.license,
    this.author,
    this.extension,
  });

  final int mediaId;

  /// The absolute URL that streams the file.
  final String streamUrl;

  /// From TMDB; null without it.
  final Duration? runtime;
  final WatchProgress progress;

  /// For a video added by an extension: its licence, its author and the name of the extension.
  final String? license;
  final String? author;
  final String? extension;
}

/// A series with its seasons (`GET /series/{id}`).
class SeriesDetail extends TitleDetail {
  const SeriesDetail({
    required super.id,
    required super.title,
    super.year,
    super.overview,
    super.ageRating,
    super.rating,
    super.genres,
    super.cast,
    super.poster,
    super.backdrop,
    super.attribution,
    required this.seasons,
  });

  /// By number, as the daemon lists them: the specials (0) first.
  final List<SeasonSummary> seasons;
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
    this.progress = WatchProgress.none,
  });

  final int id;
  final int number;
  final String? title;
  final String? overview;
  final int mediaId;

  /// The absolute URL that streams the file.
  final String streamUrl;
  final WatchProgress progress;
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
  const Profile(
    this.id,
    this.name, {
    this.avatar,
    this.avatarUrl,
    this.isChild = false,
    this.maxAgeRating,
  });

  factory Profile.from(api.Profile p) => Profile(
    p.id,
    p.name,
    avatar: p.avatar,
    avatarUrl: p.avatarUrl,
    isChild: p.isChild,
    maxAgeRating: p.maxAgeRating,
  );

  final int id;
  final String name;

  /// The name of its [AvatarChoice]; null shows the initial of [name].
  final String? avatar;

  /// The image of [avatar], relative to the daemon, as it returned it; null with no avatar.
  final String? avatarUrl;

  /// A child profile: the daemon hides content from it, and leaving it needs its code.
  final bool isChild;

  /// The age of the highest rating a child sees, one of [ageRatings]; null for an adult.
  final int? maxAgeRating;

  /// The maximum ratings of a child profile, in years; 0 is « All ages ».
  static const ageRatings = [0, 10, 12, 16];

  /// Who uses the profile, in words: « Adult », « Child, all ages », « Child, up to 12 ».
  String get role => !isChild
      ? 'Adult'
      : maxAgeRating == 0
      ? 'Child, all ages'
      : 'Child, up to $maxAgeRating';
}

/// A subtitle file next to a video in the library (`GET /media/{id}/subtitles`).
class SubtitleFile {
  const SubtitleFile({
    required this.id,
    required this.fileName,
    required this.url,
    this.language,
    this.forced = false,
    this.hearingImpaired = false,
  });

  /// The daemon's id of the link between the file and its video, stable across index runs.
  final int id;
  final String fileName;

  /// The daemon route that streams the file, made absolute: the stream token goes with it.
  final String url;

  /// The code written in the file name (`en`, `fre`); null when there is none.
  final String? language;

  /// Only the lines spoken in another language than the audio.
  final bool forced;

  /// For the deaf and hard of hearing (`sdh` or `cc` in the name).
  final bool hearingImpaired;
}

/// The home-screen card of a running extension (`GET /widgets`, ADR 0006 section 5): its [blocks],
/// from top to bottom. [stale]: the extension's last answer failed, these are the blocks before it.
class HomeWidget {
  const HomeWidget({
    required this.extensionId,
    required this.name,
    required this.blocks,
    this.stale = false,
  });

  factory HomeWidget.from(api.WidgetOut w, String Function(String) absolute) =>
      HomeWidget(
        extensionId: w.extensionId,
        name: w.name,
        stale: w.stale,
        blocks: [
          for (final b in w.blocks)
            WidgetBlock(
              type: b.type.json ?? '',
              style: b.style?.json,
              text: b.text,
              icon: b.name,
              label: b.label,
              imageUrl: b.url == null ? null : absolute(b.url!),
              value: b.value,
              unit: b.unit,
              actionId: b.id,
            ),
        ],
      );

  final String extensionId;

  /// The name of the extension.
  final String name;
  final List<WidgetBlock> blocks;
  final bool stale;
}

/// A block of a [HomeWidget]: the fields of its [type] are set. `text` has [style] and [text];
/// `icon` has [icon] (a name of ui-spec 5) and [label]; `image` has [imageUrl] and [label]; `value`
/// has [label], [value] and maybe [unit]; `action` has [actionId] and [label].
class WidgetBlock {
  const WidgetBlock({
    required this.type,
    this.style,
    this.text,
    this.icon,
    this.label,
    this.imageUrl,
    this.value,
    this.unit,
    this.actionId,
  });

  final String type;
  final String? style;
  final String? text;
  final String? icon;
  final String? label;
  final String? imageUrl;
  final String? value;
  final String? unit;
  final String? actionId;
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

/// An installed extension (`GET /extensions`).
class InstalledExtension {
  const InstalledExtension(
    this.id,
    this.name,
    this.version,
    this.state, {
    this.failure,
  });

  factory InstalledExtension.from(api.ExtensionOut e) => InstalledExtension(
    e.id,
    e.name,
    e.version,
    e.state.json ?? '',
    failure: switch (e.failure) {
      final failure? => (reason: failure.reason.json ?? '', at: failure.at),
      null => null,
    },
  );

  final String id;
  final String name;
  final String version;

  /// `installed`, `running`, `stopped` or `failed`; empty for a state this app does not know.
  final String state;

  /// Why and when it last failed, also once it runs again; null when it never did. `reason` is one of
  /// docs/daemon/extension-runtime.md (« Failures »), empty for one this app does not know.
  final ({String reason, DateTime at})? failure;
}

/// What an extension package says of itself, before it is installed (`POST /extensions/inspect`). Its
/// texts are written by the author of the extension: shown as plain text.
class ExtensionPackage {
  const ExtensionPackage({
    required this.name,
    required this.version,
    required this.author,
    required this.description,
    required this.permissions,
    required this.sha256,
    this.installedVersion,
  });

  factory ExtensionPackage.from(api.ExtensionPackage p) => ExtensionPackage(
    name: p.name,
    version: p.version,
    author: p.author,
    description: p.description,
    permissions: p.permissions,
    sha256: p.sha256,
    installedVersion: p.installedVersion,
  );

  final String name;
  final String version;
  final String author;
  final String description;

  /// As the manifest writes them: `storage`, `network:api.example.org`...
  final List<String> permissions;

  /// The digest of the file that was read: the daemon installs no other one.
  final String sha256;

  /// The version of the same extension already installed; null when it is not.
  final String? installedVersion;
}

/// A setting of an extension (`GET /extensions/{id}/settings`), with the value it has now.
class ExtensionSetting {
  const ExtensionSetting({
    required this.id,
    required this.type,
    required this.label,
    required this.value,
    this.min,
    this.max,
    this.choices = const [],
  });

  factory ExtensionSetting.from(api.ExtensionSetting s) => ExtensionSetting(
    id: s.id,
    type: s.type.json ?? '',
    label: s.label,
    value: s.value is num ? (s.value as num).toDouble() : '${s.value}',
    min: s.min?.toDouble(),
    max: s.max?.toDouble(),
    choices: [for (final c in s.choices) (c.value, c.label)],
  );

  final String id;

  /// `text`, `number` or `choice`.
  final String type;

  /// Written by the author of the extension: shown as plain text.
  final String label;

  /// A [double] for a `number`, a [String] for a `text` or a `choice`.
  final Object value;

  /// The bounds of a `number`, null when there is none.
  final double? min;
  final double? max;

  /// The choices of a `choice` as `(value, label)`, in the order of the manifest.
  final List<(String, String)> choices;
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
  Future<ResumeList> continueWatching({required int limit});

  /// One movie, with what TMDB gave about it.
  Future<MovieDetail> movieDetail(int movieId);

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

  /// Checks a source as [addSource] would, without saving it. For a share, the daemon reads it with
  /// the login: a [DaemonException] with the code `share_login_refused`, `source_unreachable` or
  /// `not_a_share` when it fails (`POST /sources/check`).
  Future<void> checkSource(
    String url, {
    required String name,
    String kind = 'webdav',
    String content = 'mixed',
    String? username,
    String? password,
  });
  Future<void> removeSource(String id);

  /// Scans a source again (`POST /sources/{id}/index`); the answer comes at once, the scan runs on the
  /// daemon. A [DaemonException] with the code `conflict` when a scan of this source already runs.
  Future<IndexProgress> startIndex(String sourceId);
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

  /// Leaving a child profile needs the [code] of that child: without it, or with another one, a
  /// [DaemonException] with the code `pin_required`, `wrong_pin` or `too_many_attempts` (with its
  /// `retryAfter`).
  Future<Profile> activateProfile(int id, {String? code});

  /// [avatar] is the name of an [AvatarChoice], or null for the initial of the name.
  /// A child profile ([isChild]) needs its [maxAgeRating] and its code, [newCode].
  Future<Profile> createProfile(
    String name, {
    String? avatar,
    bool isChild = false,
    int? maxAgeRating,
    String? newCode,
  });

  /// What the profile should be: every field is sent, a null [avatar] goes back to the initial. A
  /// null [newCode] keeps the code of a child profile. Changing a child profile needs its present
  /// [code], refused as in [activateProfile].
  Future<Profile> changeProfile(
    int id, {
    required String name,
    String? avatar,
    bool isChild = false,
    int? maxAgeRating,
    String? newCode,
    String? code,
  });

  /// Its history, progress and settings are deleted with it. The last profile and the last adult one
  /// are refused. A child profile needs its [code], refused as in [activateProfile].
  Future<void> deleteProfile(int id, {String? code});
  Future<List<AvatarChoice>> avatars();

  /// The home-screen cards of the running extensions (`GET /widgets`).
  Future<List<HomeWidget>> widgets();

  /// Runs the action [actionId] of the card of [extensionId]; returns once the daemon asked the
  /// extension for its card again, so [widgets] then gives the new one.
  Future<void> runWidgetAction(String extensionId, String actionId);

  /// The subtitle files next to the video of library media [mediaId].
  Future<List<SubtitleFile>> subtitles(int mediaId);

  /// The theme id saved for profile [id] (`GET /profiles/{id}/settings`); it may be a theme this app
  /// does not have.
  Future<String> profileTheme(int id);

  /// Saves [theme] for profile [id]. The other settings of the profile stay as they are.
  Future<void> saveProfileTheme(int id, String theme);

  /// The subtitle style saved for profile [id] (`GET /profiles/{id}/settings`).
  Future<SubtitleStyle> subtitleStyle(int id);

  /// Saves [style] for profile [id]: its four `subtitle_*` keys, the other settings stay as they are.
  Future<void> saveSubtitleStyle(int id, SubtitleStyle style);

  /// The installed extensions, by name.
  Future<List<InstalledExtension>> extensions();

  /// What the package at [path] asks for; nothing is installed. Throws [DaemonException] with the first
  /// problem of a package that is not valid.
  Future<ExtensionPackage> inspectExtension(String path);

  /// Installs the package at [path] and starts it, once the user accepted what [inspectExtension] gave:
  /// [package]. Its permissions are sent as accepted, and its digest so that a file replaced since is
  /// refused.
  Future<void> installExtension(String path, ExtensionPackage package);

  /// The settings of extension [id], in the order of its manifest.
  Future<List<ExtensionSetting>> extensionSettings(String id);

  /// Gives setting [settingId] of extension [id] the [value] (a [String] or a [double]); the other
  /// settings stay as they are. Throws [DaemonException] with the daemon's reason when it refuses.
  Future<void> changeExtensionSetting(
    String id,
    String settingId,
    Object value,
  );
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
    _dio = dio;
  }

  @override
  final String baseUrl;

  /// Local token sent as `Authorization: Bearer` on every call; null when the app does not know it.
  /// Set it again when the daemon was started with a new one.
  String? token;
  late final api.RestClient _api;
  late final Dio _dio;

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
    return CataloguePage(
      [
        for (final m in page.items)
          CatalogueItem(
            id: m.id,
            title: m.title,
            year: m.year,
            mediaId: m.mediaId,
            streamUrl: _absolute(m.streamUrl),
            addedAt: DateTime.parse(m.addedAt),
            progress: WatchProgress.from(m.progress),
            poster: _image(m.poster),
          ),
      ],
      page.total,
      attribution: page.attribution,
    );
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
    return CataloguePage(
      [
        for (final s in page.items)
          CatalogueItem(
            id: s.id,
            title: s.title,
            year: s.year,
            addedAt: DateTime.parse(s.addedAt),
            poster: _image(s.poster),
          ),
      ],
      page.total,
      attribution: page.attribution,
    );
  }

  @override
  Future<ResumeList> continueWatching({required int limit}) async {
    final page = await _send(
      () => _api.catalogue.continueWatching(limit: limit),
    );
    return ResumeList([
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
          duration: _milliseconds(r.progress.durationMs),
          poster: _image(r.poster),
        ),
    ], attribution: page.attribution);
  }

  @override
  Future<MovieDetail> movieDetail(int movieId) async {
    final m = await _send(() => _api.catalogue.getMovie(movieId: movieId));
    return MovieDetail(
      id: m.id,
      title: m.title,
      year: m.year,
      overview: m.overview,
      ageRating: m.ageRating,
      rating: m.rating?.toDouble(),
      genres: m.genres,
      cast: _cast(m.cast),
      poster: _image(m.posterLarge),
      backdrop: _image(m.backdrop),
      attribution: m.attribution,
      mediaId: m.mediaId,
      streamUrl: _absolute(m.streamUrl),
      runtime: _milliseconds(m.runtimeMs),
      progress: WatchProgress.from(m.progress),
      license: m.license,
      author: m.author,
      extension: m.extensionValue,
    );
  }

  List<CastMember> _cast(List<api.CastMember> cast) => [
    for (final c in cast) CastMember(c.name, character: c.character),
  ];

  String? _image(String? route) => route == null ? null : _absolute(route);

  @override
  Future<SeriesDetail> seriesDetail(int seriesId) async {
    final s = await _send(() => _api.catalogue.getSeries(seriesId: seriesId));
    return SeriesDetail(
      id: s.id,
      title: s.title,
      year: s.year,
      overview: s.overview,
      ageRating: s.ageRating,
      rating: s.rating?.toDouble(),
      genres: s.genres,
      cast: _cast(s.cast),
      poster: _image(s.posterLarge),
      backdrop: _image(s.backdrop),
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
            progress: WatchProgress.from(e.progress),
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
        body: _sourceIn(url, name, kind, content, username, password),
      ),
    );
    return Source.from(s);
  }

  @override
  Future<void> checkSource(
    String url, {
    required String name,
    String kind = 'webdav',
    String content = 'mixed',
    String? username,
    String? password,
  }) => _send(
    () => _api.sources.checkSource(
      body: _sourceIn(url, name, kind, content, username, password),
    ),
  );

  api.SourceIn _sourceIn(
    String url,
    String name,
    String kind,
    String content,
    String? username,
    String? password,
  ) => api.SourceIn(
    kind: api.SourceInKind.fromJson(kind),
    url: url,
    name: name,
    content: api.SourceInContent.fromJson(content),
    username: username != null && username.isNotEmpty ? username : null,
    password: password != null && password.isNotEmpty ? password : null,
  );

  @override
  Future<void> removeSource(String id) =>
      _send(() => _api.sources.deleteSource(sourceId: id));

  @override
  Future<IndexProgress> startIndex(String sourceId) async =>
      _progress(await _send(() => _api.sources.startIndex(sourceId: sourceId)));

  @override
  Future<IndexProgress> indexProgress(String sourceId) async => _progress(
    await _send(() => _api.sources.indexProgress(sourceId: sourceId)),
  );

  IndexProgress _progress(api.IndexProgress p) => IndexProgress(
    p.state.json ?? '',
    found: p.found,
    error: p.error,
    enrichment: Enrichment(
      p.enrichment?.state.json ?? 'idle',
      left: p.enrichment?.left ?? 0,
    ),
  );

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
  Future<Profile> activateProfile(int id, {String? code}) async => Profile.from(
    await _send(
      () => _api.profiles.activateProfile(profileId: id, xProfilePin: code),
    ),
  );

  @override
  Future<Profile> createProfile(
    String name, {
    String? avatar,
    bool isChild = false,
    int? maxAgeRating,
    String? newCode,
  }) async => Profile.from(
    await _send(
      () => _api.profiles.createProfile(
        body: api.ProfileIn(
          name: name,
          avatar: avatar,
          isChild: isChild,
          maxAgeRating: maxAgeRating,
          pin: newCode,
        ),
      ),
    ),
  );

  @override
  Future<Profile> changeProfile(
    int id, {
    required String name,
    String? avatar,
    bool isChild = false,
    int? maxAgeRating,
    String? newCode,
    String? code,
  }) async => Profile.from(
    await _send(
      () => _api.profiles.changeProfile(
        profileId: id,
        xProfilePin: code,
        body: api.ProfileIn(
          name: name,
          avatar: avatar,
          isChild: isChild,
          maxAgeRating: maxAgeRating,
          pin: newCode,
        ),
      ),
    ),
  );

  @override
  Future<void> deleteProfile(int id, {String? code}) => _send(
    () => _api.profiles.deleteProfile(profileId: id, xProfilePin: code),
  );

  @override
  Future<List<AvatarChoice>> avatars() async => [
    for (final a in (await _send(_api.profiles.listAvatars)).items)
      AvatarChoice(a.name, a.label, a.url),
  ];

  @override
  Future<List<HomeWidget>> widgets() async => [
    for (final w in (await _send(_api.extensions.listWidgets)).items)
      HomeWidget.from(w, _absolute),
  ];

  @override
  Future<void> runWidgetAction(String extensionId, String actionId) => _send(
    () => _api.extensions.runWidgetAction(
      extensionId: extensionId,
      actionId: actionId,
    ),
  );

  @override
  Future<List<SubtitleFile>> subtitles(int mediaId) async => [
    for (final f in await _send(
      () => _api.catalogue.listSubtitles(mediaId: mediaId),
    ))
      SubtitleFile(
        id: f.id,
        fileName: f.fileName,
        url: _absolute(f.url),
        language: f.language,
        forced: f.forced,
        hearingImpaired: f.hearingImpaired,
      ),
  ];

  @override
  Future<String> profileTheme(int id) async =>
      (await _send(() => _api.profiles.profileSettings(profileId: id))).theme;

  @override
  Future<void> saveProfileTheme(int id, String theme) =>
      // A raw request: the generated client sends every key, and a null key is a reset to its default.
      _send(
        () =>
            _dio.patch<void>('/profiles/$id/settings', data: {'theme': theme}),
      );

  @override
  Future<SubtitleStyle> subtitleStyle(int id) async {
    final settings = await _send(
      () => _api.profiles.profileSettings(profileId: id),
    );
    return SubtitleStyle.fromSettings(
      size: settings.subtitleSize,
      color: settings.subtitleColor,
      background: settings.subtitleBackground,
      delayMs: settings.subtitleDelayMs,
    );
  }

  @override
  Future<void> saveSubtitleStyle(int id, SubtitleStyle style) => _send(
    // A raw request, as for the theme: the generated client would send the theme key too.
    () => _dio.patch<void>(
      '/profiles/$id/settings',
      data: {
        'subtitle_size': style.size,
        'subtitle_color': style.color.hex,
        'subtitle_background': style.background.hex,
        'subtitle_delay_ms': style.delay.inMilliseconds,
      },
    ),
  );

  @override
  Future<List<InstalledExtension>> extensions() async => [
    for (final e in (await _send(_api.extensions.listExtensions)).items)
      InstalledExtension.from(e),
  ];

  @override
  Future<ExtensionPackage> inspectExtension(String path) async =>
      ExtensionPackage.from(
        await _upload(
          () => _api.extensions.inspectExtension(package: File(path)),
        ),
      );

  @override
  Future<void> installExtension(String path, ExtensionPackage package) =>
      _upload(
        () => _api.extensions.installExtension(
          package: File(path),
          permissions: package.permissions,
          sha256: package.sha256,
        ),
      );

  /// [_send] for a [call] that reads a file of the user, which may be gone or held by another program.
  Future<T> _upload<T>(Future<T> Function() call) async {
    try {
      return await _send(call);
    } on FileSystemException catch (e) {
      throw DaemonException(
        'The file cannot be read (${e.osError?.message ?? e.message}).',
      );
    }
  }

  @override
  Future<List<ExtensionSetting>> extensionSettings(String id) async => [
    for (final s in (await _send(
      () => _api.extensions.extensionSettings(extensionId: id),
    )).items)
      ExtensionSetting.from(s),
  ];

  @override
  Future<void> changeExtensionSetting(
    String id,
    String settingId,
    Object value,
  ) => _send(
    () => _api.extensions.changeExtensionSettings(
      extensionId: id,
      body: {settingId: value},
    ),
  );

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
      final wait = int.tryParse(e.response?.headers.value('retry-after') ?? '');
      throw DaemonException(
        switch (detail) {
          String reason => reason,
          // An invalid extension package lists its problems too, each with its place: a field, a file or
          // the whole package.
          [{'loc': 'package', 'msg': String reason}, ...] =>
            'the package $reason',
          [{'loc': String place, 'msg': String reason}, ...] =>
            '$place: $reason',
          // A refused body (422) lists its errors; the first one is the reason to show.
          [{'msg': String reason}, ...] => reason.replaceFirst(
            'Value error, ',
            '',
          ),
          _ => 'The daemon refused the request ($status).',
        },
        code: code is String ? code : null,
        retryAfter: wait == null ? null : Duration(seconds: wait),
      );
    }
  }
}
