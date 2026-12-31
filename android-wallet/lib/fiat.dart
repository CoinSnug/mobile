import 'dart:async';
import 'assets.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

/// The channel packs the currency above the six existing display options.
/// Android stores the code separately so older versions still read their flags.
enum FiatCurrency {
  usd('USD', r'$'),
  aud('AUD', r'A$'),
  eur('EUR', '€');

  const FiatCurrency(this.code, this.symbol);
  final String code, symbol;
  static const mask = 3 << 6;

  static FiatCurrency fromOptions(int options) =>
      switch ((options & mask) >> 6) {
        1 => aud,
        2 => eur,
        _ => usd,
      };
}

/// A display quote never participates in a payment. Keep the decimal as a
/// fraction so even a large satoshi count is rounded only once, at the cent.
final class _Rate {
  _Rate(this.numerator, this.denominator);
  final BigInt numerator, denominator;

  factory _Rate.parse(Object? raw) {
    if (raw is! String ||
        raw.length > 42 ||
        !RegExp(r'^[0-9]{1,10}(\.[0-9]{1,30})?$').hasMatch(raw)) {
      throw const FormatException('Invalid BTC rate');
    }
    final parts = raw.split('.');
    final n = BigInt.parse(parts.join());
    final d = BigInt.from(10).pow(parts.length == 2 ? parts.last.length : 0);
    if (n <= BigInt.zero || n > d * BigInt.from(1000000000)) {
      throw const FormatException('BTC rate out of range');
    }
    return _Rate(n, d);
  }

  String format(int sats, String symbol) {
    // sats / 100,000,000 × rate × 100 cents
    final a = BigInt.from(sats) * numerator;
    final b = denominator * BigInt.from(1000000);
    return centsText(a, b, symbol);
  }

  static String centsText(BigInt a, BigInt b, String symbol) {
    if (a > BigInt.zero && a < b) return '< ${symbol}0.01';
    final cents = (a + (b >> 1)) ~/ b;
    final digits = cents.toString().padLeft(3, '0');
    final integer = digits.substring(0, digits.length - 2);
    final grouped = integer.replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'),
      (m) => '${m[1]},',
    );
    return '$symbol$grouped.${digits.substring(digits.length - 2)}';
  }
}

/// An unrounded amount in a single currency. Denominators can include both
/// token scales and the exact FX ratio. Keep shared decimal factors once.
final class FiatAmount {
  FiatAmount(this.n, this.d) : assert(d > BigInt.zero);
  final BigInt n, d;
  static final zero = FiatAmount(BigInt.zero, BigInt.one);
  FiatAmount operator +(FiatAmount other) {
    if (other.n == BigInt.zero) return this;
    if (n == BigInt.zero) return other;
    if (d == other.d) return FiatAmount(n + other.n, d);
    final common = d.gcd(other.d);
    final factor = other.d ~/ common;
    return FiatAmount(n * factor + other.n * (d ~/ common), d * factor);
  }

  BigInt get cents {
    final rounded = (n.abs() * BigInt.from(100) + (d >> 1)) ~/ d;
    return n.isNegative ? -rounded : rounded;
  }
}

final class FiatRates {
  FiatRates._(this._rates, this._assets, this._cacheAge);
  final Map<Asset, _Rate> _assets;
  final Duration _cacheAge;
  final Map<FiatCurrency, _Rate> _rates;
  static const maxBytes = 128 * 1024;

  factory FiatRates.decode(String body, {int cacheSeconds = 0}) {
    if (cacheSeconds < 0 || cacheSeconds > 60) {
      throw const FormatException('Invalid price cache age');
    }
    if (body.length > maxBytes)
      throw const FormatException('Large price response');
    final doc = jsonDecode(body);
    final data = doc is Map ? doc['data'] : null;
    if (data is! Map || data['currency'] != 'BTC' || data['rates'] is! Map) {
      throw const FormatException('Unexpected base currency');
    }
    final raw = data['rates'] as Map;
    // The same public table quotes both fiat and native units per BTC.
    // An omitted cross-rate affects that asset alone.
    final cross = <Asset, _Rate>{};
    for (final asset in Asset.values.skip(1)) {
      try {
        cross[asset] = _Rate.parse(raw[asset.symbol]);
      } on FormatException {
        continue;
      }
    }
    return FiatRates._(
      {
        for (final currency in FiatCurrency.values)
          currency: _Rate.parse(raw[currency.code]),
      },
      cross,
      Duration(seconds: cacheSeconds),
    );
  }

