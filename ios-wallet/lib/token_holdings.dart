import 'assets.dart';
import 'token_ledger.dart';

/// Reconstruct UTC closes in the token's raw units from an observed balance.
/// An absent key means unknown. A known zero is returned explicitly, even
/// when a token was previously held and has since been sold or transferred.
Map<int, BigInt> tokenHoldings({
  required TokenSpec token,
  required BigInt observed,
  required TokenLedger ledger,
  required int today,
  required int days,
}) {
  final coverage = ledger.coverage(token);
  if (days <= 0 || coverage == null) return const {};
  final issued = token.network == Asset.xrp;
  final bits = switch (token.network) {
    Asset.eth || Asset.bnb => 256,
    Asset.sol => 64,
    Asset.xrp => 0,
    _ => -1,
  };
  if (bits < 0 ||
      (issued
          ? token.decimals != 96
          : token.decimals < 0 || token.decimals > 255)) {
    return const {};
  }
  bool valid(BigInt units) => issued
      ? units.abs().toString().length <= 192
      : !units.isNegative && units.bitLength <= bits;
  if (!valid(observed)) return const {};

  // Solana searches several token accounts and the wallet separately.
  // One source's oldest transfer does not bound an unvisited source.
  if (!coverage.exhausted && token.network == Asset.sol) return const {};
  var first = today;
  var total = BigInt.zero;
  final changes = <int, BigInt>{};
  for (final row in coverage.rows) {
    // Native fees are already included in the network chart. Only successful
    // indexed changes for this exact contract, mint or trust line enter here.
    if (row.failed) continue;
    final day = row.time ~/ Duration.secondsPerDay;
    final change = row.delta;
    if (change == null || row.time <= 0 || day > today) return const {};
    if (day < first) first = day;
    total += change;
    changes[day] = (changes[day] ?? BigInt.zero) + change;
  }
  if (coverage.exhausted) {
    // Unindexed transfers, rebases or a balance from a different snapshot
    // must not be projected backwards as if they had always been present.
    if (total != observed) return const {};
    first = today - days;
  } else if (!valid(observed - total)) {
    // Even a paged prefix must admit a possible balance directly before it.
    return const {};
  }
  final result = <int, BigInt>{};
  var units = observed;
  for (var day = today - 1; day >= first && day >= today - days; day--) {
    units -= changes[day + 1] ?? BigInt.zero;
    if (!valid(units)) break;
    result[day] = units;
  }
  return result;
}
