import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'assets.dart';
import 'fiat.dart';
import 'portfolio.dart';

const secondsPerDay = 86400;
int utcDay(DateTime time) => time.millisecondsSinceEpoch ~/ 86400000;

/// Public daily close prices at a fixed precision, never signing inputs.
/// The transport takes no addresses, transaction IDs or quantities.
class ClosingPrices {
  ClosingPrices(this.currency, this.today, this.usd, this.fx);
  final FiatCurrency currency;
  final int today;
  final Map<Asset, Map<int, BigInt>> usd;
  final Map<int, BigInt> fx;
  static final scale = BigInt.from(10).pow(18);
  static const window = 90;

  // Each market and the FX feed finish independently. A timed-out feed
  // returns an empty table, which is not a correction to an earlier close.
  ClosingPrices preserving(ClosingPrices? prior) {
    if (prior == null || prior.today != today || prior.currency != currency)
      return this;
    return ClosingPrices(
      currency,
      today,
      {
        for (final a in Asset.values) a: {...?prior.usd[a], ...?usd[a]},
      },
      {...prior.fx, ...fx},
    );
  }

  static BigInt _price(Object? raw) {
    if (raw is! String || !RegExp(r'^\d{1,10}(\.\d{1,18})?$').hasMatch(raw)) {
      throw const FormatException();
    }
    final parts = raw.split('.');
    final value = BigInt.parse(
      parts.first + (parts.length == 1 ? '' : parts[1]).padRight(18, '0'),
    );
    if (value <= BigInt.zero || value > scale * BigInt.from(1000000000)) {
      throw const FormatException();
    }
    return value;
  }

  static Map<int, BigInt> decode(
    Object? data,
    int today, {
    FiatCurrency? forex,
  }) {
    if (data is! Map) throw const FormatException();
    Object? raw;
    if (forex == null) {
      raw = data['candles'];
    } else {
      final result = data['result'];
      if (data['error'] is! List ||
          (data['error'] as List).isNotEmpty ||
          result is! Map) {
        throw const FormatException();
      }
      raw = result[forex == FiatCurrency.aud ? 'AUDUSD' : 'ZEURZUSD'];
    }
    // Some FX replies contain 720 completed days plus the open day.
    if (raw is! List || raw.length > 721) throw const FormatException();
    final prices = <int, BigInt>{};
    for (final row in raw) {
      final Object? start, close;
      if (forex == null && row is Map && row['start'] is String) {
        start = int.tryParse(row['start'] as String);
        close = row['close'];
      } else if (forex != null && row is List && row.length == 8) {
        start = row[0];
        close = row[4];
      } else {
        throw const FormatException();
      }
      if (start is! int || start % secondsPerDay != 0)
        throw const FormatException();
      final day = start ~/ secondsPerDay;
      if (day >= today || day < today - window) continue;
      if (prices.containsKey(day)) throw const FormatException();
      prices[day] = _price(close);
    }
    return prices;
  }

  BigInt? cents(Map<Asset, BigInt> holdings, int day, {FiatAmount? tokenUsd}) {
    final rate = currency == FiatCurrency.usd ? scale : fx[day];
    var sum = BigInt.zero;
    for (final a in Asset.values) {
      final units = holdings[a];
      if (units == null || units.isNegative) return null;
      if (units == BigInt.zero) continue;
      final close = usd[a]?[day];
      if (close == null || rate == null || rate <= BigInt.zero) return null;
      sum += units * close * (scale ~/ a.scale);
    }
    final usdAmount =
        FiatAmount(sum, scale * scale) + (tokenUsd ?? FiatAmount.zero);
    if (usdAmount.n == BigInt.zero) return BigInt.zero;
    if (rate == null || rate <= BigInt.zero) return null;
    return FiatAmount(usdAmount.n * scale, usdAmount.d * rate).cents;
  }

