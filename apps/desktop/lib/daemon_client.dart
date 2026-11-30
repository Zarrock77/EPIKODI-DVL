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

class Metadata {
  const Metadata({
    required this.title,
    this.year,
    this.overview = '',
    this.rating,
    this.posterUrl,
  });

  factory Metadata.from(api.Metadata m) => Metadata(
    title: m.title ?? '',
    year: m.year,
    overview: m.overview,
    rating: m.rating?.toDouble(),
    posterUrl: m.posterUrl,
  );

  final String title;
  final int? year;
  final String overview;
  final double? rating;
  final String? posterUrl;
}

class MediaItem {
  const MediaItem({
    required this.path,
    required this.kind,
    required this.title,
    this.year,
    this.season,
    this.episode,
    this.metadata,
  });

  factory MediaItem.from(api.MediaItem i) => MediaItem(
    path: i.path,
    kind: i.kind,
    title: i.title,
    year: i.year,
    season: i.season,
    episode: i.episode,
    metadata: i.metadata == null ? null : Metadata.from(i.metadata!),
  );

  final String path;
  final String kind;
  final String title;
  final int? year;
  final int? season;
  final int? episode;
  final Metadata? metadata;

  bool get isEpisode => kind == 'episode';

  /// Short text used in lists and read out by screen readers.
  String get label {
    final name = metadata?.title.isNotEmpty == true ? metadata!.title : title;
    if (isEpisode) {
      final s = (season ?? 0).toString().padLeft(2, '0');
      final e = (episode ?? 0).toString().padLeft(2, '0');
      return '$name, season $s episode $e';
    }
    final y = year ?? metadata?.year;
    return y == null ? name : '$name ($y)';
  }
}

class ScanResult {
  const ScanResult({
    required this.items,
    required this.errors,
    required this.tmdb,
    required this.attribution,
  });

  factory ScanResult.from(api.ScanResult r) => ScanResult(
    items: [for (final item in r.items) MediaItem.from(item)],
    errors: r.errors,
    tmdb: r.tmdb.json!,
    attribution: r.attribution,
  );

  final List<MediaItem> items;

  /// Folders that could not be read; the rest of the library is still listed.
  final List<String> errors;

  /// "ok", "no_token" or "unavailable": whether details could be fetched.
  final String tmdb;
  final String attribution;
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

  /// Headers a player must send to fetch [streamUrl] (the daemon refuses anonymous streams).
  Map<String, String> get authHeaders;

  /// The daemon route that streams [path] (as returned by the scan) from the source [sourceId].
  String streamUrl(String sourceId, String path);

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
  Future<ScanResult> scan(String sourceId);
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

  @override
  String streamUrl(String sourceId, String path) => Uri.parse(baseUrl)
      .replace(
        pathSegments: ['sources', sourceId, 'stream'],
        queryParameters: {'path': path},
      )
      .toString();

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
  Future<ScanResult> scan(String sourceId) async =>
      ScanResult.from(await _send(() => _api.sources.scan(sourceId: sourceId)));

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
