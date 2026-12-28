import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'assets.dart';
import 'explorer_json.dart' show explorerJson;
import 'fiat.dart';
import 'token_market_history.dart';

/// Display-only price per unit. No balances, owner addresses or transactions.
final class PriceWeek {
  const PriceWeek({
    required this.values,
    required this.change,
    required this.currency,
  });
  final List<double> values;
  final double change;
  final String currency;
}

const _hour = 3600;
const _hours = 7 * 24;
int marketHour(DateTime time) => time.millisecondsSinceEpoch ~/ 3600000;

/// Hourly boundaries in the selected fiat currency. A newly opened candle is
/// never a close. The latest price comes from the wallet's expiring quote.
final class WeekHistory {
  WeekHistory(this.hour, this.currency, Iterable<double> prices)
    : closes = List.unmodifiable(prices) {
    if (closes.length != _hours + 1 ||
        closes.any((v) => !v.isFinite || v <= 0)) {
      throw const FormatException('Incomplete price history');
    }
  }

  final int hour;
  final FiatCurrency currency;
  final List<double> closes;

  PriceWeek? at(DateTime now, double? spot) {
    if (spot == null ||
        !spot.isFinite ||
        spot <= 0 ||
        marketHour(now) != hour) {
      return null;
    }
    // Align the left edge with exactly seven days before the quote. The
    // fraction between two adjacent closes is an estimate, never a way to
    // fill missing hours. 42 four-hour intervals suit the miniature chart.
    final fraction = now.millisecondsSinceEpoch % 3600000 / 3600000;
    final points = <double>[
      for (int i = 0; i < _hours; i += 4)
        closes[i] + (closes[i + 1] - closes[i]) * fraction,
      spot,
    ];
    final change = (spot - points.first) / points.first * 100;
    if (!change.isFinite) return null;
    return PriceWeek(
      values: List.unmodifiable(points),
      change: change,
      currency: currency.code,
    );
  }
}

abstract interface class WeekSource {
  Future<WeekHistory?> load(
    Asset asset,
    FiatCurrency currency,
    int hour, {
    TokenSpec? token,
  });
  void close();
}

/// Only the public market being viewed and an aligned range leave the app.
/// The object is short-lived. Cancelling a view closes both HTTP requests.
final class PublicWeek implements WeekSource {
  PublicWeek({TokenHistoryRequest? request}) : _fixture = request;
  final TokenHistoryRequest? _fixture;
  final _stop = Completer<Object?>();
  final _clients = <HttpClient>{};
  static const _limit = 128 * 1024;
  static const _pairs = {
    Asset.btc: ('XBTUSD', 'XXBTZUSD'),
    Asset.eth: ('ETHUSD', 'XETHZUSD'),
    Asset.sol: ('SOLUSD', 'SOLUSD'),
    Asset.bnb: ('BNBUSD', 'BNBUSD'),
    Asset.xrp: ('XRPUSD', 'XXRPZUSD'),
    Asset.usdt: ('USDTUSD', 'USDTZUSD'),
  };

  @override
  void close() {
    if (_stop.isCompleted) return;
    _stop.complete(null);
    for (final client in _clients) {
      client.close(force: true);
    }
    _clients.clear();
  }

  Future<Object?> _get(Uri url) async {
    if (_stop.isCompleted) return null;
    HttpClient? client;
    Future<Object?> read() async {
      if (_fixture != null) return _fixture(url);
      final http = client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 5)
        ..autoUncompress = false;
      _clients.add(http);
      final req = await http.getUrl(url);
      if (_stop.isCompleted) return null;
      req.followRedirects = false;
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final res = await req.close();
      if (res.statusCode != 200 ||
          res.contentLength > _limit ||
          res.headers.contentType?.mimeType != 'application/json')
        return null;
      final bytes = BytesBuilder(copy: false);
      await for (final part in res) {
        if (_stop.isCompleted || bytes.length + part.length > _limit)
          return null;
        bytes.add(part);
      }
      if (res.contentLength >= 0 && bytes.length != res.contentLength)
        return null;
      return explorerJson(bytes.takeBytes());
    }

