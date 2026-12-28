import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'assets.dart';
import 'explorer_json.dart';
import 'fiat.dart';
import 'native_rpc.dart' show TokenReading, WatchedToken;

/// Only market identifiers reach the price services. Amounts are multiplied
/// locally, before the dashboard's eight-place display limit is applied.
abstract interface class TokenPriceSource {
  Future<void> read(
    List<WatchedToken> tokens,
    void Function(TokenQuote) accept,
  );
  void close();
}

final class TokenQuote {
  TokenQuote._(this.id, this._price, this.source, this.decimals, this._inXrp);
  final String id, source;
  final _Fraction _price;
  final int? decimals;
  final bool _inXrp;

  /// A chart must never pair two different tokens sharing a ticker.
  double? unitPrice(TokenSpec token, FiatRates? rates, FiatCurrency currency) {
    if (token.id != id || (decimals != null && token.decimals != decimals)) {
      return null;
    }
    final fx = FiatRates.tokenConversion(rates, currency, fromXrp: _inXrp);
    if (fx == null) return null;
    return (_price.n * fx.$1) / (_price.d * fx.$2);
  }

  /// The dashboard and Activity must agree even for sub-cent balances.
  FiatAmount? amount(
    TokenReading reading,
    FiatRates? rates,
    FiatCurrency currency,
  ) {
    if (decimals != null && decimals != reading.decimals) return null;
    final fx = FiatRates.tokenConversion(rates, currency, fromXrp: _inXrp);
    if (fx == null) return null;
    final raw = reading.amount;
    if (raw.length > 360 || !RegExp(r'^-?[0-9]+(?:\.[0-9]+)?$').hasMatch(raw))
      return null;
    final negative = raw.startsWith('-');
    if (negative && !_inXrp) return null;
    final parts = (negative ? raw.substring(1) : raw).split('.');
    final scale = parts.length == 2 ? parts.last.length : 0;
    final n = BigInt.parse(parts.join()) * _price.n * fx.$1;
    final d = BigInt.from(10).pow(scale) * _price.d * fx.$2;
    return FiatAmount(negative ? -n : n, d);
  }

  String? value(TokenReading reading, FiatRates? rates, FiatCurrency currency) {
    final quote = amount(reading, rates, currency);
    if (quote == null) return null;
    final cents = quote.n * BigInt.from(100);
    if (cents.isNegative && cents.abs() < quote.d) {
      return '> −${currency.symbol}0.01';
    }
    return FiatRates.money(cents, currency, divisor: quote.d);
  }
}

final class _Fraction {
  _Fraction(this.n, this.d);
  final BigInt n, d;

  static _Fraction? price(Object? raw) {
    if (raw is! num && raw is! String) return null;
    final s = raw.toString();
    if (s.length > 64) return null;
    final match = RegExp(
      r'^(\d+)(?:\.(\d+))?(?:[eE]([+-]?\d{1,3}))?$',
    ).firstMatch(s);
    if (match == null) return null;
    final digits = match[2] ?? '';
    final scale = digits.length - int.parse(match[3] ?? '0');
    if (scale.abs() > 110) return null;
    final ten = BigInt.from(10);
    final n =
        BigInt.parse(match[1]! + digits) *
        (scale < 0 ? ten.pow(-scale) : BigInt.one);
    final d = scale > 0 ? ten.pow(scale) : BigInt.one;
    if (n <= BigInt.zero || n > d * BigInt.from(1000000000000)) return null;
    return _Fraction(n, d);
  }
}

typedef MarketRequest =
    Future<Object?> Function(Uri url, Map<String, Object?>? body);

/// A market response is independent of the RPC clients used for payments.
/// A missing price never implies a zero balance or a stablecoin peg.
final class PublicTokenPrices implements TokenPriceSource {
  PublicTokenPrices({MarketRequest? request, DateTime Function()? clock})
    : _fixture = request,
      _clock = clock ?? DateTime.now;

  final MarketRequest? _fixture;
  final DateTime Function() _clock;
  bool _closed = false;
  final _clients = <HttpClient>{};
  static const _maxBytes = 512 * 1024;

