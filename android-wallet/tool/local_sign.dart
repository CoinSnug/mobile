// Public fixtures only. Never point this at a user's transaction.
import 'dart:convert';
import 'dart:typed_data';
import '../lib/bitcoin_address.dart';
import '../lib/wallet.dart';

Future<void> main(List<String> args) async {
  final seed = Uint8List.fromList(List.generate(32, (i) => i));
  final a = deriveAddress(backupIndices(seed));
  final script = BitcoinAddress.parse(a)!.scriptHex;
  if (args.isEmpty) {
    print(script);
    return;
  }
  if (args.length > 2 ||
      (args.length == 2 && !const {'max', 'change'}.contains(args.last))) {
    throw const FormatException('Unknown local payment fixture.');
  }
  // The first payment returns 100,000 - 5,000 - 284 sats in output 1.
  final change = args.length == 2 && args.last == 'change';
  final coins = [
    (
      txid: args.first,
      vout: change ? 1 : 0,
      sats: change ? 94716 : 100000,
      script: script,
    ),
  ];
  const recipient = 'bc1qp8eaefs2twc9y5fagtc2d3jm7vtk4u76yudl2k';
  final plan = args.length == 2 && args.last == 'max'
      ? Plan.maximum(a, coins, recipient, 2)
      : Plan.make(a, coins, recipient, change ? 7000 : 5000, 2);
  print(jsonEncode([plan.txid, await signPayment(seed, plan, plan.binding)]));
}
