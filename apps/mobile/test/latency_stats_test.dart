import 'package:flutter_test/flutter_test.dart';
import 'package:salon_mobile/dev/latency_stats.dart';

List<Duration> _ms(Iterable<int> values) => [
  for (final v in values) Duration(milliseconds: v),
];

void main() {
  test('no sample gives no stats', () {
    expect(LatencyStats.of([]), isNull);
  });

  test('odd count: the median is the middle value', () {
    final stats = LatencyStats.of(_ms([30, 10, 20]))!;
    expect(stats.median, const Duration(milliseconds: 20));
    expect(stats.min, const Duration(milliseconds: 10));
    expect(stats.max, const Duration(milliseconds: 30));
  });

  test('even count: the median is the mean of the two middle values', () {
    expect(
      LatencyStats.of(_ms([40, 10, 30, 20]))!.median,
      const Duration(milliseconds: 25),
    );
  });

  test('p95 is the nearest rank', () {
    // 1..100: rank ceil(0.95 * 100) = 95.
    expect(
      LatencyStats.of(_ms(List.generate(100, (i) => i + 1)))!.p95,
      const Duration(milliseconds: 95),
    );
    // 20 samples: rank 19; 1 sample: rank 1.
    expect(
      LatencyStats.of(_ms(List.generate(20, (i) => i + 1)))!.p95,
      const Duration(milliseconds: 19),
    );
    expect(LatencyStats.of(_ms([7]))!.p95, const Duration(milliseconds: 7));
  });

  test('the report lists every sample and the failures', () {
    final report = latencyReport(_ms([10, 30]), 1);
    expect(report, contains('Runs: 3, failures: 1'));
    expect(report, contains('Median: 20.0 ms'));
    expect(report, contains('Samples (ms): 10.0, 30.0'));
  });
}
