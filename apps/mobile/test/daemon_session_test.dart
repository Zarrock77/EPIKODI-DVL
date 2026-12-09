import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/connection/app_error.dart';
import 'package:salon_mobile/connection/daemon_session.dart';
import 'package:salon_mobile/connection/discovery.dart';

import 'fakes.dart';

Matcher _fails(AppErrorKind kind) =>
    throwsA(isA<AppError>().having((e) => e.kind, 'kind', kind));

/// The error a call answered with [answer] maps to.
Future<AppError> _errorOf(ResponseBody answer) async {
  final session = DaemonSession(
    salon,
    'token',
    httpAdapter: FakeDaemon({'GET /sources': (_) => answer}),
  );
  try {
    await session.call((rest) => rest.sources.listSources());
  } on AppError catch (error) {
    return error;
  }
  throw StateError('the call did not fail');
}

void main() {
  group('DaemonSession', () {
    test('calls the daemon with its base URL and the device token', () async {
      final daemon = FakeDaemon();
      final session = DaemonSession(salon, 'secret', httpAdapter: daemon);

      final sources = await session.call((rest) => rest.sources.listSources());

      expect(sources.single.url, 'http://nas.local/videos');
      final sent = daemon.requests.single;
      expect(sent.uri, Uri.parse('http://192.168.1.10:8000/sources'));
      expect(sent.headers['Authorization'], 'Bearer secret');
      expect(sent.connectTimeout, const Duration(seconds: 5));
    });

    test('a refused token sets unpaired', () async {
      final session = DaemonSession(
        salon,
        'revoked',
        httpAdapter: FakeDaemon({
          'GET /sources': (_) => failure(401, 'unauthorized'),
        }),
      );

      await expectLater(
        session.call((rest) => rest.sources.listSources()),
        _fails(AppErrorKind.unauthorized),
      );
      expect(session.unpaired.value, isTrue);
    });

    test('another failure leaves the session paired', () async {
      final session = DaemonSession(
        salon,
        'token',
        httpAdapter: FakeDaemon()..offline = true,
      );

      await expectLater(
        session.call((rest) => rest.sources.listSources()),
        _fails(AppErrorKind.unreachable),
      );
      expect(session.unpaired.value, isFalse);
    });
  });

  group('AppError.from', () {
    test('maps the ADR 0003 codes', () async {
      final cases = {
        failure(401, 'unauthorized'): AppErrorKind.unauthorized,
        failure(409, 'player_not_connected'): AppErrorKind.playerNotConnected,
        failure(502, 'source_unreachable'): AppErrorKind.sourceUnreachable,
        failure(429, 'too_many_attempts'): AppErrorKind.tooManyAttempts,
        failure(409, 'no_active_profile'): AppErrorKind.unexpected,
        failure(404, 'not_found'): AppErrorKind.unexpected,
      };
      for (final MapEntry(key: answer, value: kind) in cases.entries) {
        final error = await _errorOf(answer);
        expect(error.kind, kind, reason: '${error.code}');
      }
    });

    test('falls back on the status when the body has no code', () async {
      expect(
        (await _errorOf(reply('oops', status: 401))).kind,
        AppErrorKind.unauthorized,
      );
      expect(
        (await _errorOf(reply(null, status: 502))).kind,
        AppErrorKind.sourceUnreachable,
      );
      expect(
        (await _errorOf(reply(null, status: 500))).kind,
        AppErrorKind.unexpected,
      );
    });

    test('a body outside the schema is unexpected', () async {
      expect(
        (await _errorOf(reply({'not': 'a list'}))).kind,
        AppErrorKind.unexpected,
      );
    });

    test('a connection lost during a call is unreachable', () async {
      for (final lost in <Exception>[
        const SocketException('Software caused connection abort'),
        const HttpException('Connection reset by peer'),
      ]) {
        final session = DaemonSession(
          salon,
          'token',
          // The adapter throws as is: Dio wraps it as `unknown`, like a reset socket.
          httpAdapter: FakeDaemon({'GET /sources': (_) => throw lost}),
        );
        await expectLater(
          session.call((rest) => rest.sources.listSources()),
          _fails(AppErrorKind.unreachable),
          reason: '$lost',
        );
      }
    });

    test('reads Retry-After in seconds, and ignores the rest', () async {
      Future<Duration?> wait(String value) async => (await _errorOf(
        failure(429, 'too_many_attempts', headers: {'retry-after': value}),
      )).retryAfter;

      expect(await wait('300'), const Duration(seconds: 300));
      expect(await wait('Wed, 21 Oct 2026 07:28:00 GMT'), isNull);
      expect(await wait('0'), isNull);
    });

    test('every kind has a message that says what to do', () {
      for (final kind in AppErrorKind.values) {
        expect(AppError(kind).message, isNotEmpty);
      }
      expect(
        const AppError(
          AppErrorKind.tooManyAttempts,
          retryAfter: Duration(seconds: 61),
        ).message,
        contains('about 2 minutes'),
      );
      expect(
        const AppError(AppErrorKind.tooManyAttempts).message,
        contains('a few minutes'),
      );
    });
  });

  group('DaemonConnector', () {
    test('pair posts the code and the name, and stores the token', () async {
      final daemon = FakeDaemon();
      final store = FakeStore();

      final session = await connector(
        daemon,
        store,
      ).pair(salon, '123456', 'Pixel');

      expect(session.endpoint, salon);
      // Then GET /health, which this daemon does not answer: no id, the token stays by address.
      final sent = daemon.requests.first;
      expect(sent.uri, Uri.parse('http://192.168.1.10:8000/pair'));
      expect(sent.data, {'code': '123456', 'device_name': 'Pixel'});
      expect(sent.headers.containsKey('Authorization'), isFalse);
      expect(store.tokens, {'192.168.1.10:8000': 'device-token'});
    });

    test('pair maps 401 and 403 to codeRefused, and stores nothing', () async {
      for (final (status, code) in [
        (401, 'unauthorized'),
        (403, 'forbidden'),
      ]) {
        final store = FakeStore();
        final daemon = FakeDaemon({'POST /pair': (_) => failure(status, code)});
        await expectLater(
          connector(daemon, store).pair(salon, '123456', 'Pixel'),
          _fails(AppErrorKind.codeRefused),
        );
        expect(store.tokens, isEmpty);
      }
    });

    test('pair keeps the delay of a blocked pairing', () async {
      final daemon = FakeDaemon({
        'POST /pair': (_) =>
            failure(429, 'too_many_attempts', headers: {'retry-after': '120'}),
      });
      await expectLater(
        connector(daemon, FakeStore()).pair(salon, '123456', 'Pixel'),
        throwsA(
          isA<AppError>().having(
            (e) => e.retryAfter,
            'retryAfter',
            const Duration(minutes: 2),
          ),
        ),
      );
    });

    test('stored gives a session only when a token is stored', () async {
      final daemon = FakeDaemon();
      expect(await connector(daemon, FakeStore()).stored(salon), isNull);

      final session = await connector(daemon, FakeStore('saved')).stored(salon);
      await session!.call((rest) => rest.sources.listSources());
      expect(daemon.requests.last.headers['Authorization'], 'Bearer saved');
    });

    test('pair learns the daemon id and keys the token by it', () async {
      final daemon = FakeDaemon({'GET /health': (_) => _health('abc')});
      final store = FakeStore();

      final session = await connector(
        daemon,
        store,
      ).pair(salon, '123456', 'Pixel');

      expect(session.endpoint.id, 'abc');
      expect(store.tokens, {'abc': 'device-token'});
      expect(store.lastDaemon?.id, 'abc');
    });

    // Review of #417: the id is public (mDNS, open GET /health), anyone can claim it.
    group('a token kept by id', () {
      const attacker = DaemonEndpoint(
        name: 'Living room',
        host: '10.0.0.66',
        port: 8000,
        id: 'abc',
      );
      late FakeDaemon daemon;
      late FakeStore store;

      setUp(() {
        daemon = FakeDaemon({'GET /health': (_) => _health('abc')});
        store = FakeStore()
          ..tokens['abc'] = 'saved'
          ..allowed['abc'] = '192.168.1.10:8000';
      });

      test(
        'is not sent to a scanned or typed address of another host',
        () async {
          const scanned = DaemonEndpoint(
            name: '10.0.0.66',
            host: '10.0.0.66',
            port: 8000,
          );
          expect(await connector(daemon, store).stored(scanned), isNull);
          expect(daemon.requests, isEmpty);
        },
      );

      test('is not sent to another address announcing the same id', () async {
        final connect = connector(daemon, store);

        expect(await connect.stored(attacker), isNull);
        expect(await connect.pairedElsewhere(attacker), '192.168.1.10:8000');
        expect(daemon.requests, isEmpty);
      });

      test('goes to a new address once the user confirmed it', () async {
        final session = await connector(daemon, store).confirmAddress(attacker);

        expect(session?.endpoint, attacker);
        expect(store.allowed['abc'], '10.0.0.66:8000');
        expect(store.lastDaemon, attacker);
      });
    });

    test(
      'an old token kept by address is read without asking the id',
      () async {
        final daemon = FakeDaemon();
        final session = await connector(
          daemon,
          FakeStore('saved'),
        ).stored(salon);

        expect(session, isNotNull);
        expect(daemon.requests, isEmpty);
      },
    );
  });
}

/// `GET /health` of a daemon with the id [id].
ResponseBody _health(String id) =>
    reply({'status': 'ok', 'api_version': 1, 'daemon_id': id});