  // One rounding operation for the whole wallet. Missing prices are
  // acceptable only for assets whose balance is known to be zero.
  BigInt? portfolioCents(
    Map<Asset, BigInt?> amounts,
    FiatCurrency currency, {
    FiatAmount? tokens,
  }) {
    var n = BigInt.zero;
    var d = BigInt.one;
    for (final a in Asset.values) {
      final units = amounts[a];
      if (units == null || units.isNegative) return null;
      if (units == BigInt.zero) continue;
      final cross = a == Asset.btc ? _Rate(BigInt.one, BigInt.one) : _assets[a];
      if (cross == null) return null;
      final factor = a.scale * cross.numerator;
      n = n * factor + units * cross.denominator * d;
      d *= factor;
    }
    final rate = _rates[currency]!;
    final builtIn = FiatAmount(n * rate.numerator, d * rate.denominator);
    return (builtIn + (tokens ?? FiatAmount.zero)).cents;
  }

  // UI-only subtotal. Keep unavailable holdings explicit and never report a
  // zero portfolio when all known holdings are zero and another is unknown.
  ({BigInt? cents, List<String> excluded}) pricedAssets(
    Map<Asset, BigInt?> amounts,
    FiatCurrency currency, {
    FiatAmount? tokens,
  }) {
    final excluded = <String>[];
    final included = <Asset, BigInt>{};
    for (final asset in Asset.values) {
      final n = amounts[asset];
      if (n == null ||
          n.isNegative ||
          (n > BigInt.zero &&
              asset != Asset.btc &&
              !_assets.containsKey(asset))) {
        excluded.add(asset.symbol);
        included[asset] = BigInt.zero;
      } else {
        included[asset] = n;
      }
    }
    final hasValue =
        included.values.any((n) => n > BigInt.zero) ||
        (tokens?.n ?? BigInt.zero) > BigInt.zero;
    return (
      cents: hasValue || excluded.isEmpty
          ? portfolioCents(included, currency, tokens: tokens)
          : null,
      excluded: excluded,
    );
  }

  static String money(BigInt cents, FiatCurrency currency, {BigInt? divisor}) =>
      cents.isNegative
      ? '−${_Rate.centsText(cents.abs(), divisor ?? BigInt.one, currency.symbol)}'
      : _Rate.centsText(cents, divisor ?? BigInt.one, currency.symbol);

  /// Both rates come from the same snapshot. USD quotes need no
  /// conversion when the dashboard itself uses USD.
  static (BigInt, BigInt)? tokenConversion(
    FiatRates? rates,
    FiatCurrency target, {
    required bool fromXrp,
  }) {
    if (!fromXrp && target == FiatCurrency.usd) return (BigInt.one, BigInt.one);
    final source = fromXrp
        ? rates?._assets[Asset.xrp]
        : rates?._rates[FiatCurrency.usd];
    final destination = rates?._rates[target];
    if (source == null || destination == null) return null;
    return (
      destination.numerator * source.denominator,
      destination.denominator * source.numerator,
    );
  }

  /// The dashboard sparkline uses the same fresh snapshot as the wallet.
  /// Its input is one whole asset, regardless of the user's holdings.
  double? unitPrice(Asset asset, FiatCurrency currency) {
    final quote = _rates[currency]!;
    if (asset == Asset.btc) return quote.numerator / quote.denominator;
    final cross = _assets[asset];
    if (cross == null) return null;
    return (quote.numerator * cross.denominator) /
        (quote.denominator * cross.numerator);
  }

  /// Exact display value from one snapshot. Even a fraction of a cent
  /// matters when ranking small balances on the dashboard.
  FiatAmount? holdingValue(Asset asset, BigInt units, FiatCurrency currency) {
    if (units.isNegative) return null;
    final fiat = _rates[currency]!;
    final n = units * fiat.numerator;
    final d = asset.scale * fiat.denominator;
    if (asset == Asset.btc) return FiatAmount(n, d);
    final cross = _assets[asset];
    if (cross == null) return null;
    return FiatAmount(n * cross.denominator, d * cross.numerator);
  }

  String? nativeValue(Asset asset, BigInt units, FiatCurrency currency) {
    if (asset == Asset.btc) return null;
    final value = holdingValue(asset, units, currency);
    if (value == null) return null;
    return _Rate.centsText(
      value.n * BigInt.from(100),
      value.d,
      currency.symbol,
    );
  }

