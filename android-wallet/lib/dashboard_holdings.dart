import 'assets.dart';
import 'fiat.dart';
import 'native_rpc.dart' show WatchedToken, TokenReading;
import 'token_prices.dart';
import 'token_session.dart';

/// A native asset and every token on it are distinct dashboard choices.
/// The token object belongs to the current unlock, never to a saved draft.
final class DashboardHolding {
  const DashboardHolding(
    this.asset, {
    this.token,
    this.reading,
    this.estimate,
    this.note,
    this.waiting = false,
    this.pending = false,
    this.stale = false,
  });
  final Asset asset;
  final WatchedToken? token;
  final TokenReading? reading;
  final String? estimate, note;
  final bool waiting, pending, stale;

  String get identity {
    final t = token!;
    final network = t.network == Asset.xrp ? 'XRPL' : t.network.symbol;
    final code = t.currency;
    final unit = code.isEmpty
        ? ''
        : code.length == 3
        ? ' $code'
        : ' ${code.substring(0, 6)}…';
    return '$network$unit · ${t.address.substring(0, 5)}…${t.address.substring(t.address.length - 4)}';
  }
}

/// Use one unrounded value per asset, including pending spend caps. A
/// missing quote never turns a positive balance into a zero. Equal amounts
/// retain the original asset order followed by the saved token order.
List<DashboardHolding> dashboardHoldings(
  Map<Asset, BigInt?> balances,
  FiatRates? rates,
  FiatCurrency currency, {
  TokenSession? watch,
  TokenQuote? Function(WatchedToken)? quoteFor,
  bool concealed = false,
  bool opening = false,
}) {
  final ranked =
      <({DashboardHolding row, bool funded, FiatAmount? value, int index})>[];
  final rank = !concealed && !opening;
  for (final a in Asset.values) {
    final units = balances[a];
    final funded = rank && units != null && units > BigInt.zero;
    ranked.add((
      row: DashboardHolding(a),
      funded: funded,
      value: funded ? rates?.holdingValue(a, units, currency) : null,
      index: ranked.length,
    ));
  }
  if (watch != null) {
    for (final token in watch.tokens) {
      final reading = concealed ? null : watch.reading(token);
      final stale = !concealed && watch.failed(token);
      final waiting = reading == null && !concealed && watch.checking(token);
      final sends = concealed ? 0 : watch.pendingCount(token);
      final limit = !concealed && watch.settingLimit(token);
      final quote = !watch.connected || stale || reading == null
          ? null
          : quoteFor?.call(token);
      final raw = reading?.amount;
      final funded =
          rank &&
          !stale &&
          watch.connected &&
          raw != null &&
          !raw.startsWith('-') &&
          raw.contains(RegExp('[1-9]'));
      final note = !watch.connected
          ? 'Offline'
          : sends > 0
          ? (sends == 1 ? 'Send pending' : '$sends sends pending')
          : limit
          ? 'Limit pending'
          : stale
          ? (reading == null ? 'Unavailable' : 'Last known')
          : null;
      final row = DashboardHolding(
        token.network,
        token: token,
        reading: reading,
        estimate: reading == null
            ? null
            : quote?.value(reading, rates, currency),
        note: note,
        pending: sends > 0 || limit,
        waiting: waiting,
        stale: stale,
      );
      ranked.add((
        row: row,
        funded: funded,
        index: ranked.length,
        value: funded && reading != null
            ? quote?.amount(reading, rates, currency)
            : null,
      ));
    }
  }
  if (rank) {
    ranked.sort((a, b) {
      if (a.funded != b.funded) return a.funded ? -1 : 1;
      final left = a.value, right = b.value;
      if (left == null && right != null) return 1;
      if (left != null && right == null) return -1;
      if (left != null && right != null) {
        final order = (right.n * left.d).compareTo(left.n * right.d);
        if (order != 0) return order;
      }
      return a.index.compareTo(b.index);
    });
  }
  return [for (final entry in ranked) entry.row];
}
