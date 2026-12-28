import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'assets.dart';
import 'explorer_json.dart' show explorerJson;
import 'native_rpc.dart' show WatchedToken;

/// USD per whole token in units of 10^-18. Keys are canonical token IDs
/// and closed UTC day numbers. Missing observations remain missing.
abstract interface class TokenMarketHistory {
  Future<Map<String, Map<int, BigInt>>> load(List<TokenSpec> tokens, int today);
  void close();
}

typedef TokenHistoryRequest = Future<Object?> Function(Uri url);

/// Only public token identifiers and the same 90-day range for every wallet
/// go to DefiLlama. There is no wallet address, balance, label or transaction.
final class PublicTokenHistory implements TokenMarketHistory {
  PublicTokenHistory({TokenHistoryRequest? request}) : _fixture = request;

  static const _day = 86400;
  static const _days = 90;
  static const _perBatch = 5; // 450 samples, below the 500-point API limit.
  static const _limit = 96 * 1024;
  static final _ceiling = BigInt.from(10).pow(30);
  static final _numeric = RegExp(r'^(\d+)(?:\.(\d+))?(?:[eE]([+-]?\d{1,3}))?$');
  final TokenHistoryRequest? _fixture;
  final _stop = Completer<Object?>();
  final _clients = <HttpClient>{};

  @override
  void close() {
    if (_stop.isCompleted) return;
    _stop.complete(null);
    for (final client in _clients) {
      client.close(force: true);
    }
    _clients.clear();
  }

  static String? marketKey(TokenSpec t) {
    if (t.decimals < 0 ||
        t.decimals > 255 ||
        (t.network == Asset.xrp ? t.decimals != 96 : t.currency.isNotEmpty)) {
      return null;
    }
    // Revalidate the exact identifier. The user's display label is irrelevant.
    try {
      final checked = WatchedToken.parse(
        network: t.network,
        address: t.address,
        symbol: 'T',
        currency: t.currency,
      );
      if (checked.currency != t.currency ||
          checked.address != t.address &&
              !(t.network.evm &&
                  checked.address.toLowerCase() == t.address.toLowerCase())) {
        return null;
      }
      switch (t.network) {
        case Asset.eth:
          return 'ethereum:' + checked.address.toLowerCase();
        case Asset.bnb:
          return 'bsc:' + checked.address.toLowerCase();
        case Asset.sol:
          return 'solana:' + checked.address;
        case Asset.xrp:
          // Encode the three case-sensitive ISO bytes into the same 160-bit
          // wire format as a nonstandard issued currency. No punctuation or
          // user-provided separators can become part of the request path.
          final code = checked.currency.length == 3
              ? '0' * 24 +
                    checked.currency.codeUnits
                        .map((b) => b.toRadixString(16).padLeft(2, '0'))
                        .join()
                        .toUpperCase() +
                    '0' * 10
              : checked.currency;
          return 'ripple:' + code + '.' + checked.address;
        default:
          return null;
      }
    } on FormatException {
      return null;
    } on NativeError {
      return null;
    }
  }

  static BigInt? _price(Object? raw) {
    if (raw is! String && raw is! num) return null;
    final text = raw.toString();
    if (text.length > 64) return null;
    final parts = _numeric.firstMatch(text);
    if (parts == null) return null;
    final fraction = parts[2] ?? '';
    final power = 18 + int.parse(parts[3] ?? '0') - fraction.length;
    if (power < -64 || power > 30) return null;
    final digits = BigInt.parse(parts[1]! + fraction);
    final factor = BigInt.from(10).pow(power.abs());
    final value = power >= 0
        ? digits * factor
        : (digits + (factor >> 1)) ~/ factor;
    return value > BigInt.zero && value <= _ceiling ? value : null;
  }

  static Map<int, BigInt> _series(TokenSpec t, Object? item, int today) {
    if (item is! Map) return {};
    final score = item['confidence'],
        decimals = item['decimals'],
        rows = item['prices'];
    if (score is! num ||
        !score.isFinite ||
        score < .8 ||
        score > 1 ||
        decimals is! int ||
        decimals < 0 ||
        decimals > 255 ||
        // XRPL issues have variable precision. The local scale of 96 is
        // only for internal accounting, not an on-chain decimal count.
        (t.network != Asset.xrp && t.decimals != decimals) ||
        rows is! List ||
        rows.length > _days)
      return {};
    final table = <int, BigInt>{};
    final seen = <int>{};
    for (final row in rows) {
      if (row is! Map) continue;
      final time = row['timestamp'];
      if (time is! int ||
          time < (today - _days + 1) * _day - 300 ||
          time > today * _day + 300)
        continue;
      // A market sample near the following UTC midnight closes this day.
      // Sources can report observations a few minutes either side of it.
      final boundary = (time + 300) ~/ _day;
      if ((time - boundary * _day).abs() > 300) continue;
      final day = boundary - 1;
      if (!seen.add(day)) {
        table.remove(day);
        continue;
      }
      final price = _price(row['price']);
      if (price != null) table[day] = price;
    }
    return table;
  }

  Future<Object?> _request(Uri url) async {
    if (_stop.isCompleted) return null;
    HttpClient? client;
    try {
      Future<Object?> fetch() async {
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
        final response = await req.close();
        if (response.statusCode != 200 ||
            response.headers.contentType?.mimeType != 'application/json' ||
            response.contentLength > _limit)
          return null;
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response) {
          if (_stop.isCompleted || bytes.length + chunk.length > _limit)
            return null;
          bytes.add(chunk);
        }
        if (response.contentLength >= 0 &&
            response.contentLength != bytes.length)
          return null;
        return explorerJson(bytes.takeBytes());
      }

      return await Future.any([
        fetch(),
        _stop.future,
      ]).timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    } finally {
      final current = client;
      if (current != null && _clients.remove(current))
        current.close(force: true);
    }
  }

  @override
  Future<Map<String, Map<int, BigInt>>> load(
    List<TokenSpec> tokens,
    int today,
  ) async {
    if (_stop.isCompleted ||
        tokens.isEmpty ||
        tokens.length > 32 ||
        today < _days ||
        today > 1000000)
      return {};
    final requests = <String, TokenSpec>{};
    final conflicts = <String>{};
    for (final t in tokens) {
      final key = marketKey(t);
      if (key == null) continue;
      final other = requests[key];
      if (other != null && (other.id != t.id || other.decimals != t.decimals)) {
        conflicts.add(key);
      }
      requests[key] = t;
    }
    requests.removeWhere((key, _) => conflicts.contains(key));
    final keys = requests.keys.toList();
    final results = <String, Map<int, BigInt>>{};
    var next = 0;
    Future<void> worker() async {
      while (!_stop.isCompleted && next < keys.length) {
        final group = keys.skip(next).take(_perBatch).toList();
        next += _perBatch;
        final url = Uri.https('coins.llama.fi', '/chart/' + group.join(','), {
          'start': ((today - _days + 1) * _day).toString(),
          'span': _days.toString(),
          'period': '1d',
        });
        final response = await _request(url);
        if (_stop.isCompleted) return;
        final coins = response is Map ? response['coins'] : null;
        if (coins is! Map) continue;
        for (final key in group) {
          final token = requests[key]!;
          final prices = _series(token, coins[key], today);
          if (prices.isNotEmpty) results[token.id] = prices;
        }
      }
    }

    await Future.wait([worker(), worker(), worker()]);
    return _stop.isCompleted ? {} : results;
  }
}
