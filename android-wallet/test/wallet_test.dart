import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/qr.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'fixtures112.dart';

const a = 'bc1qslk39wvggqa0vl8nd6jckaz54dw3vk45c5w60m';
const b = 'bc1qp8eaefs2twc9y5fagtc2d3jm7vtk4u76yudl2k';
Uint8List fixture() => Uint8List.fromList(List.generate(32, (i) => i));
void main() {
  final addr = BitcoinAddress.parse(a)!;
  final coins = spendable(history112(address: addr, pending: 0));
  test('Independent BIP84 address, recovery, checksum and script', () async {
    final words = backupIndices(fixture());
    expect(deriveAddress(words), a);
    final temporary = List.of(words, growable: false);
    expect(await rebuild(temporary), a);
    expect(temporary, everyElement(0));
    expect(verifiedEntropy(words), fixture());
    expect(
      deriveAddress(
        backupIndices(Uint8List.fromList(fixture().reversed.toList())),
      ),
      b,
    );
    words[23] ^= 1;
    expect(() => deriveAddress(words), throwsFormatException);
    expect(() => deriveAddress([1, 2]), throwsFormatException);
  });
  test(
    'Reject non-mainnet, examples, self, dust, bad fee, duplicate inputs and incomplete state',
    () {
      for (final to in [
        a,
        BitcoinAddress.publicExample,
        'bcrt1q',
        'bitcoin:$b',
        'tb1q',
        '$b\n',
      ]) {
        expect(() => Plan.make(a, coins, to, 5000, 2), throwsFormatException);
      }
      for (final n in [0, 545, 200000]) {
        expect(() => Plan.make(a, coins, b, n, 2), throwsFormatException);
      }
      for (final n in [0, -1, 1001]) {
        expect(() => Plan.make(a, coins, b, 5000, n), throwsFormatException);
      }
      expect(
        () => Plan.make(a, [coins.first, coins.first], b, 120000, 2),
        throwsFormatException,
      );
      expect(spendable(history112(address: addr)), coins);
      expect(
        () => spendable(history112(address: addr, pending: 51)),
        throwsFormatException,
      );
      expect(
        () => spendable(history112(address: addr, pending: 0, count: 26)),
        throwsFormatException,
      );
      expect(() => AddressQR(b.toUpperCase()), throwsFormatException);
    },
  );
  test(
    'Sign one, two and exact sweep. Bind amount, wallet and change.',
    () async {
      final vectors = <Map>[];
      for (final n in [5000, 120000, 199640]) {
        final p = Plan.make(a, coins, b, n, 2);
        final wire = await signPayment(fixture(), p, p.binding);
        expect(p.fee + p.amount + p.change, p.coins.length * 100000);
        expect(wire.startsWith('020000000001'), true);
        if (n == 199640) expect(p.change, 0);
        vectors.add({
          'wire': wire,
          'id': p.txid,
          'fee': p.fee,
          'amount': p.amount,
          'change': p.change,
        });
      }
      final p = Plan.make(a, coins, b, 4000, 2);
      await expectLater(
        signPayment(fixture(), p, 'bad'),
        throwsFormatException,
      );
      await expectLater(
        signPayment(
          Uint8List.fromList(fixture().reversed.toList()),
          p,
          p.binding,
        ),
        throwsFormatException,
      );
      final qr = AddressQR(a);
      if (Platform.environment['CS_PUBLIC_FIXTURE'] == '1') {
        File('build/public1165.json').writeAsStringSync(
          jsonEncode({
            'vectors': vectors,
            'qr': [
              for (int j = 0; j < 37; j++)
                [for (int i = 0; i < 37; i++) qr.dark(i, j) ? 0 : 255],
            ],
          }),
        );
      }
    },
  );
}
