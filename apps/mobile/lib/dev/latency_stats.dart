/// ADR 0002 target for a command sent from the phone to the player reacting.
const latencyTarget = Duration(milliseconds: 200);

/// Summary of the successful runs of a latency benchmark.
class LatencyStats {
  const LatencyStats._(this.median, this.p95, this.min, this.max);

  final Duration median;

  /// Nearest-rank 95th percentile.
  final Duration p95;
  final Duration min;
  final Duration max;

  /// Null when there is no sample.
  static LatencyStats? of(List<Duration> samples) {
    if (samples.isEmpty) return null;
    final sorted = [...samples]..sort();
    final n = sorted.length;
    final middle = n ~/ 2;
    return LatencyStats._(
      n.isOdd ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) ~/ 2,
      sorted[(0.95 * n).ceil() - 1],
      sorted.first,
      sorted.last,
    );
  }
}

String _ms(Duration d) => (d.inMicroseconds / 1000).toStringAsFixed(1);

/// Plain-text block to paste in the report.
String latencyReport(List<Duration> samples, int failures) {
  final stats = LatencyStats.of(samples);
  return [
    'Phone -> daemon -> player latency (target ${latencyTarget.inMilliseconds} ms)',
    'Runs: ${samples.length + failures}, failures: $failures',
    if (stats != null) ...[
      'Median: ${_ms(stats.median)} ms',
      'p95 (nearest rank): ${_ms(stats.p95)} ms',
      'Min: ${_ms(stats.min)} ms',
      'Max: ${_ms(stats.max)} ms',
    ],
    'Samples (ms): ${samples.map(_ms).join(', ')}',
  ].join('\n');
}