  Future<Object?> _request(Uri url, [Map<String, Object?>? body]) async {
    if (_closed) return null;
    HttpClient? client;
    try {
      if (_fixture != null) return await _fixture(url, body);
      final http = client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 4)
        ..autoUncompress = false;
      _clients.add(http);
      Future<Object?> fetch() async {
        final req = await http.openUrl(body == null ? 'GET' : 'POST', url);
        if (_closed) return null;
        req.followRedirects = false;
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');
        req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.add(utf8.encode(jsonEncode(body)));
        }
        final response = await req.close();
        final age = int.tryParse(response.headers.value('age') ?? '0') ?? -1;
        if (response.statusCode != 200 ||
            age < 0 ||
            age > 90 ||
            response.contentLength > _maxBytes)
          return null;
        final bytes = BytesBuilder(copy: false);
        await for (final part in response) {
          if (_closed || bytes.length + part.length > _maxBytes) return null;
          bytes.add(part);
        }
        return explorerJson(bytes.takeBytes());
      }

      return await fetch().timeout(const Duration(seconds: 7));
    } catch (_) {
      return null;
    } finally {
      if (client != null) {
        _clients.remove(client);
        client.close(force: true);
      }
    }
  }

  @override
  void close() {
    _closed = true;
    for (final c in _clients) {
      c.close(force: true);
    }
    _clients.clear();
  }

  static String _chain(Asset a) => switch (a) {
    Asset.eth => 'ethereum',
    Asset.bnb => 'bsc',
    Asset.sol => 'solana',
    _ => throw const FormatException(),
  };
  static String _address(WatchedToken t) =>
      t.network.evm ? t.address.toLowerCase() : t.address;

  @override
  Future<void> read(
    List<WatchedToken> tokens,
    void Function(TokenQuote) accept,
  ) async {
    if (_closed || tokens.isEmpty || tokens.length > 32) return;
    final contracts = tokens.where((t) => t.network != Asset.xrp).toList();
    final issued = tokens.where((t) => t.network == Asset.xrp).iterator;
    Future<void> books() async {
      while (!_closed && issued.moveNext()) {
        final quote = await _book(issued.current);
        if (!_closed && quote != null) accept(quote);
      }
    }

    await Future.wait([
      if (contracts.isNotEmpty) _contracts(contracts, accept),
      if (contracts.length < tokens.length) ...[books(), books()],
    ]);
  }

  Future<void> _contracts(
    List<WatchedToken> tokens,
    void Function(TokenQuote) accept,
  ) async {
    final missing = <Asset, List<WatchedToken>>{};
    for (var start = 0; start < tokens.length && !_closed; start += 16) {
      final keys = {
        for (final t in tokens.skip(start).take(16))
          '${_chain(t.network)}:${_address(t)}': t,
      };
      final data = await _request(
        Uri.https('coins.llama.fi', '/prices/current/${keys.keys.join(",")}'),
      );
      if (_closed) return;
      final rows = data is Map ? data['coins'] : null;
      final now = _clock().millisecondsSinceEpoch ~/ 1000;
      for (final e in keys.entries) {
        if (_closed) return;
        final item = rows is Map ? rows[e.key] : null;
        if (item is Map) {
          final time = item['timestamp'],
              score = item['confidence'],
              decimals = item['decimals'];
          final price = _Fraction.price(item['price']);
          if (time is int &&
              time >= now - 900 &&
              time <= now + 60 &&
              score is num &&
              score.isFinite &&
              score >= .8 &&
              score <= 1 &&
              decimals is int &&
              decimals >= 0 &&
              decimals <= 255 &&
              price != null) {
            accept(
              TokenQuote._(e.value.id, price, 'DefiLlama', decimals, false),
            );
            continue;
          }
        }
        (missing[e.value.network] ??= []).add(e.value);
      }
    }
    await Future.wait([
      for (final list in missing.values) _pools(list, accept),
    ]);
  }

  // Restrict the fallback to a liquid, active market with this exact base
  // token. The USD price in that response never belongs to the quote asset.
  Future<void> _pools(
    List<WatchedToken> tokens,
    void Function(TokenQuote) accept,
  ) async {
    final a = tokens.first.network;
    final chain = _chain(a);
    for (var start = 0; start < tokens.length && !_closed; start += 16) {
      final group = tokens.skip(start).take(16);
      final url = Uri.https(
        'api.dexscreener.com',
        '/tokens/v1/$chain/${group.map(_address).join(",")}',
      );
      final rows = await _request(url);
      if (_closed || rows is! List || rows.length > 500) continue;
      for (final t in group) {
        if (_closed) return;
        num best = 0;
        _Fraction? price;
        for (final row in rows) {
          if (row is! Map || row['chainId'] != chain) continue;
          final base = row['baseToken'],
              volume = row['volume'],
              pool = row['liquidity'];
          if (base is! Map || volume is! Map || pool is! Map) continue;
          final address = base['address'],
              usd = pool['usd'],
              daily = volume['h24'];
          if (address is! String ||
              (a.evm ? address.toLowerCase() : address) != _address(t) ||
              usd is! num ||
              !usd.isFinite ||
              usd < 100000 ||
              usd <= best ||
              daily is! num ||
              !daily.isFinite ||
              daily < 10000)
            continue;
          final p = _Fraction.price(row['priceUsd']);
          if (p != null) {
            best = usd;
            price = p;
          }
        }
        if (price != null)
          accept(TokenQuote._(t.id, price, 'DEX Screener', null, false));
      }
    }
  }

  Future<TokenQuote?> _book(WatchedToken t) async {
    final token = {'currency': t.currency, 'issuer': t.address};
    const xrp = {'currency': 'XRP'};
    Future<Map?> side(bool bid, [String? hash]) async {
      final response = await _request(
        Uri.parse('https://s1.ripple.com:51234/'),
        {
          'method': 'book_offers',
          'params': [
            {
              if (hash == null)
                'ledger_index': 'validated'
              else
                'ledger_hash': hash,
              'taker_gets': bid ? xrp : token,
              'taker_pays': bid ? token : xrp,
              'limit': 15,
            },
          ],
        },
      );
      final r = response is Map ? response['result'] : null;
      if (r is! Map ||
          r['status'] != 'success' ||
          (r.containsKey('validated') && r['validated'] != true) ||
          r['ledger_index'] is! int ||
          (r['ledger_index'] as int) <= 0 ||
          r['ledger_hash'] is! String ||
          !RegExp(r'^[A-F0-9]{64}$').hasMatch(r['ledger_hash']) ||
          (hash != null && r['ledger_hash'] != hash))
        return null;
      return r;
    }

    final bids = await side(true);
    if (bids == null || _closed) return null;
    final bid = _depth(t, bids['offers'], true);
    if (bid == null) return null;
    final asks = await side(false, bids['ledger_hash']);
    if (asks == null || asks['ledger_index'] != bids['ledger_index'])
      return null;
    final ask = _depth(t, asks['offers'], false);
    if (ask == null) return null;
    final left = bid.n * ask.d, right = ask.n * bid.d;
    if (left > right || right * BigInt.from(100) > left * BigInt.from(105))
      return null;
    return TokenQuote._(
      t.id,
      _Fraction(left + right, BigInt.two * bid.d * ask.d),
      'XRP Ledger',
      null,
      true,
    );
  }

  // Use the marginal price at five funded XRP on each side of the same
  // validated ledger. A tiny top-of-book offer alone cannot set a price.
  _Fraction? _depth(WatchedToken token, Object? offers, bool bid) {
    if (offers is! List || offers.length > 15) return null;
    var depth = BigInt.zero;
    for (final o in offers) {
      if (o is! Map || o['LedgerEntryType'] != 'Offer') return null;
      final funded =
          o.containsKey('taker_gets_funded') ||
          o.containsKey('taker_pays_funded');
      final gets = o[funded ? 'taker_gets_funded' : 'TakerGets'];
      final pays = o[funded ? 'taker_pays_funded' : 'TakerPays'];
      final issued = bid ? pays : gets, drops = bid ? gets : pays;
      if (issued is! Map ||
          issued['issuer'] != token.address ||
          issued['currency'] != token.currency ||
          drops is! String ||
          !RegExp(r'^\d{1,18}$').hasMatch(drops))
        return null;
      if (funded) {
        final nominal = o[bid ? 'TakerPays' : 'TakerGets'];
        if (nominal is! Map ||
            nominal['issuer'] != token.address ||
            nominal['currency'] != token.currency)
          return null;
      }
      final units = _Fraction.price(issued['value']);
      final x = BigInt.parse(drops);
      if (x == BigInt.zero) continue;
      if (units == null) return null;
      depth += x;
      if (depth >= BigInt.from(5000000)) {
        return _Fraction(x * units.d, units.n * BigInt.from(1000000));
      }
    }
    return null;
  }
}

