import 'dart:async';

import 'package:flutter/widgets.dart';

import 'assets.dart';
import 'fiat.dart';
import 'price_week.dart';

/// A single visible price chart. Only an active wallet or a saved token
/// sheet can supply a source. A route's lead-in never starts a second load.
class WeekView extends StatefulWidget {
  const WeekView({
    super.key,
    required this.open,
    required this.asset,
    required this.currency,
    required this.spot,
    required this.builder,
    this.token,
    this.quoteLoading = false,
    this.refresh = 0,
    this.clock = DateTime.now,
  });
  final WeekSource Function()? open;
  final Asset asset;
  final TokenSpec? token;
  final FiatCurrency currency;
  final double? spot;
  final bool quoteLoading;
  final int refresh;
  final DateTime Function() clock;
  final Widget Function(PriceWeek? week, bool loading) builder;

  @override
  State<WeekView> createState() => _WeekViewState();
}

typedef _Market = (Asset, String?, int?, FiatCurrency, int);

class _WeekViewState extends State<WeekView> {
  _Market? _key;
  final _cache = <_Market, WeekHistory>{};
  WeekHistory? _history;
  WeekSource? _request;
  Completer<WeekHistory?>? _stop;
  Timer? _timer;
  int _generation = 0;

  _Market? get market => widget.open == null
      ? null
      : (
          widget.asset,
          widget.token?.id,
          widget.token?.decimals,
          widget.currency,
          marketHour(widget.clock()),
        );

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(WeekView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.open != widget.open) {
      _cache.clear();
      _cancel();
      _key = null;
      _history = null;
    }
    _sync(retry: oldWidget.refresh != widget.refresh);
  }

  void _cancel() {
    _generation++;
    _timer?.cancel();
    _release();
  }

  void _release() {
    final source = _request;
    _request = null;
    // A source may take time to close. Release the old timeout immediately
    // on another selection, concealment or lock, even if it never replies.
    _stop?.complete(null);
    _stop = null;
    try {
      source?.close();
    } catch (_) {
      // A display-only client must not interrupt reconfiguration or lock.
    }
  }

  void _sync({bool retry = false}) {
    final key = market;
    if (key != _key) {
      _cancel();
      _key = key;
      _cache.removeWhere((k, _) => key == null || k.$5 != key.$5);
      _history = _cache[key];
    } else if (!retry || _request != null || _history != null) {
      return;
    }
    if (key == null) return;
    if (_history != null) {
      _schedule();
      return;
    }
    _timer?.cancel();
    unawaited(_fetch(key, ++_generation));
  }

  // The quotes refresh independently every minute. Re-fetch history only
  // for a new hour, a new market, or a previous failure.
  void _schedule() {
    _timer?.cancel();
    final next = 3600000 - widget.clock().millisecondsSinceEpoch % 3600000;
    final delay = _history == null && next > 60000 ? 60000 : next;
    _timer = Timer(Duration(milliseconds: delay), () {
      if (mounted) setState(() => _sync(retry: true));
    });
  }

  Future<void> _fetch(_Market key, int generation) async {
    WeekHistory? result;
    try {
      final source = _request = widget.open!();
      final stop = _stop = Completer<WeekHistory?>();
      result = await Future.any<WeekHistory?>([
        source.load(key.$1, key.$4, key.$5, token: widget.token),
        stop.future,
      ]).timeout(const Duration(seconds: 22));
    } catch (_) {
      // Price failure is local to this chart and cannot block wallet sync.
    } finally {
      if (generation == _generation) _release();
    }
    if (!mounted || generation != _generation) return;
    if (market != key) {
      setState(_sync);
      return;
    }
    setState(() {
      if (result != null &&
          result.hour == key.$5 &&
          result.currency == key.$4) {
        _history = result;
        _cache[key] = result;
      }
      _schedule();
    });
  }

  @override
  Widget build(BuildContext context) {
    final week = _history?.at(widget.clock(), widget.spot);
    return widget.builder(
      week,
      week == null &&
          widget.open != null &&
          (_request != null || (_history != null && widget.quoteLoading)),
    );
  }

  @override
  void dispose() {
    _cancel();
    _cache.clear();
    super.dispose();
  }
}
