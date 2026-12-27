import 'package:flutter_test/flutter_test.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/wallet.dart';

import 'wallet_test.dart' show a, b;

Coin coin(int n, int value) => (
  txid: n.toRadixString(16).padLeft(64, '0'),
  vout: 0,
  sats: value,
  script: BitcoinAddress.parse(a)!.scriptHex,
);
void main() {
  test('BTC values round trip exactly with no float rounding', () {
    for (final v in [
      0,
      1,
      12,
      546,
      5000,
      99999999,
      100000000,
      123456789,
      2100000000000000,
    ]) {
      expect(parseBtc(btcInput(v)), v);
    }
    expect(parseBtc('.00000001'), 1);
    expect(parseBtc('0,002'), 200000);
    for (final v in [
      '',
      '',
      '.',
      '-1',
      ' 2',
      '1e-8',
      'NaN',
      '1.000000001',
      '21000000.00000001',
      '12,123.11',
      '1\n',
    ]) {
      expect(parseBtc(v), isNull);
    }
  });
  test('Max includes exact fee and rejects one satoshi over', () {
    for (final dest in [
      b,
      '1BoatSLRHtKNngkdXEeobR76b53LETtpyT',
      '3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy',
    ]) {
      final coins = [coin(1, 100000), coin(2, 20000)];
      final p = Plan.maximum(a, coins, dest, 2);
      expect(p.change, 0);
      expect(
        p.fee,
        2 *
            (11 +
                69 * 2 +
                9 +
                BitcoinAddress.parse(dest)!.scriptHex.length ~/ 2),
      );
      expect(p.amount + p.fee, 120000);
      expect(
        () => Plan.make(a, coins, dest, p.amount + 1, 2),
        throwsFormatException,
      );
    }
  });
  test('Max omits uneconomic inputs and respects the 64 input limit', () {
    final p = Plan.maximum(a, [coin(2, 80), coin(1, 100000)], b, 2);
    expect(p.coins.length, 1);
    expect(p.amount, 99778);
    expect(
      Plan.maximum(
        a,
        List.generate(65, (i) => coin(i + 1, 10000)),
        b,
        1,
      ).coins.length,
      64,
    );
  });
  test('Max respects dust, fee cap, own address and missing funds', () {
    for (final coins in [
      <Coin>[],
      [coin(1, 1)],
      [coin(1, 767)],
    ]) {
      expect(() => Plan.maximum(a, coins, b, 2), throwsFormatException);
    }
    expect(Plan.maximum(a, [coin(1, 768)], b, 2).amount, 546);
    expect(
      () => Plan.maximum(a, [coin(1, 10000000)], b, 1000),
      throwsFormatException,
    );
    expect(
      () => Plan.maximum(a, [coin(1, 100000)], a, 1),
      throwsFormatException,
    );
  });
}
