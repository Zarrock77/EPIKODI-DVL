import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'daemon_page.dart' show minTarget;
import 'discovery.dart';
import 'latency_stats.dart';
import 'pairing_client.dart';
import 'token_store.dart';

/// Measures, on the phone clock only, the time between sending pause/resume and
/// seeing the player report the new state through `GET /player` (ADR 0002: 200 ms).
class LatencyPage extends StatefulWidget {
  const LatencyPage({
    super.key,
    required this.daemon,
    required this.client,
    required this.store,
    this.runs = 50,
    this.runTimeout = const Duration(seconds: 2),
  });

  final DaemonEndpoint daemon;
  final PairingClient client;
  final TokenStore store;
  final int runs;
  final Duration runTimeout;

  @override
  State<LatencyPage> createState() => _LatencyPageState();
}

class _LatencyPageState extends State<LatencyPage> {
  // shortcut: polling adds up to one interval and one GET round trip (upper bound), use a
  // player-side timestamp if the figure must be split between network, daemon and player.
  static const _pollInterval = Duration(milliseconds: 10);

  bool _running = false;
  int _done = 0;
  int _failures = 0;
  final _samples = <Duration>[];
  String? _error;

  Future<void> _start() async {
    setState(() {
      _running = true;
      _done = 0;
      _failures = 0;
      _samples.clear();
      _error = null;
    });
    try {
      final token = await widget.store.read(widget.daemon);
      if (token == null) throw PairingException(PairingFailure.tokenRejected);
      for (var i = 0; i < widget.runs && mounted; i++) {
        await _run(token);
        if (mounted) setState(() => _done = i + 1);
      }
    } on PairingException catch (error) {
      if (mounted) setState(() => _error = _message(error.failure));
    }
    if (mounted) setState(() => _running = false);
  }

  /// One run: flips the player state and times how long the flip takes to show.
  Future<void> _run(String token) async {
    final client = widget.client;
    final daemon = widget.daemon;
    // The state is read again each run, so a timed-out run cannot desynchronise the next.
    final current = await client.isPlaying(daemon, token);
    if (current == null) throw PairingException(PairingFailure.noPlayer);
    final target = !current;
    final clock = Stopwatch()..start();
    try {
      await client.setPlaying(daemon, token, target);
      do {
        if (await client.isPlaying(daemon, token) == target) {
          _samples.add(clock.elapsed);
          return;
        }
        await Future<void>.delayed(_pollInterval);
      } while (clock.elapsed < widget.runTimeout);
      _failures++;
    } on PairingException catch (error) {
      // Only a transient network failure costs one run; the rest ends the benchmark.
      if (error.failure != PairingFailure.unavailable) rethrow;
      _failures++;
    }
  }

  static String _message(PairingFailure failure) => switch (failure) {
    PairingFailure.noPlayer =>
      'No player is connected, or nothing is playing: start a video in the '
          'desktop app, then try again.',
    PairingFailure.tokenRejected =>
      'This phone is not paired with this media center: pair it first.',
    _ => 'The media center is unreachable or answered something unexpected.',
  };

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
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Alternates pause and resume on the player and times how long it '
              'takes to report the new state. An upper bound: it includes the '
              'polling interval and one status request.',
            ),
            const SizedBox(height: 16),
            _button(_running ? 'Running' : 'Start', _running ? null : _start),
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
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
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
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      if (stats != null) ...[
        Text('Median ${ms(stats.median)}'),
        Text('95th percentile ${ms(stats.p95)}'),
        Text('Min ${ms(stats.min)}, max ${ms(stats.max)}'),
      ],
      Text('Failures $_failures'),
      const SizedBox(height: 16),
      _button('Copy results', _copy),
    ];
  }

  Widget _button(String label, VoidCallback? onPressed) => FilledButton(
    style: FilledButton.styleFrom(
      minimumSize: const Size(minTarget, minTarget),
    ),
    onPressed: onPressed,
    child: Text(label),
  );
}
