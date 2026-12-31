import 'dart:async';
import 'package:flutter/foundation.dart';
import 'assets.dart';
import 'fiat.dart';
import 'native_rpc.dart' show EtherReading;
import 'native_session.dart' show NativeSession;
import 'portfolio.dart' show NetworkLog;
import 'portfolio_prices.dart';
import 'token_market_history.dart';
import 'token_session.dart';

/// Display state for one online unlock. No live total, signing inputs or
/// widget references survive in this cache. Closing the wallet cancels it.
final class ActivitySession extends ChangeNotifier {
  final ether = <String, ({EtherReading value, DateTime at})>{};
  final extraPages = <String, int>{};
  final memory = ChartMemory();
  Timer? _deadline, _warnings, _returnCooldown;
  bool _closed = false, expired = false, warningsDue = false;
  (int, FiatCurrency, String)? displayed;

  // Both timers belong to this unlock, even if the first Activity frame
  // is rendered after one or both deadlines have already passed.
  void _startClock() {
    _deadline = Timer(const Duration(seconds: 5), () {
      expired = true;
      notifyListeners();
    });
    _warnings = Timer(const Duration(seconds: 10), () {
      warningsDue = true;
      notifyListeners();
    });
  }

  void _cooldown() {
    _returnCooldown = Timer(const Duration(seconds: 15), () {});
  }

  // Start only once, after the online gate and the user's visibility choice.
  // The dashboard already requests Bitcoin history and restores saved rows.
  void prepareHistory(NativeSession session) {
    if (_closed || !session.connected || _deadline != null) return;
    _startClock();
    _cooldown();
    for (final network in NativeSession.historyNetworks) {
      unawaited(_prepareLog(session, session.logFor(network)));
    }
  }

  final _preparing = <NetworkLog>{};
  bool preparing(NetworkLog log) => _preparing.contains(log);

  Future<void> _prepareLog(NativeSession session, NetworkLog log) async {
    bool active() => !_closed && session.connected;
    final cutoff =
        (utcDay(DateTime.now()) - session.activityDays) * secondsPerDay;
    Future<void> read({bool beyond = false}) => log.load(
      read: (cursor) => session.historyPage(log.network, cursor),
      active: active,
      changed: notifyListeners,
      cutoff: cutoff,
      refreshHead: !beyond,
      auto: !beyond,
      older: beyond,
      skipGap: beyond,
    );
    _preparing.add(log);
    try {
      await read();
      // Match the first foreground read's bounded step past an index gap.
      // Preserve the failed cursor for the network-specific Retry action.
      if (active() &&
          log.network != Asset.sol &&
          log.canSkipGap &&
          !log.busy &&
          !log.unavailable) {
        await read(beyond: true);
      }
    } finally {
      _preparing.remove(log);
    }
  }

  bool enter() {
    if (_closed) return false;
    if (_deadline == null) {
      _startClock();
      return true;
    }
    // Reuse a fresh preload and any outstanding requests. A later visit
    // checks heads quietly without discarding the current timeline.
    if (_returnCooldown?.isActive == true) return false;
    _cooldown();
    return true;
  }

  void preparePrices(FiatCurrency currency, MarketHistory Function() open) {
    final scope = (utcDay(DateTime.now()), currency);
    if (_closed || (_scope == scope && (pricing || checked != null))) return;
    unawaited(loadPrices(currency, open));
  }

  ClosingPrices? prices;
  DateTime? checked;
  MarketHistory? _source;
  (int, FiatCurrency)? _scope;
  Future<void>? _pending;
  bool get pricing => _source != null;

  Future<void> loadPrices(
    FiatCurrency currency,
    MarketHistory Function() open,
  ) {
    if (_closed) return Future.value();
    final day = utcDay(DateTime.now());
    final key = (day, currency);
    if (_scope != key) {
      _stopPrices();
      prices = null;
      checked = null;
      _scope = key;
    }
    return _pending ??= _load(open(), day, currency);
  }