  /// Starting with the observed chain balances (before local pending caps),
  /// reverse each mined change exactly once. The current point uses the
  /// same pending-adjusted amounts and fresh quotes as the dashboard.
  List<BigInt?> series({
    required Map<Asset, BigInt?> observed,
    required BigInt? current,
    required List<Movement> rows,
    required int days,
    required int? earliest,
    // An absent key in a supplied series means coverage is incomplete.
    // A verified zero is explicit and does not require a price.
    Map<int, FiatAmount>? tokenUsd,
  }) {
    final result = List<BigInt?>.filled(days + 1, null)..last = current;
    if (earliest == null || Asset.values.any((a) => observed[a] == null))
      return result;
    final units = {for (final a in Asset.values) a: observed[a]!};
    final buckets = <int, List<Movement>>{};
    for (final m in rows) {
      if (m.token != null || m.saved || m.missing || m.height <= 0 || m.local)
        continue;
      final day = m.time ~/ secondsPerDay;
      if (m.time == 0 || day > today || m.delta == null) return result;
      (buckets[day] ??= []).add(m);
    }
    for (int offset = 1; offset <= days; offset++) {
      final day = today - offset;
      if (day < earliest) break;
      for (final movement in buckets[day + 1] ?? const <Movement>[]) {
        units[movement.asset] = units[movement.asset]! - movement.delta!;
      }
      if (units.values.any((amount) => amount.isNegative)) break;
      final extra = tokenUsd?[day];
      if (tokenUsd != null && extra == null) continue;
      result[days - offset] = cents(units, day, tokenUsd: extra);
    }
    return result;
  }

  /// Prefer the complete portfolio. If it has no usable close, independently
  /// reconcile the assets and choose one fixed group with a common date.
  /// This never adds rounded subtotals or changes the live wallet amount.
  ChartPlot plot({
    required Map<Asset, BigInt?> observed,
    required Map<Asset, BigInt?> adjusted,
    required List<Movement> rows,
    required Iterable<NetworkLog> logs,
    required bool bitcoinReady,
    required int days,
    required FiatRates? rates,
    required BigInt? current,
    Map<int, FiatAmount>? tokenUsd,
    FiatAmount? tokenNow,
  }) {
    final earliest = chartStart(
      today: today,
      rows: rows,
      observed: observed,
      logs: logs,
      bitcoinReady: bitcoinReady,
    );
    final full = ChartPlot(
      series(
        observed: observed,
        current: current,
        rows: rows,
        days: days,
        earliest: earliest,
        tokenUsd: tokenUsd,
      ),
    );
    if (full.hasHistory) return full;

    // An excluded asset contributes nothing on *either* side of this
    // separate subtotal. Unknown holdings never become a portfolio zero.
    Map<Asset, BigInt?> subset(Map<Asset, BigInt?> amounts, Set<Asset> group) =>
        {
          for (final a in Asset.values)
            a: group.contains(a) ? amounts[a] : BigInt.zero,
        };
    final perDay = List.generate(days, (_) => <Asset>{});
    final active = <Asset>{};
    for (final asset in Asset.values) {
      if (observed[asset] == null || observed[asset]!.isNegative) continue;
      final ledger = logs.where((l) => l.network == asset.feeAsset);
      if (asset != Asset.btc && ledger.isEmpty) continue;
      final own = rows
          .where(
            (m) =>
                m.asset == asset &&
                m.token == null &&
                !m.saved &&
                !m.local &&
                !m.missing &&
                m.height > 0,
          )
          .toList();
      final units = subset(observed, {asset});
      final since = chartStart(
        today: today,
        rows: own,
        observed: units,
        logs: ledger,
        bitcoinReady: asset != Asset.btc || bitcoinReady,
      );
      if (since == null || since >= today) continue;
      if (observed[asset] != BigInt.zero || own.isNotEmpty) active.add(asset);
      final points = series(
        observed: units,
        current: null,
        rows: own,
        days: days,
        earliest: since,
      );
      for (int i = 0; i < days; i++) {
        if (points[i] != null) perDay[i].add(asset);
      }
    }
    // Prefer the broadest support, then the most recent shared close.
    // Do not draw a line of empty accounts if the only funded one failed.
    final supportsTokens = tokenUsd != null && tokenNow != null;
    var includeTokens = false;
    var group = <Asset>{};
    int best = 0;
    for (int i = days - 1; i >= 0; i--) {
      final date = today - days + i;
      final tokens =
          supportsTokens &&
          tokenUsd[date] != null &&
          (currency == FiatCurrency.usd || fx[date] != null);
      final score =
          perDay[i].where(active.contains).length +
          (tokens &&
                  (tokenNow.n != BigInt.zero ||
                      tokenUsd[date]!.n != BigInt.zero)
              ? 1
              : 0);
      if (score <= best) continue;
      best = score;
      group = perDay[i];
      includeTokens = tokens;
    }
    if (best == 0) return full;
    final visible = rows.where((m) => group.contains(m.asset)).toList();
    final units = subset(observed, group);
    final since = chartStart(
      today: today,
      rows: visible,
      observed: units,
      logs: logs.where((l) => group.any((a) => a.feeAsset == l.network)),
      bitcoinReady: !group.contains(Asset.btc) || bitcoinReady,
    );
    final end = rates?.portfolioCents(
      subset(adjusted, group),
      currency,
      tokens: includeTokens ? tokenNow : null,
    );
    final partial = ChartPlot(
      series(
        observed: units,
        current: end,
        rows: visible,
        days: days,
        earliest: since,
        tokenUsd: includeTokens ? tokenUsd : null,
      ),
      excluded: [
        for (final a in Asset.values)
          if (!group.contains(a)) a.symbol,
        if (supportsTokens && !includeTokens) 'custom tokens',
      ],
    );
    return partial.hasHistory ? partial : full;
  }
}

