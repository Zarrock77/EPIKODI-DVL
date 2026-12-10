import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../connection/app_error.dart';
import '../connection/daemon_session.dart';
import '../theme/dvl_theme.dart';
import '../widgets/alert_box.dart';
import '../widgets/dvl_button.dart';
import 'latency_stats.dart';

/// Shows the developer tools (this benchmark) in Settings:
/// `flutter run --dart-define=DVL_DEV_TOOLS=true`. Off in a normal build.
const devToolsEnabled = bool.fromEnvironment('DVL_DEV_TOOLS');

/// Measures, on the phone clock only, the time between sending pause/resume and
/// seeing the player report the new state through `GET /player` (ADR 0002: 200 ms).
class LatencyScreen extends StatefulWidget {
  const LatencyScreen({
    super.key,
    required this.session,
    this.runs = 50,
    this.runTimeout = const Duration(seconds: 2),
  });

  final DaemonSession session;
  final int runs;
  final Duration runTimeout;

  @override
  State<LatencyScreen> createState() => _LatencyScreenState();
}

class _LatencyScreenState extends State<LatencyScreen> {
  // shortcut: polling adds up to one interval and one GET round trip (upper bound), use a
  // player-side timestamp if the figure must be split between network, daemon and player.
  static const _pollInterval = Duration(milliseconds: 10);

  bool _running = false;
  int _done = 0;
  int _failures = 0;
  final _samples = <Duration>[];
  ({String title, String message})? _error;

  Future<void> _start() async {
    setState(() {
      _running = true;
      _done = 0;
      _failures = 0;
      _samples.clear();
      _error = null;
    });
    try {
      for (var i = 0; i < widget.runs && mounted; i++) {
        await _run();
        if (mounted) setState(() => _done = i + 1);
      }
    } on AppError catch (error) {
      if (mounted) {
        setState(() => _error = (title: error.title, message: error.message));
      }
    } on _NothingPlaying {
      if (mounted) {
        setState(
          () => _error = (
            title: 'Nothing playing',
            message:
                'DVL is open on the TV but plays nothing: start a video, '
                'then try again.',
          ),
        );
      }
    }
    if (mounted) setState(() => _running = false);
  }

  /// Whether the player plays; [AppErrorKind.playerNotConnected] when there is none,
  /// [_NothingPlaying] when it is connected with nothing open.
  Future<bool> _isPlaying() async {
    final status = await widget.session.call(
      (rest) => rest.player.playerStatus(),
    );
    final state = status.state;
    if (!status.connected) {
      throw const AppError(AppErrorKind.playerNotConnected);
    }
    if (state == null) throw const _NothingPlaying();
    return state.playing;
  }

  /// One run: flips the player state and times how long the flip takes to show.
  Future<void> _run() async {
    // The state is read again each run, so a timed-out run cannot desynchronise the next.
    final target = !await _isPlaying();
    final clock = Stopwatch()..start();
    try {
      await widget.session.call(
        (rest) => target ? rest.player.resume() : rest.player.pause(),
      );
      do {
        if (await _isPlaying() == target) {
          _samples.add(clock.elapsed);
          return;
        }
        await Future<void>.delayed(_pollInterval);
      } while (clock.elapsed < widget.runTimeout);
      _failures++;
    } on AppError catch (error) {
      // Only a transient network failure costs one run; the rest ends the benchmark.
      if (error.kind != AppErrorKind.unreachable) rethrow;
      _failures++;
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(
      ClipboardData(text: latencyReport(_samples, _failures)),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Results copied.')));
  }

  @override
  Widget build(BuildContext context) {
    final stats = LatencyStats.of(_samples);
    return Scaffold(
      appBar: AppBar(title: const Text('Latency benchmark')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(DvlSizes.sideMargin),
          children: [
            const Text(
              'Alternates pause and resume on the player and times how long it '
              'takes to report the new state. An upper bound: it includes the '
              'polling interval and one status request.',
            ),
            const SizedBox(height: 16),
            DvlButton.primary(
              label: _running ? 'Running' : 'Start',
              onPressed: _running ? null : _start,
            ),
            const SizedBox(height: 16),
            if (_running || _done > 0)
              Semantics(
                liveRegion: true,
                child: Text(
                  _running
                      ? 'Run $_done of ${widget.runs}'
                      : 'Finished: $_done of ${widget.runs} runs',
                ),
              ),
            if (_error case final error?)
              AlertBox(title: error.title, message: error.message),
            if (!_running && _done > 0) ..._results(stats),
          ],
        ),
      ),
    );
  }

  List<Widget> _results(LatencyStats? stats) {
    final ok = stats != null && stats.p95 <= latencyTarget && _failures == 0;
    final target = latencyTarget.inMilliseconds;
    String ms(Duration d) =>
        '${(d.inMicroseconds / 1000).toStringAsFixed(1)} ms';
    return [
      Semantics(
        liveRegion: true,
        child: Text(
          ok
              ? 'Within the $target ms target'
              : 'Above the $target ms target (p95 over it, or failures)',
          style: DvlTheme.of(context).text.cardTitle,
        ),
      ),
      if (stats != null) ...[
        Text('Median ${ms(stats.median)}'),
        Text('95th percentile ${ms(stats.p95)}'),
        Text('Min ${ms(stats.min)}, max ${ms(stats.max)}'),
      ],
      Text('Failures $_failures'),
      const SizedBox(height: 16),
      DvlButton.secondary(label: 'Copy results', onPressed: _copy),
    ];
  }
}

/// The player is connected but has no media open: nothing to pause or resume.
class _NothingPlaying implements Exception {
  const _NothingPlaying();
}
