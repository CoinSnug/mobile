import 'dart:typed_data';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fixtures112.dart';
import 'wallet_test.dart' as prior;

// Public test inputs 00 01 …, with no passphrase. Reference BIP39 indices,
// witness scripts and public accounts computed offline with Python hashlib,
// cryptography (OpenSSL) and Keccak-256 on the uncompressed EVM public keys.
const cases = [
  (
    [0, 64, 1030, 64, 643, 28, 257, 266, 88, 771, 540, 251],
    '00146c1a6dfe7ca06fb775c5490e766e9e9d28af944b',
    'Gr8Zs6CuR8trZ5eD8innhZKBU4p5DToXicfu2tPRsJXZ',
    'rJ827UnPxMt1QQmLvoCG7kpikB1p41hB83',
    '0x83f1caadabeec2945b73087f803d404f054cc2b7',
  ),
  (
    [0, 64, 1030, 64, 643, 28, 257, 266, 88, 771, 540, 241, 8, 1096, 636],
    '00141fe6de83b0b844bc32fad06982d0a663f6be25b4',
    'Hgid9hyxuXFQxT6LGVZ1FAJCxeCYZewgaadE5HjN7yhE',
    'rw5xSZSuiJUbTTWJiFS4bLWcE3xmvw2g2P',
    '0xdbed991795da5c533dd163f902c5c35b8bd1b89f',
  ),
  (
    [
      0,
      64,
      1030,
      64,
      643,
      28,
      257,
      266,
      88,
      771,
      540,
      241,
      8,
      1096,
      610,
      1045,
      176,
      1479,
    ],
    '001463abc3a4b35ba73d500c3f1c507ed3dd8608d542',
    '9a5ku11KVCuvbr92E4Kgw1JYZu728JDYYPGomgKhZeVn',
    'rGriDZn4Lpbi2mRa4EzDWBAerBk8Bq2wv6',
    '0x5dfa32cb9f850b62d8fb7b058e54b5c5775eec54',
  ),
  (
    [
      0,
      64,
      1030,
      64,
      643,
      28,
      257,
      266,
      88,
      771,
      540,
      241,
      8,
      1096,
      610,
      1045,
      176,
      1478,
      50,
      417,
      1518,
    ],
    '00148a6a37943fd2e66f51276ebb049d4cb95c579b85',
    'HtuTwADhLQuinrvESBMfN2Cuh9wcQuJjjBJJ4z1BQZFY',
    'rHuPcTrn1WXYmekAkiR1oaPQWpLKnu1utr',
    '0x3f4eba3c8167990ee987e486e570ae3d2cb5e9f0',
  ),
  (
    [
      0,
      64,
      1030,
      64,
      643,
      28,
      257,
      266,
      88,
      771,
      540,
      241,
      8,
      1096,
      610,
      1045,
      176,
      1478,
      50,
      417,
      1422,
      116,
      963,
      1891,
    ],
    '001487ed12b988403af67cf36ea58b7454ab5d165ab4',
    '5Pobwp6d9ihN9Nz38f87gVCEBFMgipFiSM2VtUhVit6w',
    'r3u247nGDQcr1JX9fS8s5WY4tVNKK384Zu',
    '0xf9297b542bdb5da50c364f9ae4cbe1f3933ba40f',
  ),
];

void main() {
  for (final (indices, script, sol, xrp, evm) in cases) {
    test(
      'Restore ${indices.length} words to known public accounts without padding',
      () async {
        final n = indices.length ~/ 3 * 4;
        Uint8List sample() => Uint8List.fromList(List.generate(n, (i) => i));
        expect(backupIndices(sample()), indices);
        expect(backupValid(indices), isTrue);
        expect(verifiedEntropy(indices), sample());
        for (var bit = 0; bit < indices.length ~/ 3; bit++) {
          final invalid = indices.toList()..last ^= 1 << bit;
          expect(backupValid(invalid), isFalse);
          expect(() => verifiedEntropy(invalid), throwsFormatException);
        }
        for (final bad in [-1, 2048]) {
          expect(backupValid(indices.toList()..last = bad), isFalse);
        }

        final temporary = sample();
        final address = await rebuildFromEntropy(temporary);
        expect(temporary, everyElement(0));
        expect(BitcoinAddress.parse(address)?.scriptHex, script);
        expect(await recoveryForOwner(sample(), address), indices);
        await expectLater(
          recoveryForOwner(sample(), prior.b),
          throwsStateError,
        );
        final bytes = sample();
        final accounts = await nativeAddresses(bytes);
        expect(bytes, everyElement(0));
        expect(accounts[Asset.sol], sol);
        expect(accounts[Asset.xrp], xrp);
        for (final chain in [Asset.eth, Asset.bnb, Asset.usdt]) {
          expect(accounts[chain]?.toLowerCase(), evm);
        }
        // Synthetic offline plan, no node or broadcast.
        final coins = spendable(
          history112(address: BitcoinAddress.parse(address)!, pending: 0),
        );
        final plan = Plan.make(address, coins, prior.b, 5000, 2);
        final signing = sample();
        expect(
          await signPayment(signing, plan, plan.binding),
          startsWith('020000000001'),
        );
        expect(signing, everyElement(0));
      },
    );
  }
  test(
    'Only supported lengths reach a worker, including cleanup on errors',
    () async {
      for (int n = 0; n <= 40; n++) {
        if (![16, 20, 24, 28, 32].contains(n)) {
          final bad = Uint8List.fromList(List.filled(n, 7));
          expect(() => backupIndices(bad), throwsFormatException);
          await expectLater(rebuildFromEntropy(bad), throwsFormatException);
          expect(bad, everyElement(0));
        }
        if (![12, 15, 18, 21, 24].contains(n)) {
          expect(backupValid(List.filled(n, 0)), isFalse);
          expect(
            () => verifiedEntropy(List.filled(n, 0)),
            throwsFormatException,
          );
        }
      }
    },
  );
  test('New wallet generation stays fixed at 24 words', () {
    for (int i = 0; i < 8; i++) {
      final words = newBackup();
      expect(words, hasLength(24));
      expect(backupValid(words), isTrue);
      final data = verifiedEntropy(words);
      expect(data, hasLength(32));
      words.fillRange(0, words.length, 0);
      data.fillRange(0, data.length, 0);
    }
  });
}
