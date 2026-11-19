import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'daemon_client.dart';

typedef ProcessStarter = Future<Process> Function(
  String executable,
  List<String> arguments,
  Map<String, String> environment,
);

/// Starts the daemon as a child process when nothing answers at [baseUrl], and stops it only if
/// this launcher started it (ADR 0002, rule 5). A daemon that is already running is reused.
/// The daemon it started is started again after a crash; what happens then is on [events].
///
/// shortcut: only a daemon on this machine is started (a loopback [baseUrl]); [command] is split on
/// spaces, so a path with spaces needs a wrapper script. Replace by a real installer layout later.
class DaemonLauncher {
  DaemonLauncher(
    this.baseUrl, {
    this.command,
    this.startupTimeout = const Duration(seconds: 30),
    this.maxRestarts = 3,
    this.restartDelay = const Duration(seconds: 1),
    this.watchInterval = const Duration(seconds: 5),
    Map<String, String>? environment,
    http.Client? client,
    ProcessStarter? start,
    Future<void> Function(Process)? kill,
  }) : _environment = environment ?? Platform.environment,
       _http = client ?? http.Client(),
       _start = start ?? _startProcess,
       _kill = kill ?? _killTree;

  final String baseUrl;

  /// Whole command line that runs the daemon (`MEDIAD_COMMAND`); null for the default one.
  final String? command;
  final Duration startupTimeout;

  /// Restarts in a row after a crash before giving up; a daemon that ran a minute starts a new series.
  final int maxRestarts;
  final Duration restartDelay;

  /// How often a reused daemon (not ours, so not watched as a process) is checked.
  final Duration watchInterval;
  final Map<String, String> _environment;
  final http.Client _http;
  final ProcessStarter _start;
  final Future<void> Function(Process) _kill;
  Process? _process;
  String? _token;
  final _events = StreamController<DaemonException?>.broadcast();
  int _restarts = 0;
  DateTime _startedAt = DateTime.now();
  Timer? _watch;

  /// After [ensureRunning]: null when the daemon crashed and was started again (with a new [token]),
  /// a [DaemonException] when it stopped for good (restarts failed, or a reused daemon stopped).
  Stream<DaemonException?> get events => _events.stream;

  /// The local token to send to the daemon (ADR 0004), valid after [ensureRunning]: the one this
  /// launcher generated for the daemon it started, else `MEDIAD_LOCAL_TOKEN` from our environment
  /// for a daemon that was already running. Null when neither exists: the daemon will answer 401.
  String? get token => _token;

