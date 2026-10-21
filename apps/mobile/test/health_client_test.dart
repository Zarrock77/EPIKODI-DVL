import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:salon_mobile/discovery.dart';
import 'package:salon_mobile/health_client.dart';

const _daemon = DaemonEndpoint(
  name: 'Living room',
  host: '192.168.1.10',
  port: 8000,
);

void main() {
  test('returns the status of GET /health', () async {
    late Uri requested;
    final client = HttpHealthClient(
      client: MockClient((request) async {
        requested = request.url;
        return http.Response('{"status": "ok"}', 200);
      }),
    );

    expect(await client.health(_daemon), 'ok');
    expect(requested, Uri.parse('http://192.168.1.10:8000/health'));
  });

  test('turns an HTTP error into a HealthException', () {
    final client = HttpHealthClient(
      client: MockClient((_) async => http.Response('', 503)),
    );

    expect(client.health(_daemon), throwsA(isA<HealthException>()));
  });

  test('turns a network failure or a bad body into a HealthException', () {
    final failing = HttpHealthClient(
      client: MockClient((_) async => throw http.ClientException('down')),
    );
    final garbled = HttpHealthClient(
      client: MockClient((_) async => http.Response('nope', 200)),
    );

    expect(failing.health(_daemon), throwsA(isA<HealthException>()));
    expect(garbled.health(_daemon), throwsA(isA<HealthException>()));
  });
}
