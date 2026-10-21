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
        seen['${request.method} ${request.url.path}'] = request.headers['Authorization'];
        if (request.url.path == '/pairing') {
          return http.Response(jsonEncode({'code': '123456', 'expires_in': 120}), 200);
        }
        if (request.url.path == '/sources' && request.method == 'POST') {
          return http.Response(jsonEncode({'id': 's1', 'url': 'http://nas'}), 201);
        }
        return http.Response('[]', 200);
      }),
    );

    await client.sources();
    await client.addSource('http://nas');
    final code = await client.createPairingCode();

    expect(seen.values, everyElement('Bearer abc'));
    expect(seen.keys, containsAll(['GET /sources', 'POST /sources', 'POST /pairing']));
    expect(code.code, '123456');
    expect(code.expiresIn, const Duration(seconds: 120));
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
      throwsA(isA<DaemonException>().having((e) => e.message, 'message', contains('MEDIAD_LOCAL_TOKEN'))),
    );
    expect(header, isNull);
  });
}