/// Shared by the unlocked dashboard and Activity. Concealment, leaving
/// both views or locking cancels requests, timers and previous quotes.
final class TokenPriceFeed {
  TokenPriceFeed(this._open, this._changed);
  final TokenPriceSource Function() _open;
  final void Function() _changed;
  final _quotes = <String, TokenQuote>{};
  final _expiry = <String, Timer>{};
  List<WatchedToken> _tokens = const [];
  TokenPriceSource? _pending;
  Completer<void>? _stop;

  void _cancel() {
    final stop = _stop;
    final client = _pending;
    _stop = null;
    _pending = null;
    stop?.complete();
    try {
      client?.close();
    } catch (_) {
      // A failed price connection must not interrupt dashboard teardown.
    }
  }

  Timer? _refresh, _cooldown;
  bool _closed = false;
  TokenQuote? quote(WatchedToken token) => _quotes[token.id];
  bool get loading => _pending != null;
  // The dashboard can display each quote as it arrives. The portfolio
  // curve needs a single coherent end point for a multi-quote refresh.
  bool get chartWaiting =>
      loading && (_tokens.length > 1 || _quotes.length < _tokens.length);

  void track(List<WatchedToken> tokens) {
    if (_closed || identical(tokens, _tokens)) return;
    _tokens = tokens;
    _cancel();
    final ids = {for (final t in tokens) t.id};
    for (final id in _quotes.keys.toList()) {
      if (!ids.contains(id)) {
        _quotes.remove(id);
        _expiry.remove(id)?.cancel();
      }
    }
    _refresh?.cancel();
    _cooldown?.cancel();
    if (tokens.isNotEmpty) pull();
  }

