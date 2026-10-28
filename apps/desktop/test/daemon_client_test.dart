import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:salon_desktop/daemon_client.dart';

void main() {
  test('every call carries the local token, and the pairing code is read from the answer', () async {
    final seen = <String, String?>{};
    final client = HttpDaemonClient(
      'http://d',
      token: 'abc',
      client: MockClient((request) async {
        seen['${request.method} ${request.url.path}'] =
            request.headers['Authorization'];
        if (request.url.path == '/pairing') {
          return http.Response(
            jsonEncode({'code': '123456', 'expires_in': 120}),
            200,
          );
        }
        if (request.url.path == '/sources' && request.method == 'POST') {
          return http.Response(
            jsonEncode({'id': 's1', 'url': 'http://nas'}),
            201,
          );
        }
        return http.Response('[]', 200);
      }),
    );

    await client.sources();
    await client.addSource('http://nas');
    final code = await client.createPairingCode();

    expect(seen.values, everyElement('Bearer abc'));
    expect(
      seen.keys,
      containsAll(['GET /sources', 'POST /sources', 'POST /pairing']),
    );
    expect(code.code, '123456');
    expect(code.expiresIn, const Duration(seconds: 120));
  });

  test('the stream URL targets the daemon route with the path encoded, and the headers carry the token', () {
    final client = HttpDaemonClient('http://d:8000', token: 'abc');

    final uri = Uri.parse(client.streamUrl('s1', '/Films/Big Buck Bunny.mkv'));

    expect(uri.path, '/sources/s1/stream');
    expect(uri.queryParameters['path'], '/Films/Big Buck Bunny.mkv');
    expect(uri.host, 'd');
    expect(client.authHeaders, {'Authorization': 'Bearer abc'});
    expect(HttpDaemonClient('http://d').authHeaders, isEmpty);
  });

  test('devices are listed and revoked with DELETE /devices/{id}', () async {
    final calls = <String>[];
    final client = HttpDaemonClient(
      'http://d',
      token: 'abc',
      client: MockClient((request) async {
        calls.add(
          '${request.method} ${request.url.path} ${request.headers['Authorization']}',
        );
        if (request.method == 'DELETE') return http.Response('', 204);
        return http.Response(
          jsonEncode([
            {'id': 'd1', 'name': 'Pixel 8'},
          ]),
          200,
        );
      }),
    );

    final devices = await client.devices();
    await client.revokeDevice('d1');

    expect(devices.single.name, 'Pixel 8');
    expect(calls, ['GET /devices Bearer abc', 'DELETE /devices/d1 Bearer abc']);
  });

  test('a refused revocation reports the daemon reason', () async {
    final client = HttpDaemonClient(
      'http://d',
      client: MockClient(
        (_) async => http.Response('{"detail":"unknown device"}', 404),
      ),
    );

    await expectLater(
      client.revokeDevice('x'),
      throwsA(
        isA<DaemonException>().having(
          (e) => e.message,
          'message',
          'unknown device',
        ),
      ),
    );
  });

  test('without a token no Authorization header is sent, and a 401 says what to do', () async {
    String? header = 'unset';
    final client = HttpDaemonClient(
      'http://d',
      client: MockClient((request) async {
        header = request.headers['Authorization'];
        return http.Response('{"detail":"Unauthorized"}', 401);
      }),
    );

    await expectLater(
      client.sources(),
      throwsA(
        isA<DaemonException>().having(
          (e) => e.message,
          'message',
          contains('MEDIAD_LOCAL_TOKEN'),
        ),
      ),
    );
    expect(header, isNull);
  });
}
