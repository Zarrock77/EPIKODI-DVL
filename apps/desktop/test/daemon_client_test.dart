import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:salon_desktop/daemon_client.dart';

/// Answers every request with [answer] instead of reaching the network.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.answer);

  final ResponseBody Function(RequestOptions options) answer;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => answer(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody reply(Object? body, int status) => ResponseBody.fromString(
  body is String ? body : jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

void main() {
  test('every call carries the local token, and the pairing code is read from the answer', () async {
    final seen = <String, String?>{};
    final client = HttpDaemonClient(
      'http://d',
      token: 'abc',
      adapter: FakeAdapter((request) {
        seen['${request.method} ${request.path}'] =
            request.headers['Authorization'];
        if (request.path == '/pairing') {
          return reply({
            'code': '123456',
            'expires_in': 120,
            'pairing_uri':
                'mediad://pair?v=1&host=192.168.1.10&port=8000&code=123456',
          }, 200);
        }
        if (request.path == '/sources' && request.method == 'POST') {
          return reply({
            'id': '1',
            'kind': 'webdav',
            'url': 'http://nas',
            'name': 'nas',
            'content': 'mixed',
            'last_scan_at': null,
          }, 201);
        }
        return reply('[]', 200);
      }),
    );

    await client.sources();
    await client.addSource('http://nas', name: 'nas');
    final code = await client.createPairingCode();

    expect(seen.values, everyElement('Bearer abc'));
    expect(
      seen.keys,
      containsAll(['GET /sources', 'POST /sources', 'POST /pairing']),
    );
    expect(code.code, '123456');
    expect(code.expiresIn, const Duration(seconds: 120));
    expect(
      code.pairingUri,
      'mediad://pair?v=1&host=192.168.1.10&port=8000&code=123456',
    );

    client.token = 'new'; // the daemon was started again
    await client.sources();

    expect(seen['GET /sources'], 'Bearer new');
    expect(client.authHeaders, {'Authorization': 'Bearer new'});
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
      adapter: FakeAdapter((request) {
        calls.add(
          '${request.method} ${request.path} ${request.headers['Authorization']}',
        );
        if (request.method == 'DELETE') return reply('', 204);
        return reply([
          {'id': 'd1', 'name': 'Pixel 8'},
        ], 200);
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
      adapter: FakeAdapter((_) => reply({'detail': 'unknown device'}, 404)),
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

  test('sources, folders and index progress are read, a source is removed with DELETE', () async {
    final calls = <String>[];
    final client = HttpDaemonClient(
      'http://d',
      adapter: FakeAdapter((request) {
        calls.add('${request.method} ${request.uri}');
        if (request.method == 'DELETE') return reply('', 204);
        if (request.path == '/folders') {
          return reply({
            'path': r'C:\',
            'parent': null,
            'folders': [
              {'name': 'Films', 'path': r'C:\Films'},
            ],
          }, 200);
        }
        if (request.path.endsWith('/index')) {
          return reply({'state': 'running', 'found': 4}, 200);
        }
        return reply([
          {
            'id': '1',
            'kind': 'local',
            'url': r'C:\Films',
            'name': 'Films',
            'content': 'movies',
            'last_scan_at': '2026-11-19T10:00:00Z',
          },
        ], 200);
      }),
    );

    final source = (await client.sources()).single;
    final list = await client.folders(r'C:\');
    final progress = await client.indexProgress('1');
    await client.removeSource('1');

    expect(
      (source.name, source.kind, source.content, source.lastScanAt),
      ('Films', 'local', 'movies', DateTime.utc(2026, 11, 19, 10)),
    );
    expect(
      (list.path, list.parent, list.folders.single.path),
      (r'C:\', null, r'C:\Films'),
    );
    expect((progress.state, progress.found), ('running', 4));
    expect(calls.last, 'DELETE http://d/sources/1');
    expect(calls[1], contains('path=C%3A%5C'));
  });

  test(
    'a body refused with 422 reports the first reason of the list',
    () async {
      final client = HttpDaemonClient(
        'http://d',
        adapter: FakeAdapter(
          (_) => reply({
            'detail': [
              {
                'type': 'value_error',
                'msg':
                    'Value error, this folder does not exist or cannot be read',
              },
            ],
          }, 422),
        ),
      );

      await expectLater(
        client.addSource(r'C:\Nope', name: 'Nope', kind: 'local'),
        throwsA(
          isA<DaemonException>().having(
            (e) => e.message,
            'message',
            'this folder does not exist or cannot be read',
          ),
        ),
      );
    },
  );

  test('without a token no Authorization header is sent, and a 401 says what to do', () async {
    String? header = 'unset';
    final client = HttpDaemonClient(
      'http://d',
      adapter: FakeAdapter((request) {
        header = request.headers['Authorization'];
        return reply({'detail': 'Unauthorized'}, 401);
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

  test('profiles: list, the active one (none at first), activate, create, change, delete, avatars', () async {
    final seen = <String>[];
    Object? body;
    var active = false;
    const sam = {
      'id': 2,
      'name': 'Sam',
      'avatar': 'fox',
      'avatar_url': '/avatars/fox',
      'created_at': '2026-11-25T10:00:00+00:00',
    };
    final client = HttpDaemonClient(
      'http://d',
      token: 'abc',
      adapter: FakeAdapter((request) {
        seen.add('${request.method} ${request.path}');
        body = request.data;
        return switch ((request.method, request.path)) {
          ('GET', '/profiles') => reply({
            'items': [sam],
          }, 200),
          ('GET', '/profiles/active') when !active => reply({
            'detail': 'no profile is active yet: choose one on the TV',
            'code': 'no_active_profile',
          }, 409),
          ('GET', '/profiles/active') => reply(sam, 200),
          ('POST', '/profiles/2/activate') => (() {
            active = true;
            return reply(sam, 200);
          })(),
          ('POST', '/profiles') => reply({
            'detail': 'another profile already has this name',
            'code': 'name_taken',
          }, 409),
          ('PATCH', '/profiles/2') => reply({
            ...sam,
            'avatar': null,
            'avatar_url': null,
          }, 200),
          ('DELETE', '/profiles/2') => ResponseBody.fromString('', 204),
          ('GET', '/avatars') => reply({
            'items': [
              {'name': 'fox', 'label': 'Fox', 'url': '/avatars/fox'},
            ],
          }, 200),
          _ => reply({'detail': 'Not Found', 'code': 'not_found'}, 404),
        };
      }),
    );

    final profile = (await client.profiles()).single;
    expect(
      [profile.id, profile.name, profile.avatar, profile.avatarUrl],
      [2, 'Sam', 'fox', '/avatars/fox'],
    );
    expect(await client.activeProfile(), isNull);
    expect((await client.activateProfile(2)).name, 'Sam');
    expect((await client.activeProfile())!.id, 2);

    await expectLater(
      client.createProfile('Sam', avatar: 'fox'),
      throwsA(
        isA<DaemonException>()
            .having((e) => e.code, 'code', 'name_taken')
            .having(
              (e) => e.message,
              'message',
              'another profile already has this name',
            ),
      ),
    );
    expect(body, {'name': 'Sam', 'avatar': 'fox'});

    // A change sends both fields: a null avatar goes back to the initial.
    expect((await client.changeProfile(2, name: 'Sam')).avatarUrl, isNull);
    expect(body, {'name': 'Sam', 'avatar': null});

    await client.deleteProfile(2);
    final avatar = (await client.avatars()).single;
    expect(
      [avatar.name, avatar.label, avatar.url],
      ['fox', 'Fox', '/avatars/fox'],
    );
    expect(seen, contains('DELETE /profiles/2'));
  });
}
