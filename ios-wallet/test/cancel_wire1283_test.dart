// Public deterministic fixture. Inspect only the serialized transaction fields.
// No RPC or broadcast. Never use these keys for a real payment.
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:flutter_test/flutter_test.dart';

import 'wallet_test.dart' show fixture;
import 'native_rpc_test.dart' show evm, evmTo, eid;

NativeReservation hold(Asset asset) => NativeReservation(
  asset: asset,
  id: eid,
  cap: BigInt.zero,
  gasCap: asset == Asset.usdt ? BigInt.zero : null,
  nonce: 128,
  amount: BigInt.from(2),
  fee: BigInt.from(42000000000000),
  time: 123,
  to: evmTo,
);

// A short, flat list of nine RLP byte strings. This test parser deliberately
// does not share an encoder or any transaction construction code with the app.
List<String> fields(String wire) {
  final data = [
    for (int i = 2; i < wire.length; i += 2)
      int.parse(wire.substring(i, i + 2), radix: 16),
  ];
  expect(data.first, 0xf8);
  expect(data[1], data.length - 2);
  final entries = <String>[];
  for (int i = 2; i < data.length;) {
    final tag = data[i];
    expect(tag, lessThan(0xb8));
    final length = tag < 128 ? 1 : tag - 128;
    if (tag >= 128) i++;
    entries.add(
      data
          .sublist(i, i + length)
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join(),
    );
    i += length;
  }
  expect(entries, hasLength(9));
  return entries;
}

void main() {
  for (final asset in [Asset.eth, Asset.bnb, Asset.usdt]) {
    test(
      'Approved cancellation for ${asset.name} signs only a zero-value, same-nonce transfer to self',
      () async {
        final seed = fixture();
        final wire = await signCancellation(
          seed,
          CancellationQuote(
            hold(asset),
            evm,
            BigInt.from(2000000000),
            seen: true,
          ),
        );
        expect(seed, everyElement(0));
        expect(wire.asset, asset == Asset.bnb ? Asset.bnb : Asset.eth);
        final raw = fields(wire.payload);
        expect(raw.take(6), [
          '80',
          '77359400',
          '5208',
          evm.substring(2).toLowerCase(),
          '',
          '',
        ]);
        expect(
          int.parse(raw[6], radix: 16),
          isIn(asset == Asset.bnb ? [147, 148] : [37, 38]),
        );
        expect(raw[7], isNotEmpty);
        expect(raw[8], isNotEmpty);
      },
    );
  }
  test(
    'Wrong account, excessive price and unsupported networks are refused',
    () async {
      for (final review in [
        CancellationQuote(hold(Asset.eth), evmTo, BigInt.one, seen: true),
        CancellationQuote(
          hold(Asset.eth),
          evm,
          BigInt.from(300000000001),
          seen: false,
        ),
        CancellationQuote(
          hold(Asset.bnb),
          evm,
          BigInt.from(10000000001),
          seen: false,
        ),
        CancellationQuote(hold(Asset.sol), evm, BigInt.one, seen: false),
        CancellationQuote(hold(Asset.xrp), evm, BigInt.one, seen: false),
      ]) {
        final seed = fixture();
        await expectLater(
          signCancellation(seed, review),
          throwsFormatException,
        );
        expect(seed, everyElement(0));
      }
    },
  );
}
