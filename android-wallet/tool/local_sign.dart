// Public fixtures only. Invoke through tools/verify_android_payments.py on regtest.
import 'dart:convert';
import 'dart:typed_data';

import '../lib/bitcoin_address.dart';
import '../lib/wallet.dart';

Future<void> main(List<String> args) async {
  final seed = Uint8List.fromList(List.generate(32, (i) => i));
  try {
    final a = deriveAddress(backupIndices(seed));
    final script = BitcoinAddress.parse(a)!.scriptHex;
    if (script != '001487ed12b988403af67cf36ea58b7454ab5d165ab4') {
      throw const FormatException('Unexpected fixture source.');
    }
    if (args.isEmpty) {
      print(script);
      return;
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(args.first) ||
        args.length > 2 ||
        (args.length == 2 && !const {'max', 'change'}.contains(args.last))) {
      throw const FormatException('Unknown local payment fixture.');
    }
    final change = args.length == 2 && args.last == 'change';
    final sweep = args.length == 2 && args.last == 'max';
    final coins = [
      (
        txid: args.first,
        vout: change ? 1 : 0,
        sats: change ? 94716 : 100000,
        script: script,
      ),
    ];
    const recipient = 'bc1qp8eaefs2twc9y5fagtc2d3jm7vtk4u76yudl2k';
    final plan = sweep
        ? Plan.maximum(a, coins, recipient, 2)
        : Plan.make(a, coins, recipient, change ? 7000 : 5000, 2);
    final expected = sweep
        ? (99778, 222, 0)
        : change
        ? (7000, 284, 87432)
        : (5000, 284, 94716);
    if (plan.recipient != recipient ||
        plan.coins.single != coins.single ||
        (plan.amount, plan.fee, plan.change) != expected) {
      throw const FormatException('Unexpected local payment plan.');
    }
    final wire = await signPayment(seed, plan, plan.binding);
    print(jsonEncode([plan.txid, wire]));
  } finally {
    seed.fillRange(0, seed.length, 0);
  }
}