  String format(int satoshis, FiatCurrency currency) {
    RangeError.checkValueInInterval(satoshis, 0, 2100000000000000, 'satoshis');
    return _rates[currency]!.format(satoshis, currency.symbol);
  }
}

/// No wallet context or selected currency is accepted by the transport.
abstract interface class FiatSource {
  Future<FiatRates> read();
  void close();
}

/// A short-lived HTTPS client, independent of the wallet and fee clients.
final class CoinbaseRates implements FiatSource {
  static final endpoint = Uri.https(
    'api.coinbase.com',
    '/v2/exchange-rates',
    const {'currency': 'BTC'},
  );
  final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    ..autoUncompress = false;

  @override
  Future<FiatRates> read() async {
    final request = await _client.getUrl(endpoint);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    final response = await request.close();
    final age = int.tryParse(response.headers.value('age') ?? '0') ?? -1;
    if (response.statusCode != HttpStatus.ok ||
        response.headers.contentType?.mimeType != 'application/json' ||
        response.contentLength > FiatRates.maxBytes ||
        age < 0 ||
        age > 60) {
      throw const FormatException('Price response unavailable');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > FiatRates.maxBytes)
        throw const FormatException('Large price response');
      bytes.add(chunk);
    }
    return FiatRates.decode(utf8.decode(bytes.takeBytes()), cacheSeconds: age);
  }

  @override
  void close() => _client.close(force: true);
}

/// One per authenticated session. Public prices can be reused after a quick
/// tab change. No valuation, balance or address is stored in the feed.
final class FiatFeed {
  FiatFeed(this._open, this._changed);
  final FiatSource Function() _open;
  final void Function() _changed;
  static const refreshInterval = Duration(minutes: 1);
  static const maximumAge = Duration(seconds: 90);
  static const requestLimit = Duration(seconds: 10);
  Timer? _refresh, _expiry, _pullDelay;
  FiatSource? _pending;
  FiatRates? _rates;
  FiatRates? get rates => _rates;
  bool get loading => _pending != null;
  // A cancelled request can still be waiting out the tab-switch cooldown.
  // A completed failure leaves the normal refresh timer active, so callers
  // can use their unpriced fallback immediately.
  bool get awaitingRates =>
      _visible && _rates == null && (loading || _refresh?.isActive != true);
  bool _visible = false, _closed = false;
  int _generation = 0;

  void _release() {
    final client = _pending;
    _pending = null;
    try {
      client?.close();
    } catch (_) {
      // Quote cleanup must not interrupt hiding balances or locking.
    }
  }

  void show(bool visible) {
    if (_closed || _visible == visible) return;
    _visible = visible;
    if (!visible) {
      if (_pending != null) {
        ++_generation;
        _release();
        _refresh?.cancel();
      }
      return;
    }
    if (_refresh?.isActive != true) pull();
  }

  void pull() {
    if (_visible && _pullDelay?.isActive != true) unawaited(_fetch());
  }

  Future<void> _fetch() async {
    if (_closed || !_visible || _pending != null) return;
    final generation = ++_generation;
    _pullDelay?.cancel();
    _pullDelay = Timer(const Duration(seconds: 10), () {
      _pullDelay = null;
      // A quick tab switch can cancel an in-flight request. Wait out the
      // same cooldown before reopening it, even if the user taps repeatedly.
      if (_visible && _refresh?.isActive != true) unawaited(_fetch());
    });
    _refresh?.cancel();
    _refresh = Timer(refreshInterval, () {
      if (_visible) unawaited(_fetch());
    });
    FiatRates? fresh;
    try {
      final client = _pending = _open();
      fresh = await client.read().timeout(requestLimit);
    } catch (_) {
      // An unavailable price must never affect wallet connectivity, history,
      // fee estimates or payment review. The previous quote still expires.
    } finally {
      if (_generation == generation) _release();
    }
    if (_closed || !_visible || _generation != generation) return;
    if (fresh == null) {
      // The first graph can now finish even if there is no live quote.
      if (_rates == null) _changed();
      return;
    }
    _rates = fresh;
    _expiry?.cancel();
    _expiry = Timer(maximumAge - fresh._cacheAge, () {
      _rates = null;
      if (_visible && !_closed) _changed();
    });
    _changed();
  }

  void close() {
    _closed = true;
    _visible = false;
    ++_generation;
    _rates = null;
    _release();
    _refresh?.cancel();
    _expiry?.cancel();
    _pullDelay?.cancel();
  }
}