    try {
      return await Future.any([
        read(),
        _stop.future,
      ]).timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    } finally {
      final http = client;
      if (http != null && _clients.remove(http)) http.close(force: true);
    }
  }

  static final _number = RegExp(r'^\d+(?:\.\d+)?(?:[eE][+-]?\d{1,3})?$');
  static double? _value(Object? raw) {
    if (raw is! String && raw is! num) return null;
    final text = raw.toString();
    if (text.length > 64 || !_number.hasMatch(text)) return null;
    final n = double.tryParse(text);
    return n != null && n.isFinite && n >= 1e-18 && n <= 1e12 ? n : null;
  }

  // The only accepted timestamps are distinct hourly boundaries in this
  // request's window. Price samples may be received newest-first.
  static List<double>? _table(
    Object? rows,
    int hour, {
    bool kraken = false,
    bool token = false,
  }) {
    if (rows is! List || rows.length > (kraken ? 721 : 350)) return null;
    final result = List<double?>.filled(_hours + 1, null);
    final start = (hour - _hours) * _hour;
    for (final row in rows) {
      int? stamp;
      Object? price;
      if (token && row is Map && row['timestamp'] is int) {
        stamp = row['timestamp'] as int;
        price = row['price'];
      } else if (kraken && row is List && row.length == 8 && row[0] is int) {
        stamp = row[0] as int;
        price = row[4];
      } else if (!token && !kraken && row is Map && row['start'] is String) {
        stamp = int.tryParse(row['start'] as String);
        price = row['close'];
      }
      if (stamp == null || stamp < 0 || stamp > 100000000000) return null;
      // DefiLlama supplies point-in-time prices. Exchange timestamps are
      // candle starts, so their closing observation belongs one hour later.
      if (token) {
        final boundary = ((stamp + 1800) ~/ _hour) * _hour;
        if ((boundary - stamp).abs() > 300) return null;
        stamp = boundary;
      } else {
        if (stamp % _hour != 0) return null;
        stamp += _hour;
      }
      if (stamp < start || stamp > hour * _hour) continue;
      final i = (stamp - start) ~/ _hour;
      final value = _value(price);
      if (value == null || result[i] != null) return null;
      result[i] = value;
    }
    if (result.contains(null)) return null;
    return result.cast<double>();
  }

  Future<List<double>?> _kraken((String, String) pair, int hour) async {
    final doc = await _get(
      Uri.https('api.kraken.com', '/0/public/OHLC', {
        'pair': pair.$1,
        'interval': '60',
        'since': '${(hour - _hours - 1) * _hour}',
      }),
    );
    if (doc is! Map ||
        doc['error'] is! List ||
        (doc['error'] as List).isNotEmpty)
      return null;
    final result = doc['result'];
    return result is Map ? _table(result[pair.$2], hour, kraken: true) : null;
  }

  Future<List<double>?> _native(Asset asset, int hour) async {
    final doc = await _get(
      Uri.https(
        'api.coinbase.com',
        '/api/v3/brokerage/market/products/${asset.symbol}-USD/candles',
        {
          'start': '${(hour - _hours - 1) * _hour}',
          'end': '${hour * _hour}',
          'granularity': 'ONE_HOUR',
        },
      ),
    );
    final table = doc is Map ? _table(doc['candles'], hour) : null;
    if (table != null || _stop.isCompleted) return table;
    return _kraken(_pairs[asset]!, hour);
  }

  Future<List<double>?> _custom(TokenSpec token, String key, int hour) async {
    final doc = await _get(
      Uri.https('coins.llama.fi', '/chart/$key', {
        'start': '${(hour - _hours) * _hour}',
        'span': '${_hours + 1}',
        'period': '1h',
      }),
    );
    final coins = doc is Map ? doc['coins'] : null;
    final item = coins is Map ? coins[key] : null;
    if (item is! Map) return null;
    final score = item['confidence'], decimals = item['decimals'];
    if (score is! num ||
        !score.isFinite ||
        score < .8 ||
        score > 1 ||
        decimals is! int ||
        decimals < 0 ||
        decimals > 255 ||
        (token.network != Asset.xrp && token.decimals != decimals))
      return null;
    return _table(item['prices'], hour, token: true);
  }

  @override
  Future<WeekHistory?> load(
    Asset asset,
    FiatCurrency currency,
    int hour, {
    TokenSpec? token,
  }) async {
    if (_stop.isCompleted || hour <= _hours || hour > 24000000) return null;
    final key = token == null ? null : PublicTokenHistory.marketKey(token);
    if (token != null && (token.network != asset || key == null)) return null;
    final tables = await Future.wait([
      token == null ? _native(asset, hour) : _custom(token, key!, hour),
      if (currency != FiatCurrency.usd)
        _kraken(
          currency == FiatCurrency.aud
              ? ('AUDUSD', 'AUDUSD')
              : ('EURUSD', 'ZEURZUSD'),
          hour,
        ),
    ]);
    if (_stop.isCompleted || tables.contains(null)) return null;
    final usd = tables.first!;
    final fx = tables.length == 1 ? null : tables.last!;
    return WeekHistory(hour, currency, [
      for (int i = 0; i < usd.length; i++) fx == null ? usd[i] : usd[i] / fx[i],
    ]);
  }
}