  void pull() {
    if (_closed ||
        _pending != null ||
        _tokens.isEmpty ||
        _cooldown?.isActive == true)
      return;
    _refresh?.cancel();
    _refresh = Timer(const Duration(minutes: 1), pull);
    _cooldown = Timer(const Duration(seconds: 10), () {});
    unawaited(_fetch());
  }

  Future<void> _fetch() async {
    final stop = _stop = Completer<void>();
    try {
      final src = _pending = _open();
      final ids = {for (final t in _tokens) t.id};
      await Future.any<void>([
        stop.future,
        src.read(_tokens, (q) {
          if (_closed || _stop != stop || !ids.contains(q.id)) return;
          _quotes[q.id] = q;
          _expiry.remove(q.id)?.cancel();
          _expiry[q.id] = Timer(const Duration(seconds: 90), () {
            _quotes.remove(q.id);
            _expiry.remove(q.id);
            if (!_closed) _changed();
          });
          _changed();
        }),
      ]).timeout(const Duration(seconds: 45));
    } catch (_) {
      // Never turn a quote failure into a failed wallet refresh.
    } finally {
      if (_stop == stop) {
        _cancel();
        if (!_closed && (_tokens.length > 1 || _quotes.length < _tokens.length))
          _changed();
      }
    }
  }

  void close() {
    _closed = true;
    _refresh?.cancel();
    _cooldown?.cancel();
    _cancel();
    for (final timer in _expiry.values) {
      timer.cancel();
    }
    _expiry.clear();
    _quotes.clear();
    _tokens = const [];
  }
}