  Future<void> _load(
    MarketHistory source,
    int day,
    FiatCurrency currency,
  ) async {
    _source = source;
    bool current(ClosingPrices result) =>
        !_closed &&
        identical(source, _source) &&
        result.today == day &&
        result.currency == currency &&
        utcDay(DateTime.now()) == day;
    try {
      final result = await source.loadProgressively(currency, day, (snapshot) {
        if (!current(snapshot)) return;
        prices = snapshot.preserving(prices);
        if (expired || displayed != null) notifyListeners();
      });
      if (current(result)) {
        prices = result.preserving(prices);
        checked = DateTime.now();
      }
    } catch (_) {
      // A missing feed never replaces an already known daily close.
    } finally {
      if (identical(_source, source)) {
        _stopPrices();
        notifyListeners();
      }
    }
  }

  void _stopPrices() {
    final source = _source;
    _source = null;
    _pending = null;
    source?.close();
  }

  TokenMarketHistory? _tokenSource;
  Timer? _batch;
  String? _tokenIdentity;
  int? _tokenDay;
  Map<String, Map<int, BigInt>> _closes = const {};
  Map<String, Map<int, BigInt>> closes(int day) =>
      day == _tokenDay ? _closes : const {};
  bool get pricingTokens => _batch != null || _tokenSource != null;

  void _stopTokens() {
    _batch?.cancel();
    _batch = null;
    final source = _tokenSource;
    _tokenSource = null;
    source?.close();
  }

  void pausePrices() {
    _stopPrices();
    _stopTokens();
    _tokenIdentity = null;
  }

  // Coalesce arriving balances. The same token identifiers, decimals and
  // UTC date must still be active before accepting a late result.
  void syncTokens(
    TokenSession watch,
    TokenMarketHistory Function() open, {
    bool refresh = false,
  }) {
    if (_closed) return;
    if (!watch.connected || !watch.ready || watch.tokens.isEmpty) {
      _stopTokens();
      _tokenIdentity = null;
      _closes = const {};
      return;
    }
    final specs = watch.tokens.map(watch.spec).whereType<TokenSpec>().toList();
    final day = utcDay(DateTime.now());
    String identity(Iterable<TokenSpec> assets) =>
        [for (final t in assets) '${t.id}/${t.symbol}/${t.decimals}'].join('|');
    final key = identity(specs);
    final changed = key != _tokenIdentity || day != _tokenDay;
    if (!changed && (!refresh || pricingTokens)) return;
    if (changed) {
      _stopTokens();
      _closes = const {};
    }
    _tokenIdentity = key;
    _tokenDay = day;
    if (specs.isEmpty) return;
    bool current() =>
        !_closed &&
        watch.connected &&
        watch.ready &&
        day == utcDay(DateTime.now()) &&
        key == identity(watch.tokens.map(watch.spec).whereType<TokenSpec>());
    _batch = Timer(const Duration(milliseconds: 180), () async {
      _batch = null;
      if (!current()) return;
      final source = _tokenSource = open();
      try {
        final fresh = await source
            .load(specs, day)
            .timeout(const Duration(seconds: 35));
        if (source != _tokenSource || !current()) return;
        _closes = {
          for (final t in specs) t.id: {...?_closes[t.id], ...?fresh[t.id]},
        };
      } catch (_) {
        // Live token quotes remain independent from daily prices.
      } finally {
        if (source == _tokenSource) {
          _stopTokens();
          notifyListeners();
        }
      }
    });
  }

  @override
  void dispose() {
    _closed = true;
    _deadline?.cancel();
    _warnings?.cancel();
    _preparing.clear();
    _returnCooldown?.cancel();
    pausePrices();
    prices = null;
    _closes = const {};
    checked = null;
    displayed = null;
    memory.clear();
    ether.clear();
    extraPages.clear();
    super.dispose();
  }
}
