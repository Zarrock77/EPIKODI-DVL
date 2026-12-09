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
/// shortcut: only a daemon on this machine is started (a loopback [baseUrl]); [command]
/// (`MEDIAD_COMMAND`) is split on spaces, so a path with spaces in it needs a wrapper script. The
/// default command, the executable next to the app, is never split and works from such a folder.
class DaemonLauncher {
  DaemonLauncher(
    this.baseUrl, {
    this.command,
    this.appDir,
    this.startupTimeout = const Duration(seconds: 30),
    this.maxRestarts = 3,
    this.restartDelay = const Duration(seconds: 1),
    this.watchInterval = const Duration(seconds: 2),
    this.missedChecks = 3,
    this.stableAfter = const Duration(minutes: 1),
    Map<String, String>? environment,
    http.Client? client,
    ProcessStarter? start,
    Future<void> Function(Process)? kill,
  }) : _environment = environment ?? Platform.environment,
       _http = client ?? http.Client(),
       _start = start ?? _startProcess,
       _kill = kill ?? stopProcess;

  final String baseUrl;

  /// Whole command line that runs the daemon (`MEDIAD_COMMAND`); null for the default one.
  final String? command;

  /// Folder searched for the bundled `mediad`; null for the folder of the running executable.
  final String? appDir;
  final Duration startupTimeout;

  /// Restarts in a row after a crash before giving up; a daemon that ran [stableAfter] starts a new
  /// series.
  final int maxRestarts;
  final Duration restartDelay;
  final Duration stableAfter;

  /// How often a reused daemon (not ours, so not watched as a process) is checked. Shorter than the
  /// keep-alive timeout of uvicorn (5 s): the connection of the checks never stays idle long enough
  /// for the daemon to close it just as a check reuses it.
  final Duration watchInterval;

  /// The checks in a row a reused daemon must miss before it counts as stopped: one slow or dropped
  /// answer is not a stop.
  final int missedChecks;
  final Map<String, String> _environment;
  final http.Client _http;
  final ProcessStarter _start;
  final Future<void> Function(Process) _kill;
  Process? _process;
  String? _token;
  final _events = StreamController<DaemonException?>.broadcast();
  int _restarts = 0;
  // Monotonic: a change of the system clock does not reset or extend a series of restarts.
  final _uptime = Stopwatch();
  Timer? _watch;
  // Bumped by stop() (also run by ensureRunning()): a start or a restart begun before is abandoned.
  int _generation = 0;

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

  /// False when the daemon answers 401 to [token] on an authenticated route; any other answer, or
  /// none, is accepted (the screens say when it cannot be reached).
  Future<bool> _acceptsToken() async {
    try {
      final response = await _http
          .get(
            Uri.parse('$baseUrl/sources'),
            headers: {if (_token != null) 'Authorization': 'Bearer $_token'},
          )
          .timeout(const Duration(seconds: 5));
      return response.statusCode != 401;
    } on Exception {
      return true;
    }
  }

  /// Returns once the daemon answers. Throws [DaemonException], with a message for the user, if it
  /// cannot be started or refuses our token. It starts over: a daemon this launcher started, or a
  /// restart under way, is stopped first.
  Future<void> ensureRunning() async {
    await stop();
    _restarts = 0;
    _token = _environment['MEDIAD_LOCAL_TOKEN'];
    if (await _healthy()) {
      if (!await _acceptsToken()) {
        throw DaemonException(
          'A daemon is already running at $baseUrl and refuses the local token of this app. '
          'Stop that daemon so that this app starts its own, or set MEDIAD_LOCAL_TOKEN to its '
          'token, then choose Retry.',
        );
      }
      _watchReused();
      return;
    }
    const loopback = ['127.0.0.1', 'localhost', '::1', '[::1]'];
    if (!loopback.contains(Uri.parse(baseUrl).host)) {
      return; // a remote daemon is not ours to start
    }
    await _startOwn();
  }

