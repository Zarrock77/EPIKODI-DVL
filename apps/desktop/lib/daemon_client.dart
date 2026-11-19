import 'package:api_client/export.dart' as api;
import 'package:dio/dio.dart';

/// The daemon could not be reached or refused the request. [message] is meant for the user.
class DaemonException implements Exception {
  DaemonException(this.message);

  final String message;

  @override
  String toString() => message;
}

class Source {
  const Source(this.id, this.url);

  final String id;
  final String url;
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
  const PairingCode(this.code, this.expiresIn);

  final String code;
  final Duration expiresIn;
}

/// A phone paired with the daemon (`GET /devices`).
class PairedDevice {
  const PairedDevice(this.id, this.name);

  final String id;
  final String name;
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
  Future<ScanResult> scan(String sourceId);
  Future<PairingCode> createPairingCode();
  Future<List<PairedDevice>> devices();
  Future<void> revokeDevice(String id);
}

class HttpDaemonClient implements DaemonClient {
  HttpDaemonClient(this.baseUrl, {this.token, HttpClientAdapter? adapter}) {
    const timeout = Duration(minutes: 2);
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        headers: authHeaders,
        connectTimeout: timeout,
        sendTimeout: timeout,
        receiveTimeout: timeout,
      ),
    );
    if (adapter != null) dio.httpClientAdapter = adapter;
    _api = api.RestClient(dio);
  }

  @override
  final String baseUrl;

  /// Local token sent as `Authorization: Bearer` on every call; null when the app does not know it.
  final String? token;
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
    for (final s in await _send(_api.sources.listSources)) Source(s.id, s.url),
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
    return Source(s.id, s.url);
  }

  @override
  Future<ScanResult> scan(String sourceId) async =>
      ScanResult.from(await _send(() => _api.sources.scan(sourceId: sourceId)));

  @override
  Future<PairingCode> createPairingCode() async {
    final c = await _send(_api.pairing.startPairing);
    return PairingCode(c.code, Duration(seconds: c.expiresIn));
  }

  @override
  Future<List<PairedDevice>> devices() async => [
    for (final d in await _send(_api.devices.listDevices))
      PairedDevice(d.id, d.name),
  ];

  @override
  Future<void> revokeDevice(String id) =>
      _send(() => _api.devices.revokeDevice(deviceId: id));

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
      final detail = data is Map<String, dynamic> ? data['detail'] : null;
      throw DaemonException(
        detail is String ? detail : 'The daemon refused the request ($status).',
      );
    }
  }
}
