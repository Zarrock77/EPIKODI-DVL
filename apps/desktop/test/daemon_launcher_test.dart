import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:salon_desktop/daemon_client.dart';
import 'package:salon_desktop/daemon_launcher.dart';

class FakeProcess implements Process {
  final exit = Completer<int>();
  final errors = StreamController<List<int>>();

  /// Exits by itself when its stdin is closed, as the daemon does (`MEDIAD_EXIT_WITH_PARENT`).
  bool quitsOnEndOfInput = false;
  bool inputClosed = false;
  late final input = StreamController<List<int>>()
    ..stream.listen(
      null,
      onDone: () {
        inputClosed = true;
        if (quitsOnEndOfInput) die(0);
      },
    );

  @override
  late final IOSink stdin = IOSink(input);

  /// Writes [line] on the error output, closes it and exits with [code].
  void die(int code, [String? line]) {
    if (exit.isCompleted) return;
    if (line != null) errors.add(utf8.encode('$line\n'));
    errors.close();
    exit.complete(code);
  }

  @override
  Stream<List<int>> get stderr => errors.stream;

  @override
  Stream<List<int>> get stdout => const Stream.empty();

  @override
  int get pid => 4242;

  @override
  Future<int> get exitCode => exit.future;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A daemon that answers /health once [up], and a starter that brings it up after a short delay.
class Harness {
  bool up = false;

  /// The processes started from now on stop at once.
  bool diesAtOnce = false;

  /// Status of the authenticated route `GET /sources`.
  int sourcesStatus = 200;
  final started = <List<Object>>[];
  final killed = <Process>[];

  /// The first process started; [processes] holds all of them.
  final process = FakeProcess();
  final processes = <FakeProcess>[];

  /// The daemon stops by itself, as after a crash.
  void crash() {
    up = false;
    processes.last.die(1);
  }

  /// The next `/health` checks to drop, as a connection closed by the daemon under a request.
  var droppedChecks = 0;

  late final http.Client client = MockClient((request) async {
    if (!up) throw http.ClientException('connection refused');
    if (request.url.path == '/health' && droppedChecks > 0) {
      droppedChecks--;
      throw http.ClientException('connection closed before full header');
    }
    if (request.url.path == '/sources') {
      return http.Response('[]', sourcesStatus);
    }
    return http.Response('{"status":"ok"}', 200);
  });

