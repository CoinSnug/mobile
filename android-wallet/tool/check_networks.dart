// Optional, read-only smoke test. From the project root after Flutter pub get:
// dart tool/check_networks.dart
// Fixed public fixtures only. No keys, app storage, signatures or submission.
import 'dart:io';

import '../lib/assets.dart';
import '../lib/native_rpc.dart';

Future<void> main() async {
  const accounts = {
    Asset.eth: '0xF9297b542BDb5DA50C364f9AE4Cbe1F3933bA40F',
    Asset.usdt: '0xF9297b542BDb5DA50C364f9AE4Cbe1F3933bA40F',
    Asset.bnb: '0xF9297b542BDb5DA50C364f9AE4Cbe1F3933bA40F',
    Asset.sol: '5Pobwp6d9ihN9Nz38f87gVCEBFMgipFiSM2VtUhVit6w',
    Asset.xrp: 'rHb9CJAWyB4rj91VRWn96DkukG4bwdtyTh',
  };
  final client = NativeRpc();
  try {
    await Future.wait(
      accounts.entries.map((entry) async {
        final coin = entry.key;
        try {
          final balance = await client.balance(coin, entry.value);
          if (balance.isNegative) throw const FormatException();
          stdout.writeln(
            '${coin.symbol} on ${coin.networkLabel} mainnet identity and public balance read passed.',
          );
        } catch (_) {
          stderr.writeln(
            '${coin.symbol} on ${coin.networkLabel} could not be verified. Check connectivity or provider limits.',
          );
          exitCode = 1;
        }
      }),
    );
  } finally {
    client.close();
  }
}
