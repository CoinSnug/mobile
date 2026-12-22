import 'package:coinsnug_btc/bitcoin_probe.dart' show ProbeFailure;
import 'package:coinsnug_btc/network_fees.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'One response maps exactly three confirmation targets, rounding once',
    () {
      final rates = NetworkFees.fromJson({
        '1': 8.07,
        '2': 7,
        '3': 4,
        '5': 3,
        '6': 1.01,
        '144': 1,
      });
      expect(FeeSpeed.values.map((s) => s.label), ['Slow', 'Standard', 'Fast']);
      expect(FeeSpeed.values.map((s) => s.blocks), [6, 3, 1]);
      expect(FeeSpeed.values.map((s) => rates[s]), [2, 4, 9]);
    },
  );
  test('Near-zero and equal market quotes do not trigger markups', () {
    final rates = NetworkFees.fromJson({'1': 1, '3': .85, '6': .5});
    expect(FeeSpeed.values.map((s) => rates[s]), [1, 1, 1]);
    expect(NetworkFees.fromJson({'1': 1000, '3': 1000, '6': 1}).fast, 1000);
  });
  test('Missing or invalid baseline never yields a fee table', () {
    for (final data in [
      false,
      null,
      [],
      42,
      '{}',
      {'1': 1, '6': 1},
    ]) {
      expect(() => NetworkFees.fromJson(data), throwsA(ProbeFailure.invalid));
    }
  });
  test('Out of range, malformed or nonfinite quotes cannot set a rate', () {
    for (final bad in [
      null,
      0,
      -1,
      1000.001,
      double.nan,
      double.negativeInfinity,
      double.infinity,
      true,
      '7',
      {},
      [],
    ]) {
      expect(
        () => NetworkFees.fromJson({'1': 5, '3': bad, '6': 1}),
        throwsA(ProbeFailure.invalid),
      );
      final partial = NetworkFees.fromJson({'1': bad, '3': 3, '6': bad});
      expect(partial.standard, 3);
      expect(partial.slow, isNull);
      expect(partial.fast, isNull);
    }
  });
  test('An absent or inverted target never silently borrows another quote', () {
    final high = NetworkFees.fromJson({'1': 7, '3': 3, '6': 4});
    expect(high.fast, 7);
    expect(high.slow, isNull);
    final low = NetworkFees.fromJson({'1': 2, '3': 3, '6': 1});
    expect(low.fast, isNull);
    expect(low.slow, 1);
    final standard = NetworkFees.fromJson({'3': 3});
    expect(standard.slow, isNull);
    expect(standard.fast, isNull);
  });
}