  /// 32 random bytes, hex. Held in memory and given to the daemon through its environment only.
  static String generateToken() {
    final random = Random.secure();
    return [
      for (var i = 0; i < 32; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  /// The command to run: [command] if set, else the `mediad` executable next to the app if it
  /// exists, else the daemon sources through `uv`.
  static List<String> resolveCommand(String? command, {String? appDir}) {
    if (command != null && command.trim().isNotEmpty) {
      return command.trim().split(RegExp(r'\s+'));
    }
    final dir = appDir ?? File(Platform.resolvedExecutable).parent.path;
    final bundled = File(
      '$dir${Platform.pathSeparator}${Platform.isWindows ? 'mediad.exe' : 'mediad'}',
    );
    if (bundled.existsSync()) return [bundled.path];
    // Relative to the working directory: right for `flutter run` from apps/desktop.
    return [
      'uv',
      'run',
      '--directory',
      '../../daemon',
      'python',
      '-m',
      'mediad',
    ];
  }

  Future<bool> _healthy() async {
    try {
      final response = await _http
          .get(Uri.parse('$baseUrl/health'))
          .timeout(const Duration(seconds: 1));
      return response.statusCode == 200;
    } on Exception {
      return false;
    }
  }

  /// A daemon that answers but refuses [token] on an authenticated route cannot be used.
  Future<void> _checkToken() async {
    final http.Response response;
    try {
      response = await _http
          .get(
            Uri.parse('$baseUrl/sources'),
            headers: {if (_token != null) 'Authorization': 'Bearer $_token'},
          )
          .timeout(const Duration(seconds: 5));
    } on Exception {
      return; // the screens will say that it cannot be reached
    }
    if (response.statusCode == 401) {
      throw DaemonException(
        'A daemon is already running at $baseUrl and refuses the local token of this app. '
        'Stop that daemon so that this app starts its own, or set MEDIAD_LOCAL_TOKEN to its token, '
        'then choose Retry.',
      );
    }
  }

  /// Returns once the daemon answers. Throws [DaemonException], with a message for the user, if it
  /// cannot be started or refuses our token.
  Future<void> ensureRunning() async {
    _watch?.cancel();
    _restarts = 0;
    _token = _environment['MEDIAD_LOCAL_TOKEN'];
    if (await _healthy()) {
      await _checkToken();
      _watchReused();
      return;
    }
    const loopback = ['127.0.0.1', 'localhost', '::1', '[::1]'];
    if (!loopback.contains(Uri.parse(baseUrl).host)) {
      return; // a remote daemon is not ours to start
    }
    await _startOwn();
  }

  /// Not ours: it is not restarted, the user is told that it stopped.
  void _watchReused() {
    _watch = Timer.periodic(watchInterval, (timer) async {
      if (await _healthy() || !timer.isActive) return;
      timer.cancel();
      _events.add(
        DaemonException(
          'The daemon that was already running at $baseUrl stopped. This app did not start it, '
          'so it does not restart it: start it again, then choose Retry.',
        ),
      );
    });
  }

  /// Starts the daemon at most [maxRestarts] times in a row after a crash, then gives up.
  Future<void> _restart() async {
    _process = null;
    if (DateTime.now().difference(_startedAt) > const Duration(minutes: 1)) {
      _restarts = 0;
    }
    DaemonException? last;
    while (_restarts < maxRestarts) {
      _restarts++;
      await Future<void>.delayed(restartDelay);
      try {
        await _startOwn();
        _events.add(null);
        return;
      } on DaemonException catch (e) {
        last = e;
      }
    }
    _events.add(
      last == null
          ? DaemonException(
              'The daemon stopped $_restarts times in a row, so this app no longer restarts it. '
              'Choose Retry to start it again.',
            )
          : DaemonException(
              'The daemon stopped and could not be started again. ${last.message}',
            ),
    );
  }

  Future<void> _startOwn() async {
    final uri = Uri.parse(baseUrl);
    final cmd = resolveCommand(command);
    final token = generateToken();
    final Process process;
    try {
      process = await _start(cmd.first, cmd.sublist(1), {
        'MEDIAD_PORT': '${uri.port}',
        'MEDIAD_LOCAL_TOKEN': token,
        'MEDIAD_EXIT_WITH_PARENT':
            '1', // the daemon quits when our stdin pipe closes, crash included
      });
    } on ProcessException catch (e) {
      throw DaemonException(
        'The daemon program cannot be found or run (${cmd.first}): ${e.message}. '
        'Put mediad next to this app or set MEDIAD_COMMAND, then choose Retry.',
      );
    }
    _process = process;
    _token = token;
    int? exitCode;
    unawaited(process.exitCode.then((code) => exitCode = code));
    // Forwarded to our console; the last line explains an early exit.
    String? lastLine;
    final stderrDone = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .map((line) {
          stderr.writeln(line);
          if (line.trim().isNotEmpty) lastLine = line.trim();
        })
        .drain<void>();

    final deadline = DateTime.now().add(startupTimeout);
    while (DateTime.now().isBefore(deadline)) {
      final code = exitCode;
      if (code != null) {
        _process = null;
        await stderrDone.timeout(const Duration(seconds: 1), onTimeout: () {});
        throw _exitError(code, lastLine?.replaceAll(token, '<token>'));
      }
      if (await _healthy()) {
        _startedAt = DateTime.now();
        unawaited(
          process.exitCode.then((_) {
            // stop() forgets the process before killing it: only an exit we did not ask for gets here.
            if (identical(_process, process)) unawaited(_restart());
          }),
        );
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    await stop();
    throw DaemonException(
      'The daemon did not answer within ${startupTimeout.inSeconds} s. '
      'It may still be busy (a large database, a slow disk): choose Retry.',
    );
  }

  /// The message for a daemon that exited before answering, from its exit code
  /// (`daemon/mediad/__main__.py`) and the last line it wrote on its error output.
  static DaemonException _exitError(int code, String? lastLine) {
    final detail = lastLine == null ? '' : ' It said: "$lastLine".';
    return DaemonException(switch (code) {
      2 =>
        'The daemon refused one of its settings and stopped.$detail '
            'Fix that MEDIAD_ setting in the environment of this app, then choose Retry.',
      1 =>
        'The daemon stopped at once (exit code 1, most often a database it cannot open).$detail '
            'Check the database file (MEDIAD_DB) or free it, then choose Retry.',
      _ =>
        'The daemon stopped right after it was started (exit code $code).$detail '
            'Choose Retry to start it again.',
    });
  }

  /// Stops the daemon if this launcher started it.
  Future<void> stop() async {
    _watch?.cancel();
    final process = _process;
    _process = null;
    if (process != null) await _kill(process);
  }
}

/// stdin stays an open pipe (never written): its end of file tells the daemon that we are gone.
/// stdout is forwarded to our console, as `inheritStdio` did; stderr is read by [DaemonLauncher].
// shortcut: a hot restart keeps this process and the pipe, so the restarted app loses the token of a
// daemon that keeps running (401); stop the app instead, until the token survives a restart.
Future<Process> _startProcess(
  String executable,
  List<String> arguments,
  Map<String, String> environment,
) async {
  final process = await Process.start(
    executable,
    arguments,
    environment: environment,
  );
  process.stdout.listen(stdout.add);
  return process;
}

/// On Windows the daemon is a tree (the PyInstaller bootloader or `uv` spawns the real process),
/// and killing the root would leave the daemon running.
Future<void> _killTree(Process process) async {
  if (Platform.isWindows) {
    await Process.run('taskkill', ['/PID', '${process.pid}', '/T', '/F']);
  } else {
    process.kill();
  }
}