abstract interface class MarketHistory {
  factory MarketHistory({Future<Object?> Function(Uri)? request}) =
      _PublicMarketHistory;

  Future<ClosingPrices> load(FiatCurrency currency, int today);
  void close();
}

/// Readers which only supply a final table continue to use [MarketHistory.load].
extension MarketSnapshots on MarketHistory {
  Future<ClosingPrices> loadProgressively(
    FiatCurrency currency,
    int today,
    void Function(ClosingPrices) onSnapshot,
  ) {
    final source = this;
    if (source is _PublicMarketHistory) {
      return source._load(currency, today, onSnapshot);
    }
    return source.load(currency, today);
  }
}

final class _PublicMarketHistory implements MarketHistory {
  _PublicMarketHistory({Future<Object?> Function(Uri)? request})
    : _request = request;

  final Future<Object?> Function(Uri)? _request;
  bool _closed = false;
  final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    ..autoUncompress = false;
  Future<Object?> _get(Uri url) async {
    const max = 128 * 1024;
    final request = await _client.getUrl(url);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    final response = await request.close();
    if (response.statusCode != 200 ||
        response.contentLength > max ||
        response.headers.contentType?.mimeType != 'application/json')
      throw const FormatException();
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > max) throw const FormatException();
      bytes.add(chunk);
    }
    return jsonDecode(utf8.decode(bytes.takeBytes()));
  }

  @override
  Future<ClosingPrices> load(FiatCurrency currency, int today) =>
      _load(currency, today, null);

  Future<ClosingPrices> _load(
    FiatCurrency currency,
    int today,
    void Function(ClosingPrices)? onSnapshot,
  ) async {
    final prices = <Asset, Map<int, BigInt>>{};
    var forex = <int, BigInt>{};
    // Send independent, cumulative snapshots. A slow market cannot hold
    // back verified closes, and a later arrival cannot mutate a prior frame.
    ClosingPrices snapshot() =>
        ClosingPrices(currency, today, Map.unmodifiable(prices), forex);

    void publish(Map<int, BigInt> table) {
      if (!_closed && table.isNotEmpty) onSnapshot?.call(snapshot());
    }

    Future<Map<int, BigInt>> extract(Uri url, {FiatCurrency? fiat}) async {
      try {
        return Map.unmodifiable(
          ClosingPrices.decode(
            await (_request ?? _get)(url).timeout(const Duration(seconds: 10)),
            today,
            forex: fiat,
          ),
        );
      } catch (_) {
        return const {};
      }
    }

    await Future.wait([
      for (final a in Asset.values)
        extract(
          Uri.https(
            'api.coinbase.com',
            '/api/v3/brokerage/market/products/${a.symbol}-USD/candles',
            {
              'start': '${(today - ClosingPrices.window) * secondsPerDay}',
              'end': '${today * secondsPerDay}',
              'granularity': 'ONE_DAY',
            },
          ),
        ).then((table) {
          prices[a] = table;
          publish(table);
        }),
      if (currency != FiatCurrency.usd)
        extract(
          Uri.https('api.kraken.com', '/0/public/OHLC', {
            'pair': '${currency.code}USD',
            'interval': '1440',
            'since': '${(today - ClosingPrices.window - 1) * secondsPerDay}',
          }),
          fiat: currency,
        ).then((table) {
          forex = table;
          publish(table);
        }),
    ]);
    return snapshot();
  }

  @override
  void close() {
    _closed = true;
    _client.close(force: true);
  }
}

