import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/bitcoin_probe.dart';

// Public BIP84 example. All values and transactions below are invented tests.
BitcoinAddress get sample112 =>
    BitcoinAddress.parse('bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu')!;
final tip112 = BlockMatch(950000, '00000000000000000000${'f' * 44}');

Map<String, dynamic> stats112({
  int count = 2,
  int pending = 1,
  BitcoinAddress? address,
}) {
  Map<String, dynamic> stats(int n, int amount) => {
    'funded_txo_count': n,
    'spent_txo_count': 0,
    'funded_txo_sum': n * amount,
    'spent_txo_sum': 0,
    'tx_count': n,
  };
  return {
    'address': (address ?? sample112).text,
    'chain_stats': stats(count, 100000),
    'mempool_stats': stats(pending, 500),
  };
}

String _id(int n) => n.toRadixString(16).padLeft(64, '0');

List<Map<String, dynamic>> page112({
  int count = 2,
  int pending = 1,
  int start = 0,
  BitcoinAddress? address,
  BlockMatch? tip,
  int pageSize = 25,
}) {
  final addr = address ?? sample112;
  final end = tip ?? tip112;
  Map<String, dynamic> receipt(int index, bool confirmed) {
    final n = confirmed ? index + 1 : 1000000 + index;
    final amount = confirmed ? 100000 : 500;
    return {
      'txid': _id(n),
      'fee': 100,
      'vin': [
        <String, dynamic>{
          'txid': _id(n + 2000000),
          'vout': 0,
          'is_coinbase': false,
          'prevout': <String, dynamic>{
            'value': amount + 100,
            'scriptpubkey': '51',
          },
        },
      ],
      'vout': [
        <String, dynamic>{
          'value': amount,
          'scriptpubkey': addr.scriptHex,
          'scriptpubkey_address': addr.text,
        },
      ],
      'status': <String, dynamic>{
        'confirmed': confirmed,
        if (confirmed) ...{
          'block_height': end.height - index,
          'block_time': 1765000000 - index * 600,
          'block_hash': index == 0 ? end.hash : _id(4000000 + index),
        },
      },
    };
  }

  return [
    if (start == 0)
      for (var i = 0; i < pending && i < 50; i++) receipt(i, false),
    for (var i = start; i < count && i < start + pageSize; i++)
      receipt(i, true),
  ];
}

AddressHistory history112({
  int count = 2,
  int pending = 1,
  BitcoinAddress? address,
  BlockMatch? tip,
  AddressHistory? previous,
}) {
  final addr = address ?? previous?.address ?? sample112;
  final end = tip ?? previous?.tip ?? tip112;
  final stats = stats112(count: count, pending: pending, address: addr);
  final start = previous?.entries.where((e) => e.height != null).length ?? 0;
  final page = page112(
    count: count,
    pending: pending,
    address: addr,
    tip: end,
    start: start,
  );
  return AddressHistory.reconcile(
    address: addr,
    tip: end,
    firstStats: stats,
    secondStats: stats,
    firstPage: page,
    secondPage: page,
    previous: previous,
  );
}