  /// Not ours: it is not restarted, the user is told that it stopped, once it missed [missedChecks]
  /// checks in a row (about 6 s with the defaults).
  void _watchReused() {
    var missed = 0;
    _watch = Timer.periodic(watchInterval, (timer) async {
      final healthy = await _healthy();
      if (!timer.isActive) return;
      missed = healthy ? 0 : missed + 1;
      if (missed < missedChecks) return;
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
    final generation = _generation;
    _process = null;
    if (_uptime.elapsed > stableAfter) _restarts = 0;
    DaemonException? last;
    while (_restarts < maxRestarts) {
      _restarts++;
      await Future<void>.delayed(restartDelay);
      if (generation != _generation) return; // stop() while waiting
      try {
        await _startOwn();
        _events.add(null);
        return;
      } on DaemonException catch (e) {
        if (generation != _generation) return;
        last = e;
      }
    }
    _events.add(
      last == null
          ? DaemonException(
              'The daemon keeps stopping right after it is started again, so this app no longer '
              'restarts it. Choose Retry to start it again.',
            )
          : DaemonException(
              'The daemon stopped and could not be started again. ${last.message}',
            ),
    );
  }

  /// Throws [DaemonException] when the daemon cannot start, or when stop() ran meanwhile.
  Future<void> _startOwn() async {
    final generation = _generation;
    final uri = Uri.parse(baseUrl);
    final cmd = resolveCommand(command, appDir: appDir);
    // An installed DVL serves the phone: its bundled daemon listens on every interface unless
    // MEDIAD_HOST says otherwise (ADR 0007). The sources through uv keep the loopback default.
    final bundled = (command ?? '').trim().isEmpty && cmd.first != 'uv';
    final token = generateToken();
    final Process process;
    try {
      process = await _start(cmd.first, cmd.sublist(1), {
        'MEDIAD_PORT': '${uri.port}',
        'MEDIAD_LOCAL_TOKEN': token,
        'MEDIAD_EXIT_WITH_PARENT':
            '1', // the daemon quits when our stdin pipe closes, crash included
        if (bundled && !_environment.containsKey('MEDIAD_HOST'))
          'MEDIAD_HOST': '0.0.0.0',
      });
    } on ProcessException catch (e) {
      throw DaemonException(
        'The daemon program cannot be found or run (${cmd.first}): ${e.message}. '
        'Put mediad next to this app or set MEDIAD_COMMAND, then choose Retry.',
      );
    }
    // Forwarded to our console without the token; the last error line explains an early exit.
    Stream<String> lines(Stream<List<int>> output) => output
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .map((line) => line.replaceAll(token, '<token>'));
    lines(process.stdout).listen(stdout.writeln);
    String? lastLine;
    final stderrDone = lines(process.stderr).map((line) {
      stderr.writeln(line);
      if (line.trim().isNotEmpty) lastLine = line.trim();
    }).drain<void>();
    if (generation != _generation) {
      await _kill(process); // stop() ran while the process was being started
      throw DaemonException('The daemon was stopped while it was starting.');
    }
    _process = process;
    _token = token;
    int? exitCode;
    unawaited(process.exitCode.then((code) => exitCode = code));

    final deadline = DateTime.now().add(startupTimeout);
    while (DateTime.now().isBefore(deadline)) {
      final code = exitCode;
      if (code != null) {
        _process = null;
        await stderrDone.timeout(const Duration(seconds: 1), onTimeout: () {});
        throw _exitError(code, lastLine);
      }
      if (await _healthy()) {
        // /health is open: an older daemon that still holds the port answers it too.
        if (!await _acceptsToken()) {
          await _forget(process);
          throw DaemonException(
            'Another daemon holds port ${uri.port} and refuses the token of the daemon this app '
            'started. Stop that process (for example a python.exe left over by a crash), then '
            'choose Retry.',
          );
        }
        if (generation != _generation) {
          await _forget(process);
          throw DaemonException(
            'The daemon was stopped while it was starting.',
          );
        }
        _uptime
          ..reset()
          ..start();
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
    await _forget(process);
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

  /// Stops [process] if it is still the current one. Forgotten first, so its exit is not a crash.
  Future<void> _forget(Process process) async {
    if (!identical(_process, process)) return;
    _process = null;
    await _kill(process);
  }

  /// Stops the daemon if this launcher started it, and abandons a start or a restart under way.
  Future<void> stop() async {
    _generation++;
    _watch?.cancel();
    final process = _process;
    if (process != null) await _forget(process);
  }
}

/// stdin stays an open pipe (never written): its end of file tells the daemon that we are gone, or
/// that [stopProcess] asks it to stop.
/// stdout and stderr are read by [DaemonLauncher], which forwards them without the token.
// shortcut: a hot restart keeps this process and the pipe, so the restarted app loses the token of a
// daemon that keeps running (401); stop the app instead, until the token survives a restart.
Future<Process> _startProcess(
  String executable,
  List<String> arguments,
  Map<String, String> environment,
) async {
  return Process.start(executable, arguments, environment: environment);
}

/// Stops [process] cleanly first: closing its stdin makes the daemon quit by itself
/// (`MEDIAD_EXIT_WITH_PARENT`), which runs its shutdown, so its mDNS goodbye tells the phones at once
/// that it is gone; a kill would leave it in their lists until the record expires. A process still
/// running after [grace] is killed with [force].
Future<void> stopProcess(
  Process process, {
  Duration grace = const Duration(seconds: 3),
  Future<void> Function(Process) force = _killTree,
}) async {
  final exited = process.exitCode.then((_) => true);
  try {
    await process.stdin.close();
  } on Object {
    // The pipe is already broken: the process is gone or going, its exit code tells.
  }
  if (!await exited.timeout(grace, onTimeout: () => false)) {
    await force(process);
  }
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
