import 'dart:async';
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
///
/// shortcut: only a daemon on this machine is started (a loopback [baseUrl]); [command] is split on
/// spaces, so a path with spaces needs a wrapper script. Replace by a real installer layout later.
class DaemonLauncher {
  DaemonLauncher(
    this.baseUrl, {
    this.command,
    this.startupTimeout = const Duration(seconds: 30),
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
  final Map<String, String> _environment;
  final http.Client _http;
  final ProcessStarter _start;
  final Future<void> Function(Process) _kill;
  Process? _process;
  String? _token;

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

  /// Returns once the daemon answers. Throws [DaemonException] if it cannot be started.
  Future<void> ensureRunning() async {
    _token = _environment['MEDIAD_LOCAL_TOKEN'];
    if (await _healthy()) return;
    final uri = Uri.parse(baseUrl);
    const loopback = ['127.0.0.1', 'localhost', '::1', '[::1]'];
    if (!loopback.contains(uri.host)) {
      return; // a remote daemon is not ours to start
    }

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
        'Cannot start the daemon (${cmd.join(' ')}): ${e.message}',
      );
    }
    _process = process;
    _token = token;
    var exited = false;
    unawaited(process.exitCode.then((_) => exited = true));

    final deadline = DateTime.now().add(startupTimeout);
    while (DateTime.now().isBefore(deadline)) {
      if (exited) {
        _process = null;
        throw DaemonException(
          'The daemon stopped right after it was started (${cmd.join(' ')}).',
        );
      }
      if (await _healthy()) return;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    await stop();
    throw DaemonException(
      'The daemon did not answer within ${startupTimeout.inSeconds} s.',
    );
  }

  /// Stops the daemon if this launcher started it.
  Future<void> stop() async {
    final process = _process;
    _process = null;
    if (process != null) await _kill(process);
  }
}

/// stdin stays an open pipe (never written): its end of file tells the daemon that we are gone.
/// stdout and stderr are forwarded to our console, as `inheritStdio` did.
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
  process.stderr.listen(stderr.add);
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
