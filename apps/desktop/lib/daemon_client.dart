// shortcut: hand-written client of the daemon API. Replace it by the client generated from the
// OpenAPI schema (packages/api_client, issue S0-11) once that package exists.
import 'dart:convert';

import 'package:http/http.dart' as http;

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

  factory Metadata.fromJson(Map<String, dynamic> json) => Metadata(
    title: json['title'] as String? ?? '',
    year: json['year'] as int?,
    overview: json['overview'] as String? ?? '',
    rating: (json['rating'] as num?)?.toDouble(),
    posterUrl: json['poster_url'] as String?,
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

  factory MediaItem.fromJson(Map<String, dynamic> json) => MediaItem(
    path: json['path'] as String,
    kind: json['kind'] as String,
    title: json['title'] as String,
    year: json['year'] as int?,
    season: json['season'] as int?,
    episode: json['episode'] as int?,
    metadata: json['metadata'] == null
        ? null
        : Metadata.fromJson(json['metadata'] as Map<String, dynamic>),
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

  factory ScanResult.fromJson(Map<String, dynamic> json) => ScanResult(
    items: [
      for (final item in json['items'] as List<dynamic>)
        MediaItem.fromJson(item as Map<String, dynamic>),
    ],
    errors: List<String>.from(json['errors'] as List<dynamic>),
    tmdb: json['tmdb'] as String,
    attribution: json['attribution'] as String,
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
  Future<Source> addSource(String url, {String? username, String? password});
  Future<ScanResult> scan(String sourceId);
  Future<PairingCode> createPairingCode();
  Future<List<PairedDevice>> devices();
  Future<void> revokeDevice(String id);
}

class HttpDaemonClient implements DaemonClient {
  HttpDaemonClient(this.baseUrl, {this.token, http.Client? client})
    : _http = client ?? http.Client();

  @override
  final String baseUrl;

  /// Local token sent as `Authorization: Bearer` on every call; null when the app does not know it.
  final String? token;
  final http.Client _http;

  @override
  Map<String, String> get authHeaders => _headers();

  @override
  String streamUrl(String sourceId, String path) => Uri.parse(baseUrl)
      .replace(
        pathSegments: ['sources', sourceId, 'stream'],
        queryParameters: {'path': path},
      )
      .toString();

  @override
  Future<List<Source>> sources() async {
    final data = await _send(
      () => _http.get(Uri.parse('$baseUrl/sources'), headers: _headers()),
    ) as List<dynamic>;
    return [
      for (final s in data) Source(s['id'] as String, s['url'] as String),
    ];
  }

  @override
  Future<Source> addSource(
    String url, {
    String? username,
    String? password,
  }) async {
    final data = await _send(
      () => _http.post(
        Uri.parse('$baseUrl/sources'),
        headers: _headers({'Content-Type': 'application/json'}),
        body: jsonEncode({
          'url': url,
          if (username != null && username.isNotEmpty) 'username': username,
          if (password != null && password.isNotEmpty) 'password': password,
        }),
      ),
    ) as Map<String, dynamic>;
    return Source(data['id'] as String, data['url'] as String);
  }

  @override
  Future<ScanResult> scan(String sourceId) async {
    final data = await _send(
      () => _http.post(
        Uri.parse('$baseUrl/sources/$sourceId/scan'),
        headers: _headers(),
      ),
    ) as Map<String, dynamic>;
    return ScanResult.fromJson(data);
  }

  @override
  Future<PairingCode> createPairingCode() async {
    final data = await _send(
      () => _http.post(Uri.parse('$baseUrl/pairing'), headers: _headers()),
    ) as Map<String, dynamic>;
    return PairingCode(
      data['code'] as String,
      Duration(seconds: data['expires_in'] as int),
    );
  }

  @override
  Future<List<PairedDevice>> devices() async {
    final data = await _send(
      () => _http.get(Uri.parse('$baseUrl/devices'), headers: _headers()),
    ) as List<dynamic>;
    return [
      for (final d in data)
        PairedDevice(d['id'] as String, d['name'] as String),
    ];
  }

  @override
  Future<void> revokeDevice(String id) async {
    final uri = Uri.parse(baseUrl).replace(pathSegments: ['devices', id]);
    await _send(() => _http.delete(uri, headers: _headers()));
  }

  Map<String, String> _headers([Map<String, String> extra = const {}]) => {
    ...extra,
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Future<dynamic> _send(Future<http.Response> Function() call) async {
    final http.Response response;
    try {
      response = await call().timeout(const Duration(minutes: 2));
    } on Exception {
      throw DaemonException('Cannot reach the daemon at $baseUrl.');
    }
    // The daemon sends UTF-8 JSON without a charset: decode the bytes ourselves, or accents break.
    final dynamic body = response.bodyBytes.isEmpty
        ? null
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode == 401) {
      throw DaemonException(
        'The daemon refused the local token. Let this app start the daemon, or set MEDIAD_LOCAL_TOKEN '
        'to the token of the daemon that is running.',
      );
    }
    if (response.statusCode >= 400) {
      final detail = body is Map<String, dynamic> ? body['detail'] : null;
      throw DaemonException(
        detail is String
            ? detail
            : 'The daemon refused the request (${response.statusCode}).',
      );
    }
    return body;
  }
}