  DaemonLauncher launcher({
    String url = 'http://127.0.0.1:8000',
    String? command,
    String? appDir,
    Map<String, String> environment = const {},
    Duration timeout = const Duration(seconds: 5),
    bool comesUp = true,
    Object? startError,
    int maxRestarts = 3,
    Duration watchInterval = const Duration(seconds: 5),
    Duration restartDelay = const Duration(milliseconds: 10),
    Duration stableAfter = const Duration(minutes: 1),
  }) => DaemonLauncher(
    url,
    command: command,
    appDir: appDir,
    environment: environment,
    startupTimeout: timeout,
    maxRestarts: maxRestarts,
    restartDelay: restartDelay,
    stableAfter: stableAfter,
    watchInterval: watchInterval,
    client: client,
    start: (exe, args, env) async {
      started.add([exe, args, env]);
      if (startError != null) throw startError;
      final p = processes.isEmpty ? process : FakeProcess();
      processes.add(p);
      if (diesAtOnce) {
        p.die(1, 'boom');
      } else if (comesUp) {
        Timer(const Duration(milliseconds: 300), () => up = true);
      }
      return p;
    },
    kill: (p) async {
      killed.add(p);
      (p as FakeProcess).die(-1);
    },
  );
}

void main() {
  group('stopProcess', () {
    test(
      'closes stdin, and a daemon that quits by itself is not killed',
      () async {
        final process = FakeProcess()..quitsOnEndOfInput = true;
        final forced = <Process>[];

        await stopProcess(process, force: (p) async => forced.add(p));

        expect(process.inputClosed, isTrue);
        expect(process.exit.isCompleted, isTrue);
        expect(forced, isEmpty);
      },
    );

    test('kills a daemon still running after the grace delay', () async {
      final process = FakeProcess();
      final forced = <Process>[];

      await stopProcess(
        process,
        grace: const Duration(milliseconds: 50),
        force: (p) async => forced.add(p),
      );

      expect(process.inputClosed, isTrue);
      expect(forced, [process]);
    });
  });

  test('a daemon that is already running is reused and left alone', () async {
    final h = Harness()..up = true;
    final launcher = h.launcher();

    await launcher.ensureRunning();
    await launcher.stop();

    expect(h.started, isEmpty);
    expect(h.killed, isEmpty);
  });

  test('starts the daemon on the port of the URL, waits for it, and stops what it started', () async {
    final h = Harness();
    final launcher = h.launcher(
      url: 'http://localhost:8123',
      command: 'mediad --fast',
    );

    await launcher.ensureRunning();

    expect(h.up, isTrue);
    final env = h.started.single[2] as Map<String, String>;
    expect(h.started.single.take(2), [
      'mediad',
      ['--fast'],
    ]);
    expect(env['MEDIAD_PORT'], '8123');
    expect(
      env['MEDIAD_LOCAL_TOKEN'],
      matches(RegExp(r'^[0-9a-f]{64}$')),
    ); // 32 bytes, hex
    expect(env['MEDIAD_EXIT_WITH_PARENT'], '1');
    expect(
      env.containsKey('MEDIAD_HOST'),
      isFalse,
    ); // a command of the developer: loopback default
    expect(
      launcher.token,
      env['MEDIAD_LOCAL_TOKEN'],
    ); // the app sends the token it gave the daemon
    expect(h.killed, isEmpty);

    await launcher.stop();
    await launcher.stop(); // a second stop does nothing

    expect(h.killed, [h.process]);
  });

  test('a daemon already running is authenticated with the token of our environment, if any', () async {
    final h = Harness()..up = true;

    final withToken = h.launcher(
      environment: {'MEDIAD_LOCAL_TOKEN': 'from-env'},
    );
    await withToken.ensureRunning();
    final without = h.launcher();
    await without.ensureRunning();

    expect(withToken.token, 'from-env');
    expect(without.token, isNull);
  });

  test('each start gets a new token', () {
    expect(
      DaemonLauncher.generateToken(),
      isNot(DaemonLauncher.generateToken()),
    );
  });

  test('does not start a daemon that lives on another machine', () async {
    final h = Harness();

    await h.launcher(url: 'http://192.168.1.10:8000').ensureRunning();

    expect(h.started, isEmpty);
  });

  test('a daemon already running that refuses our token is an error, without the token', () async {
    final h = Harness()
      ..up = true
      ..sourcesStatus = 401;
    final launcher = h.launcher(environment: {'MEDIAD_LOCAL_TOKEN': 'secret'});

    await expectLater(
      launcher.ensureRunning(),
      throwsA(
        isA<DaemonException>().having(
          (e) => e.message,
          'message',
          allOf(contains('refuses the local token'), isNot(contains('secret'))),
        ),
      ),
    );
    expect(h.started, isEmpty);
  });

  test('fails with a message when the daemon exits right away', () async {
    final h = Harness();
    final launcher = h.launcher(comesUp: false);
    h.process.die(3);

    await expectLater(
      launcher.ensureRunning(),
      throwsA(
        isA<DaemonException>().having(
          (e) => e.message,
          'message',
          contains('exit code 3'),
        ),
      ),
    );
    await launcher.stop();

    expect(h.killed, isEmpty); // nothing left to stop
  });

  test(
    'a wrong setting (exit code 2) is told apart, with the last error line',
    () async {
      final h = Harness();
      final launcher = h.launcher(comesUp: false);
      h.process.die(2, 'mediad: MEDIAD_PORT must be a port number, not "x"');

      await expectLater(
        launcher.ensureRunning(),
        throwsA(
          isA<DaemonException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('refused one of its settings'),
              contains('MEDIAD_PORT must be a port number'),
            ),
          ),
        ),
      );
    },
  );

  test('a database it cannot open (exit code 1) is told apart, and the token is hidden', () async {
    final h = Harness();
    late String token;
    final launcher = DaemonLauncher(
      'http://127.0.0.1:8000',
      environment: const {},
      client: h.client,
      start: (exe, args, env) async {
        token = env['MEDIAD_LOCAL_TOKEN']!;
        h.process.die(1, 'cannot start: database is locked ($token)');
        return h.process;
      },
    );

    final error = await launcher.ensureRunning().then<Object?>(
      (_) => null,
      onError: (Object e) => e,
    );

    expect(error, isA<DaemonException>());
    final message = (error! as DaemonException).message;
    expect(message, contains('database'));
    expect(message, contains('database is locked'));
    expect(message, isNot(contains(token)));
  });

  test('fails and stops the process when the daemon never answers', () async {
    final h = Harness();
    final launcher = h.launcher(
      comesUp: false,
      timeout: const Duration(milliseconds: 500),
    );

    await expectLater(
      launcher.ensureRunning(),
      throwsA(
        isA<DaemonException>().having(
          (e) => e.message,
          'message',
          contains('did not answer'),
        ),
      ),
    );

    expect(h.killed, [h.process]);
  });

  test('fails with a message when the executable does not exist', () async {
    final h = Harness();
    final launcher = h.launcher(
      startError: const ProcessException('uv', [], 'not found'),
    );

    await expectLater(
      launcher.ensureRunning(),
      throwsA(
        isA<DaemonException>().having(
          (e) => e.message,
          'message',
          contains('cannot be found or run'),
        ),
      ),
    );
  });

  test(
    'restarts the daemon it started after a crash, with a new token',
    () async {
      final h = Harness();
      final launcher = h.launcher();
      await launcher.ensureRunning();
      final first = launcher.token;
      final restarted = launcher.events.first;

      h.crash();

      expect(await restarted.timeout(const Duration(seconds: 5)), isNull);
      expect(h.started, hasLength(2));
      final env = h.started.last[2] as Map<String, String>;
      expect(launcher.token, env['MEDIAD_LOCAL_TOKEN']);
      expect(launcher.token, isNot(first));

      await launcher.stop(); // an exit we asked for is not a crash
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(h.killed, [h.processes.last]);
      expect(h.started, hasLength(2));
    },
  );

  test('gives up when the restarts fail, with the reason', () async {
    final h = Harness();
    final launcher = h.launcher(maxRestarts: 2);
    await launcher.ensureRunning();
    final stopped = launcher.events.first;

    h.diesAtOnce = true;
    h.crash();

    final error = await stopped.timeout(const Duration(seconds: 5));
    expect(
      error?.message,
      allOf(contains('could not be started again'), contains('boom')),
    );
    expect(h.started, hasLength(3)); // the first start and 2 restarts
  });

  test('gives up when the daemon keeps crashing after its restarts', () async {
    final h = Harness();
    final launcher = h.launcher(maxRestarts: 2);
    await launcher.ensureRunning();
    final events = <DaemonException?>[];
    final done = Completer<void>();
    launcher.events.listen((e) {
      events.add(e);
      e == null ? h.crash() : done.complete();
    });

    h.crash();
    await done.future.timeout(const Duration(seconds: 5));

    expect(events.take(2), [null, null]);
    expect(events.last?.message, contains('keeps stopping'));
  });

  test(
    'a daemon that ran long enough starts a new series of restarts',
    () async {
      final h = Harness();
      final launcher = h.launcher(
        maxRestarts: 1,
        stableAfter: const Duration(milliseconds: 100),
      );
      await launcher.ensureRunning();

      var restarted = launcher.events.first;
      h.crash();
      expect(await restarted.timeout(const Duration(seconds: 5)), isNull);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      restarted = launcher.events.first;
      h.crash(); // a second crash, but after stableAfter: restarted again

      expect(await restarted.timeout(const Duration(seconds: 5)), isNull);
      expect(h.started, hasLength(3));
      await launcher.stop();
    },
  );

  test('stop() during the delay before a restart starts nothing', () async {
    final h = Harness();
    final launcher = h.launcher(
      restartDelay: const Duration(milliseconds: 200),
    );
    await launcher.ensureRunning();
    final events = <DaemonException?>[];
    launcher.events.listen(events.add);

    h.crash();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await launcher.stop();
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(h.started, hasLength(1));
    expect(events, isEmpty);
  });

  test(
    'stop() while a restart is starting kills it and tries no more',
    () async {
      final h = Harness();
      final launcher = h.launcher();
      await launcher.ensureRunning();
      final events = <DaemonException?>[];
      launcher.events.listen(events.add);

      h.crash();
      while (h.started.length < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await launcher.stop(); // the restarted daemon has not answered yet
      await Future<void>.delayed(const Duration(milliseconds: 600));

      expect(h.started, hasLength(2));
      expect(h.killed, [h.processes.last]);
      expect(events, isEmpty);
    },
  );

  test(
    'ensureRunning() while a restart is starting stops it and starts over',
    () async {
      final h = Harness();
      final launcher = h.launcher();
      await launcher.ensureRunning();
      final events = <DaemonException?>[];
      launcher.events.listen(events.add);

      h.crash();
      while (h.started.length < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final restarting = h.processes.last;
      await launcher
          .ensureRunning(); // the restarted daemon has not answered yet
      await Future<void>.delayed(const Duration(milliseconds: 600));

      expect(h.started, hasLength(3));
      expect(h.killed, [restarting]); // no daemon left untracked
      final env = h.started.last[2] as Map<String, String>;
      expect(launcher.token, env['MEDIAD_LOCAL_TOKEN']);
      expect(events, isEmpty);
      await launcher.stop();
    },
  );

  test(
    'a restart answered by an older daemon that refuses the new token fails',
    () async {
      final h = Harness();
      final launcher = h.launcher(maxRestarts: 2);
      await launcher.ensureRunning();
      final stopped = launcher.events.first;

      // Our process dies, but a child left behind keeps the port with the old token.
      h.sourcesStatus = 401;
      h.processes.last.die(1);

      final error = await stopped.timeout(const Duration(seconds: 5));
      expect(error?.message, contains('holds port 8000'));
      expect(h.started, hasLength(3));
      expect(h.killed, h.processes.skip(1)); // each new process is stopped
    },
  );

  test(
    'a daemon it did not start is not restarted: its stop is reported',
    () async {
      final h = Harness()..up = true;
      final launcher = h.launcher(
        watchInterval: const Duration(milliseconds: 20),
      );
      await launcher.ensureRunning();
      final stopped = launcher.events.first;

      h.up = false;

      final error = await stopped.timeout(const Duration(seconds: 5));
      expect(error?.message, contains('did not start it'));
      expect(h.started, isEmpty);
      await launcher.stop();
    },
  );

  test('a reused daemon is reported as stopped after three missed checks in a row, not before', () async {
    final h = Harness()..up = true;
    final launcher = h.launcher(
      watchInterval: const Duration(milliseconds: 20),
    );
    await launcher.ensureRunning();
    final events = <DaemonException?>[];
    launcher.events.listen(events.add);

    // A connection the daemon closed under a check, twice in a row: not a stop.
    h.droppedChecks = 2;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(h.droppedChecks, 0); // every dropped check was made
    expect(events, isEmpty);

    // The count starts again after a good answer: two drops again are not a stop either.
    h.droppedChecks = 2;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(events, isEmpty);

    h.droppedChecks = 3;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(events.single?.message, contains('did not start it'));
    await launcher.stop();
  });

  group('resolveCommand', () {
    test('uses the configured command line as is', () {
      expect(DaemonLauncher.resolveCommand('  C:\\apps\\mediad.exe  --x '), [
        'C:\\apps\\mediad.exe',
        '--x',
      ]);
    });

    test('prefers the mediad executable next to the app', () {
      final dir = Directory.systemTemp.createTempSync('app');
      addTearDown(() => dir.deleteSync(recursive: true));
      final exe = File(
        '${dir.path}${Platform.pathSeparator}${Platform.isWindows ? 'mediad.exe' : 'mediad'}',
      )..writeAsStringSync('');

      expect(DaemonLauncher.resolveCommand(null, appDir: dir.path), [exe.path]);
      expect(DaemonLauncher.resolveCommand('', appDir: dir.path), [exe.path]);
    });

    test('is not split when the folder of the app holds a space', () {
      final dir = Directory.systemTemp.createTempSync('DVL app ');
      addTearDown(() => dir.deleteSync(recursive: true));
      final exe = File(
        '${dir.path}${Platform.pathSeparator}${Platform.isWindows ? 'mediad.exe' : 'mediad'}',
      )..writeAsStringSync('');

      expect(DaemonLauncher.resolveCommand(null, appDir: dir.path), [exe.path]);
    });

    test('falls back to the daemon sources through uv', () {
      final dir = Directory.systemTemp.createTempSync('app');
      addTearDown(() => dir.deleteSync(recursive: true));

      expect(DaemonLauncher.resolveCommand(null, appDir: dir.path).take(2), [
        'uv',
        'run',
      ]);
    });
  });

  test(
    'a daemon started from the sources keeps the loopback default',
    () async {
      final dir = Directory.systemTemp.createTempSync('app'); // no mediad in it
      addTearDown(() => dir.deleteSync(recursive: true));
      final h = Harness();
      final launcher = h.launcher(appDir: dir.path);

      await launcher.ensureRunning();
      await launcher.stop();

      expect(h.started.single[0], 'uv');
      final env = h.started.single[2] as Map<String, String>;
      expect(env.containsKey('MEDIAD_HOST'), isFalse);
    },
  );

  group('the bundled daemon', () {
    late Directory dir;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('app');
      File(
        '${dir.path}${Platform.pathSeparator}${Platform.isWindows ? 'mediad.exe' : 'mediad'}',
      ).writeAsStringSync('');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('listens on every interface, so that the phone reaches it', () async {
      final h = Harness();
      final launcher = h.launcher(appDir: dir.path);

      await launcher.ensureRunning();
      await launcher.stop();

      final env = h.started.single[2] as Map<String, String>;
      expect(env['MEDIAD_HOST'], '0.0.0.0');
    });

    test('keeps the MEDIAD_HOST of the environment', () async {
      final h = Harness();
      final launcher = h.launcher(
        appDir: dir.path,
        environment: {'MEDIAD_HOST': '127.0.0.1'},
      );

      await launcher.ensureRunning();
      await launcher.stop();

      final env = h.started.single[2] as Map<String, String>;
      expect(env.containsKey('MEDIAD_HOST'), isFalse); // inherited as it is
    });
  });
}