/// A partial page, a stale source or unaccounted-for funds suppresses
/// unverified points. The oldest safe day advances with pagination.
int? chartStart({
  required int today,
  required List<Movement> rows,
  required Map<Asset, BigInt?> observed,
  required Iterable<NetworkLog> logs,
  required bool bitcoinReady,
}) {
  if (!bitcoinReady) return null;
  var start = today - ClosingPrices.window;
  final paged = <Asset>{};
  for (final log in logs) {
    if (!log.reliable) return null;
    if (log.next != null) {
      // A shared ETH/USDT cursor covers both assets. An undated transfer
      // cannot extend either asset's coverage to the start of the window.
      if (log.rows.isEmpty || log.rows.values.any((m) => m.time <= 0)) {
        return null;
      }
      final oldest = log.rows.values
          .map((m) => m.time ~/ secondsPerDay)
          .reduce((a, b) => a < b ? a : b);
      if (oldest > start) start = oldest;
      paged.add(log.network);
    }
  }
  final sums = {for (final a in Asset.values) a: BigInt.zero};
  for (final m in rows) {
    if (m.token != null || m.saved || m.missing || m.local || m.height == 0)
      continue;
    final delta = m.delta;
    if (delta == null) return null;
    sums[m.asset] = sums[m.asset]! + delta;
  }
  if (Asset.values.any(
    (a) => !paged.contains(a.feeAsset) && sums[a] != observed[a],
  ))
    return null;
  return start;
}

/// A displayed series may have a narrower scope than the dashboard total.
final class ChartPlot {
  ChartPlot(this.values, {this.excluded = const [], this.previous = false});
  final List<BigInt?> values;
  final List<String> excluded;
  final bool previous;
  bool get hasHistory =>
      values.length > 1 && values.take(values.length - 1).any((v) => v != null);
}

/// The session owns these historical closes. Never keep a live price as a
/// daily close or join a previous series to a different current portfolio.
final class ChartMemory {
  (int, FiatCurrency, String)? _key;
  final _ranges = <int, ChartPlot>{};

  void clear() {
    _key = null;
    _ranges.clear();
  }

  ChartPlot? previous({
    required int today,
    required FiatCurrency currency,
    required String identity,
    required int days,
  }) => _key == (today, currency, identity) ? _ranges[days] : null;

  ChartPlot display(
    ChartPlot fresh, {
    required int today,
    required FiatCurrency currency,
    required String identity,
    required bool tokensReady,
  }) {
    final key = (today, currency, identity);
    if (_key != key) {
      clear();
      _key = key;
    }
    final days = fresh.values.length - 1;
    final prior = _ranges[days];
    final reduced = !tokensReady || fresh.excluded.isNotEmpty;
    if (prior != null &&
        (!fresh.hasHistory ||
            reduced &&
                prior.excluded.isEmpty &&
                prior.values.whereType<BigInt>().length >= 2)) {
      return prior;
    }
    if (tokensReady && fresh.hasHistory) {
      // Store complete observations only, explicitly dropping today's point.
      _ranges[days] = ChartPlot(
        List.unmodifiable([...fresh.values.take(days), null]),
        excluded: List.unmodifiable(fresh.excluded),
        previous: true,
      );
    }
    return fresh;
  }
}
