import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:salon_mobile/pairing_client.dart';

import 'fakes.dart';

HttpPairingClient _client(http.Response Function(http.Request) answer) =>
    HttpPairingClient(client: MockClient((request) async => answer(request)));

Matcher _fails(PairingFailure failure) => throwsA(
  isA<PairingException>().having((e) => e.failure, 'failure', failure),
);

void main() {
  test('pair posts the code and the name, and returns the token', () async {
    late http.Request sent;
    final client = _client((request) {
      sent = request;
      return http.Response('{"device_id": "d1", "token": "secret"}', 200);
    });

    expect(await client.pair(salon, '123456', 'Pixel'), 'secret');
    expect(sent.url, Uri.parse('http://192.168.1.10:8000/pair'));
    expect(jsonDecode(sent.body), {'code': '123456', 'device_name': 'Pixel'});
  });

  test('pair maps 401 and 403 to codeRefused', () {
    for (final status in [401, 403]) {
      final client = _client((_) => http.Response('', status));
      expect(
        client.pair(salon, '123456', 'Pixel'),
        _fails(PairingFailure.codeRefused),
      );
    }
  });

  test('pair maps 429 to blocked and reads Retry-After', () async {
    final timed = _client(
      (_) => http.Response('', 429, headers: {'retry-after': '300'}),
    );
    final bare = _client((_) => http.Response('', 429));
    final odd = _client(
      (_) => http.Response('', 429, headers: {'retry-after': 'soon'}),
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
    final server = _client((_) => http.Response('', 500));
    final garbled = _client((_) => http.Response('{"nope": 1}', 200));

    expect(server.pair(salon, '1', 'P'), _fails(PairingFailure.unavailable));
    expect(garbled.pair(salon, '1', 'P'), _fails(PairingFailure.unavailable));
  });

  test('sources sends the bearer token and parses the list', () async {
    late http.Request sent;
    final client = _client((request) {
      sent = request;
      return http.Response('[{"id": "a", "url": "http://nas/v"}]', 200);
    });

    final sources = await client.sources(salon, 'secret');

    expect(sent.url, Uri.parse('http://192.168.1.10:8000/sources'));
    expect(sent.headers['Authorization'], 'Bearer secret');
    expect(sources.single.id, 'a');
    expect(sources.single.url, 'http://nas/v');
  });

  test('sources maps 401 to tokenRejected, other failures to unavailable', () {
    final revoked = _client((_) => http.Response('', 401));
    final forbidden = _client((_) => http.Response('', 403));
    final down = HttpPairingClient(
      client: MockClient((_) async => throw http.ClientException('down')),
    );

    expect(revoked.sources(salon, 't'), _fails(PairingFailure.tokenRejected));
    expect(forbidden.sources(salon, 't'), _fails(PairingFailure.unavailable));
    expect(down.sources(salon, 't'), _fails(PairingFailure.unavailable));
  });
}
