import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:salon_mobile/pairing_client.dart';

import 'fakes.dart';

/// Answers every request with [answer], or fails like a dead network when it throws.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.answer);

  final ResponseBody Function(RequestOptions) answer;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => answer(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _reply(String body, int status, {Map<String, String>? headers}) =>
    ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
        for (final e in (headers ?? {}).entries) e.key: [e.value],
      },
    );

HttpPairingClient _client(ResponseBody Function(RequestOptions) answer) =>
    HttpPairingClient(adapter: _Adapter(answer));

Matcher _fails(PairingFailure failure) => throwsA(
  isA<PairingException>().having((e) => e.failure, 'failure', failure),
);

void main() {
  test('pair posts the code and the name, and returns the token', () async {
    late RequestOptions sent;
    final client = _client((request) {
      sent = request;
      return _reply('{"device_id": "d1", "token": "secret"}', 200);
    });

    expect(await client.pair(salon, '123456', 'Pixel'), 'secret');
    expect(sent.uri, Uri.parse('http://192.168.1.10:8000/pair'));
    expect(sent.data, {'code': '123456', 'device_name': 'Pixel'});
  });

  test('pair maps 401 and 403 to codeRefused', () {
    for (final status in [401, 403]) {
      final client = _client((_) => _reply('', status));
      expect(
        client.pair(salon, '123456', 'Pixel'),
        _fails(PairingFailure.codeRefused),
      );
    }
  });

  test('pair maps 429 to blocked and reads Retry-After', () async {
    final timed = _client(
      (_) => _reply('', 429, headers: {'retry-after': '300'}),
    );
    final bare = _client((_) => _reply('', 429));
    final odd = _client(
      (_) => _reply('', 429, headers: {'retry-after': 'soon'}),
    );

    for (final (client, wait) in [
      (timed, const Duration(minutes: 5)),
      (bare, null),
      (odd, null),
    ]) {
      expect(
        client.pair(salon, '123456', 'Pixel'),
        throwsA(
          isA<PairingException>()
              .having((e) => e.failure, 'failure', PairingFailure.blocked)
              .having((e) => e.retryAfter, 'retryAfter', wait),
        ),
      );
    }
  });

  test('pair maps other statuses and bad bodies to unavailable', () {
    final server = _client((_) => _reply('', 500));
    final garbled = _client((_) => _reply('{"nope": 1}', 200));

    expect(server.pair(salon, '1', 'P'), _fails(PairingFailure.unavailable));
    expect(garbled.pair(salon, '1', 'P'), _fails(PairingFailure.unavailable));
  });

  test('sources sends the bearer token and parses the list', () async {
    late RequestOptions sent;
    final client = _client((request) {
      sent = request;
      return _reply(
        '[{"id": "a", "kind": "webdav", "url": "http://nas/v", "name": "NAS", '
        '"content": "mixed", "last_scan_at": null}]',
        200,
      );
    });

    final sources = await client.sources(salon, 'secret');

    expect(sent.uri, Uri.parse('http://192.168.1.10:8000/sources'));
    expect(sent.headers['Authorization'], 'Bearer secret');
    expect(sources.single.id, 'a');
    expect(sources.single.url, 'http://nas/v');
  });

  test('sources maps 401 to tokenRejected, other failures to unavailable', () {
    final revoked = _client((_) => _reply('', 401));
    final forbidden = _client((_) => _reply('', 403));
    final down = _client(
      (options) => throw DioException.connectionError(
        requestOptions: options,
        reason: 'down',
      ),
    );

    expect(revoked.sources(salon, 't'), _fails(PairingFailure.tokenRejected));
    expect(forbidden.sources(salon, 't'), _fails(PairingFailure.unavailable));
    expect(down.sources(salon, 't'), _fails(PairingFailure.unavailable));
  });

  test('player calls map 401 to tokenRejected and 409 to noPlayer', () {
    final revoked = _client((_) => _reply('', 401));
    final none = _client((_) => _reply('', 409));

    expect(
      revoked.setPlaying(salon, 't', true),
      _fails(PairingFailure.tokenRejected),
    );
    expect(none.setPlaying(salon, 't', false), _fails(PairingFailure.noPlayer));
    expect(none.isPlaying(salon, 't'), _fails(PairingFailure.noPlayer));
  });

  test('setPlaying posts to resume or pause', () async {
    final paths = <String>[];
    final client = _client((options) {
      paths.add(options.path);
      return _reply('{"status": "sent"}', 200);
    });

    await client.setPlaying(salon, 't', true);
    await client.setPlaying(salon, 't', false);

    expect(paths, ['/player/resume', '/player/pause']);
  });

  test('isPlaying reads the state, null when no player is connected', () async {
    final playing = _client(
      (_) => _reply(
        '{"connected": true, "state": {"position_ms": 1, "duration_ms": 2, '
        '"playing": true}, "volume": null, '
        '"queue": {"items": [], "index": null}}',
        200,
      ),
    );
    final none = _client(
      (_) => _reply(
        '{"connected": false, "state": null, "volume": null, '
        '"queue": {"items": [], "index": null}}',
        200,
      ),
    );

    expect(await playing.isPlaying(salon, 't'), isTrue);
    expect(await none.isPlaying(salon, 't'), isNull);
  });
}
