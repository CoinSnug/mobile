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
      expect(rates.hasAdjustedRates, isFalse);
    },
  );
  test(
    'Ties after rounding use the smallest possible step around Standard',
    () {
      for (final (slow, standard, fast, expected) in [
        (.5, .85, 1, [1, 2, 3]),
        (1, 1, 2, [1, 2, 3]),
        (1, 1, 9, [1, 2, 9]),
        (2, 2, 2, [1, 2, 3]),
        (4.1, 4.2, 4.8, [4, 5, 6]),
        (8, 8, 21, [7, 8, 21]),
        (3, 8, 8, [3, 8, 9]),
        (1, 1000, 1000, [1, 999, 1000]),
        (999, 1000, 1000, [998, 999, 1000]),
      ]) {
        final rates = NetworkFees.fromJson({
          '6': slow,
          '3': standard,
          '1': fast,
        });
        expect(FeeSpeed.values.map((s) => rates[s]), expected);
        expect(rates.hasAdjustedRates, isTrue);
      }
    },
  );
  test(
    'Every equal integer quote yields three ordered rates inside the signing bounds',
    () {
      for (var n = 1; n <= 1000; n++) {
        final f = NetworkFees.fromJson({'1': n, '3': n, '6': n});
        expect(f.slow, inInclusiveRange(1, 998));
        expect(f.standard, n.clamp(2, 999));
        expect(f.slow, f.standard - 1);
        expect(f.fast, f.standard + 1);
      }
    },
  );
  test('Separating a pair never fills an absent or invalid target', () {
    final floor = NetworkFees.fromJson({'6': 1, '3': 1});
    expect(floor.hasAdjustedRates, isTrue);
    expect([floor.slow, floor.standard, floor.fast], [1, 2, null]);
    final cap = NetworkFees.fromJson({'6': 'x', '3': 1000, '1': 1000});
    expect([cap.slow, cap.standard, cap.fast], [null, 999, 1000]);
    for (final n in [1, 1000]) {
      final standard = NetworkFees.fromJson({'3': n});
      expect(standard.hasAdjustedRates, isFalse);
      expect(
        [standard.slow, standard.standard, standard.fast],
        [null, n, null],
      );
    }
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
    expect(high.hasAdjustedRates, isFalse);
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
