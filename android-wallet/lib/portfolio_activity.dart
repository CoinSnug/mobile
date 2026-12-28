import 'dart:async';
import 'dart:ui' as ui;

import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';

import 'asset_rows.dart';
import 'assets.dart';
import 'bitcoin_activity.dart' show BitcoinActivity;
import 'bitcoin_results.dart';
import 'bitcoin_recovery.dart';
import 'fiat.dart';
import 'finish.dart';
import 'native_session.dart';
import 'native_rpc.dart'
    show NativeRpc, TokenHistory, EtherActivity, EtherReading;
import 'portfolio.dart';
import 'portfolio_graph.dart';
import 'portfolio_prices.dart';
import 'token_market_history.dart';
import 'token_portfolio.dart';
import 'token_prices.dart';

part 'activity_feed.dart';
part 'activity_sheet.dart';
part 'activity_ether.dart';
part 'activity_recovery.dart';

class PortfolioActivity extends StatefulWidget {
  const PortfolioActivity({
    super.key,
    required this.bitcoin,
    this.bitcoinInfo,
    this.cancelPayment,
    this.bitcoinReturns = const {},
    this.reviewReturn,
    this.submitReturn,
    required this.session,
    required this.btc,
    required this.adjusted,
    required this.currency,
    required this.rates,
    required this.refresh,
    this.openMarket = MarketHistory.new,
    this.openTokenMarket = PublicTokenHistory.new,
    this.tokenPrices,
    this.waitingForBalances = false,
  });
  final BitcoinResults bitcoin;
  final Map<String, String> bitcoinReturns;
  final ReturnReview? reviewReturn;
  final ReturnSubmit? submitReturn;
  final Future<void> Function(CancellationQuote, bool Function())?
  cancelPayment;
  final BitcoinActivity? Function(String id)? bitcoinInfo;
  final NativeSession session;
  final int? btc, adjusted;
  final FiatCurrency currency;
  final FiatRates? rates;
  final Future<void> Function() refresh;
  final MarketHistory Function() openMarket;
  final TokenMarketHistory Function() openTokenMarket;
  final TokenPriceFeed? tokenPrices;
  final bool waitingForBalances;
  @override
  State<PortfolioActivity> createState() => PortfolioActivityState();
}

const _muted = TextStyle(
  fontFamily: 'DMSans',
  color: Snug.muted,
  fontSize: 13,
  height: 1.36,
  fontWeight: FontWeight.w500,
);
const _number = TextStyle(
  fontFamily: 'SnugFigures',
  fontFamilyFallback: ['DMSans'],
  fontWeight: FontWeight.bold,
  fontFeatures: [FontFeature.tabularFigures()],
  fontSize: 15,
  color: Snug.ink,
  height: 1.25,
);

class PortfolioActivityState extends State<PortfolioActivity>
    with SingleTickerProviderStateMixin {
  final logs = <Asset, NetworkLog>{};

  void _listenTokens(NativeSession session, bool attach) {
    if (attach) {
      session.watch.addListener(_tokensChanged);
      session.tokenLog.addListener(_tokenRowsChanged);
    } else {
      session.watch.removeListener(_tokensChanged);
      session.tokenLog.removeListener(_tokenRowsChanged);
    }
  }

  void _tokensChanged() {
    if (!mounted || !online) return;
    _readTokens();
    _syncTokenPrices();
    _tokenRowsChanged();
  }

  final _extraPages = <String, int>{};

  void _tokenRowsChanged() {
    if (!mounted || !online) return;
    setState(() => _pullNote = null);
    _extendChart();
  }

  // Limit automatic paging across all tokens. Manual pagination stays
  // available on busy accounts. Partial reads always require a retry.
  void _extendChart() {
    final session = widget.session;
    if (!online ||
        !session.connected ||
        session.service is! NativeRpc ||
        !session.watch.ready ||
        bitcoinTools)
      return;
    var used = _extraPages.values.fold<int>(0, (a, b) => a + b);
    final firstDay = utcDay(DateTime.now()) - days;
    for (final t in session.watch.tokens) {
      if (used >= 6) break;
      final spec = session.watch.spec(t);
      final n = _extraPages[t.id] ?? 0;
      if (spec == null ||
          n >= 2 ||
          !session.tokenLog.needsHistory(spec, firstDay))
        continue;
      _extraPages[t.id] = n + 1;
      used++;
      _readTokens(older: true, only: t.id);
    }
  }

  void _readTokens({
    bool refresh = false,
    bool older = false,
    bool retry = false,
    String? only,
  }) {
    final session = widget.session;
    if (!online || !session.connected || !session.watch.ready) return;
    final client = session.service;
    if (client is! NativeRpc) return;
    final watch = session.watch;
    session.tokenLog.sync(
      watch.tokens.map(watch.spec).whereType<TokenSpec>(),
      (t, cursor) =>
          client.tokenHistory(t, session.addresses[t.network]!, cursor: cursor),
      refresh: refresh,
      older: older,
      retry: retry,
      only: only,
    );
  }

  void _attachLogs() {
    for (final a in NativeSession.historyNetworks) {
      logs[a] = online ? widget.session.logFor(a) : NetworkLog(a);
    }
  }

  late final ScrollController scroll;
  Asset? asset;
  bool? outgoing;
  int days = 30;
  Movement? _expanded;
  final _portal = OverlayPortalController();
  final _query = TextEditingController();
  final _focus = FocusNode();
  late final AnimationController _motion;
  bool _searching = false, _filtering = false, _opening = false;
  bool? _draftOutgoing;
  _StateFilter _state = _StateFilter.any, _draftState = _StateFilter.any;
  String? _feedbackKey;
  Timer? _noticeTimer;
  bool get _presented => _filtering || _expanded != null;
  bool get _filtered => outgoing != null || _state != _StateFilter.any;
  void _update(VoidCallback f) => setState(f);
  void _touch() => widget.bitcoin.onInteraction?.call();
  void _pulse() {
    _touch();
    if (!MediaQuery.disableAnimationsOf(context) &&
        SnugFeedback.allowed(context))
      snugHaptic();
  }

  String? get detail => _expanded?.key;
  String? copyNotice, _pullNote;
  final _checking = <String>{};
  final _checks = <String, ({NativeStatus? status, String time})>{};
  bool bitcoinTools = false, manual = false;
  Timer? timer, _etherTimer;
  final _ether = <String, ({EtherReading value, DateTime at})>{};
  int _etherPass = 0, _etherRotation = 0;
  bool _etherBusy = false;
  ClosingPrices? prices;
  MarketHistory? reading;
  bool get online => !widget.bitcoin.offline;
  bool get working =>
      manual || logs.values.any((l) => l.busy) || reading != null;
  @override
  void initState() {
    super.initState();
    _attachLogs();
    _motion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 295),
      reverseDuration: const Duration(milliseconds: 190),
    );

    final session = widget.session;
    if (online) {
      days = session.activityDays;
      asset = session.activityFilter;
      final previous = session.activityPrices;
      if (previous?.currency == widget.currency &&
          previous?.today == utcDay(DateTime.now()))
        prices = previous;
    }
    scroll = ScrollController(
      initialScrollOffset: online ? session.activityOffset : 0,
      keepScrollOffset: false,
    )..addListener(_pageOnScroll);
    _listenTokens(widget.session, true);
    if (online) _start();
  }

  // Continue the selected ledger on downward scroll. The explicit button
  // remains available for shorter lists, accessibility and manual gap repair.
  void _pageOnScroll() {
    if (mounted &&
        online &&
        scroll.positions.length == 1 &&
        !_filtered &&
        !_searching &&
        !bitcoinTools) {
      widget.session.activityOffset = scroll.position.pixels.clamp(
        0.0,
        double.infinity,
      );
    }
    if (!mounted ||
        !online ||
        manual ||
        _presented ||
        bitcoinTools ||
        scroll.positions.length != 1)
      return;
    final position = scroll.position;
    if (position.userScrollDirection != ScrollDirection.reverse ||
        !position.hasContentDimensions ||
        position.extentAfter >= 240)
      return;
    for (final log in logs.values) {
      if ((asset == null || asset!.feeAsset == log.network) &&
          !log.busy &&
          log.reliable &&
          log.next != null) {
        unawaited(_read(log, older: true));
      }
    }
    if (asset == null &&
        widget.session.tokenLog.canPage &&
        !widget.session.tokenLog.partial) {
      _readTokens(older: true);
    }
  }

  @override
  void didUpdateWidget(PortfolioActivity old) {
    super.didUpdateWidget(old);
    if (old.session != widget.session ||
        old.bitcoin.offline != widget.bitcoin.offline) {
      _endEther();
      _listenTokens(old.session, false);
      _listenTokens(widget.session, true);
      timer?.cancel();
      reading?.close();
      reading = null;
      prices = null;
      _resetTokenPrices();
      _extraPages.clear();
      _settled = null;
      manual = false;
      _expanded = null;
      _filtering = _searching = false;
      _query.clear();
      _motion.stop();
      _noticeTimer?.cancel();
      _feedbackKey = null;
      _opening = false;
      bitcoinTools = false;
      asset = online ? widget.session.activityFilter : null;
      days = online ? widget.session.activityDays : 30;
      outgoing = null;
      _state = _StateFilter.any;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_presented && _portal.isShowing) _portal.hide();
      });
      _pullNote = copyNotice = null;
      _checks.clear();
      _checking.clear();
      _attachLogs();
      if (online) _start();
    } else if (old.currency != widget.currency && online) {
      reading?.close();
      reading = null;
      prices = null;
      unawaited(_prices());
    }
  }

  void _start() {
    final session = widget.session;
    if (session.savedActivity.isEmpty) {
      unawaited(
        session.loadActivity().then((_) {
          if (mounted &&
              online &&
              widget.session == session &&
              session.savedActivity.isNotEmpty)
            setState(() {});
        }),
      );
    }
    _startEther();
    unawaited(_reload());
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (!working && _checking.isEmpty && online && !bitcoinTools)
        unawaited(_reload());
    });
  }

  @override
  void dispose() {
    _endEther();
    _listenTokens(widget.session, false);
    timer?.cancel();
    reading?.close();
    _resetTokenPrices();
    _motion.dispose();
    _noticeTimer?.cancel();
    _focus.dispose();
    _query.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _show({Movement? payment}) {
    if (_presented) return;
    _pulse();
    _focus.unfocus();
    setState(() {
      _expanded = payment;
      _filtering = payment == null;
      _draftOutgoing = outgoing;
      _draftState = _state;
      _feedbackKey = copyNotice = null;
    });
    _portal.show();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = 1;
    } else {
      _motion.forward(from: 0);
    }
  }

  void _hide() {
    _noticeTimer?.cancel();
    _motion.stop();
    _portal.hide();
    setState(() {
      _expanded = null;
      _filtering = false;
      _feedbackKey = copyNotice = null;
    });
  }

  bool dismissPanel() {
    if (bitcoinTools) {
      setState(() => bitcoinTools = false);
      return true;
    }
    if (!_presented) {
      if (_searching) {
        _search(false);
        return true;
      }
      return false;
    }
    if (_motion.status == AnimationStatus.reverse) return true;
    _touch();
    if (MediaQuery.disableAnimationsOf(context)) {
      _hide();
    } else {
      _motion.reverse().then((_) {
        if (mounted && _presented) _hide();
      });
    }
    return true;
  }

  void _bitcoinTools() {
    if (_presented) _hide();
    _focus.unfocus();
    setState(() => bitcoinTools = true);
  }

  TokenMarketHistory? _tokenRequest;
  Timer? _batch;
  Map<String, Map<int, BigInt>> _closes = const {};
  int? _closeDay;
  String? _marketKey;

  void _resetTokenPrices() {
    _batch?.cancel();
    _batch = null;
    _tokenRequest?.close();
    _tokenRequest = null;
    _closes = const {};
    _closeDay = null;
    _marketKey = null;
  }

  // Token decimals become available independently as balances load.
  // Coalesce arrivals and cancel work when the saved identities change.
  void _syncTokenPrices({bool refresh = false}) {
    final watch = widget.session.watch;
    if (!online || !watch.connected || !watch.ready || watch.tokens.isEmpty) {
      _resetTokenPrices();
      return;
    }
    final specs = watch.tokens.map(watch.spec).whereType<TokenSpec>().toList();
    final today = utcDay(DateTime.now());
    final key = [for (final t in specs) '${t.id}/${t.decimals}'].join('|');
    final changed = key != _marketKey || today != _closeDay;
    if (!changed && (!refresh || _tokenRequest != null || _batch != null)) {
      return;
    }
    if (changed) _resetTokenPrices();
    _marketKey = key;
    _closeDay = today;
    if (specs.isEmpty) return;
    final previous = widget.session.tokenCloses;
    if (changed &&
        previous != null &&
        previous.identity == key &&
        previous.day == today) {
      _closes = previous.prices;
      if (!refresh && specs.every((s) => _closes[s.id]?.isNotEmpty == true))
        return;
    }
    _batch = Timer(const Duration(milliseconds: 180), () async {
      _batch = null;
      if (!mounted || !online || !watch.connected) return;
      final source = _tokenRequest = widget.openTokenMarket();
      try {
        final fresh = await source
            .load(specs, today)
            .timeout(const Duration(seconds: 35));
        if (!mounted || !online || !watch.connected || source != _tokenRequest)
          return;
        // A retry can fill gaps in this UTC day's responses. Previously
        // verified closes for the same identity and date remain valid.
        _closes = {
          for (final t in specs) t.id: {...?_closes[t.id], ...?fresh[t.id]},
        };
        widget.session.tokenCloses = (
          identity: key,
          day: today,
          prices: _closes,
        );
      } catch (_) {
        // Keep current quotes independent of the price history service.
      } finally {
        source.close();
        if (mounted && source == _tokenRequest) {
          setState(() => _tokenRequest = null);
        }
      }
    });
  }

  bool get _retryPrices {
    final table = prices;
    if (table == null ||
        table.currency != widget.currency ||
        table.today != utcDay(DateTime.now()))
      return true;
    final checked = widget.session.activityPriceCheck;
    if (checked != null &&
        DateTime.now().difference(checked) < const Duration(seconds: 55))
      return false;
    if (widget.currency != FiatCurrency.usd && table.fx.isEmpty) return true;
    return Asset.values.any((asset) {
      final held = asset == Asset.btc
          ? (widget.btc ?? 0) > 0
          : (widget.session.observed(asset) ?? BigInt.zero) > BigInt.zero;
      return held && (table.usd[asset]?.isEmpty ?? true);
    });
  }

  Future<void> _prices() async {
    if (!online || reading != null) return;
    final source = reading = widget.openMarket();
    final day = utcDay(DateTime.now());
    try {
      final fresh = await source.load(widget.currency, day);
      if (mounted &&
          online &&
          reading == source &&
          widget.session.connected &&
          fresh.currency == widget.currency &&
          fresh.today == day &&
          day == utcDay(DateTime.now())) {
        prices = fresh.preserving(prices);
        widget.session.activityPrices = prices;
        widget.session.activityPriceCheck = DateTime.now();
      }
    } catch (_) {
      // No synthetic prices when a provider is down.
    } finally {
      source.close();
      if (mounted && reading == source) setState(() => reading = null);
    }
  }

  Future<void> _read(
    NetworkLog log, {
    bool older = false,
    bool auto = false,
    bool skipGap = false,
    bool refreshHead = false,
  }) async {
    if (!online) return;
    final session = widget.session;
    bool visible() =>
        mounted &&
        online &&
        session == widget.session &&
        log == logs[log.network];
    var revision = log.revision;
    var unavailable = log.unavailable;
    final quiet = refreshHead && !manual && log.reliable;
    await log.load(
      read: (cursor) => session.historyPage(log.network, cursor),
      // Session-owned page requests survive a change of tabs. Only the
      // current screen may repaint, and a lock cancels pending reads.
      active: log.retained ? () => session.connected : visible,
      changed: () {
        if (!visible() ||
            quiet &&
                revision == log.revision &&
                unavailable == log.unavailable &&
                // A control built while the head was busy must be re-enabled.
                (log.busy || !log.canLoadMore) &&
                !_presented)
          return;
        revision = log.revision;
        unavailable = log.unavailable;
        setState(() => _pullNote = null);
      },
      refreshHead: refreshHead,
      older: older,
      auto: auto,
      skipGap: skipGap,
      cutoff: (utcDay(DateTime.now()) - days) * secondsPerDay,
    );
  }

  String _time() {
    final now = DateTime.now();
    return [
      now.hour,
      now.minute,
      now.second,
    ].map((v) => v.toString().padLeft(2, '0')).join(':');
  }

  // An indexed ETH fee belongs to the corresponding token transaction.
  // Its status request must use the USDT receipt verifier, including when
  // the user is inspecting that fee in the Ether filter.
  NativeReservation? _record(Movement m) {
    if (m.asset == Asset.btc) return null;
    return widget.session.recent
        .where(
          (record) =>
              record.id == m.id &&
              (m.token == null
                  ? record.token == null || m.feeOnly
                  : m.token!.id == record.token?.id) &&
              (record.asset == m.asset ||
                  (m.asset == Asset.eth &&
                      m.feeOnly &&
                      record.asset == Asset.usdt)),
        )
        .firstOrNull;
  }

  bool _held(NativeReservation record) => widget.session.pending.any(
    (p) => p.asset == record.asset && p.id == record.id,
  );

  bool _stale(Asset a) => a == Asset.btc
      ? widget.bitcoin.stale || !online
      : logs[a.feeAsset]!.unavailable;

  int _depth(Movement m) => _liveEther(m) != null
      ? m.depth(_liveEther(m)!.tip)
      : m.token != null
      ? m.depth(widget.session.tokenLog.tip(m.token!))
      : _stale(m.asset)
      ? 0
      : m.depth(
          m.asset == Asset.btc
              ? widget.bitcoin.history.tip
              : logs[m.asset.feeAsset]!.tip,
        );

  NativeStatus? _status(Movement m, NativeReservation? record) {
    final ethereum = _etherStatus(m, record);
    if (ethereum != null) return ethereum;
    if (m.saved) return null;
    if (m.missing) return NativeStatus.unknown;
    if (record != null) {
      final known = widget.session.statusFor(record.asset, record.id);
      if (known != null) return known;
    }
    if (m.local) return NativeStatus.unknown;
    if (m.token == null && _stale(m.asset)) return null;
    if (_depth(m) == 0) return NativeStatus.pending;
    return m.failed ? NativeStatus.failed : NativeStatus.success;
  }

  // Re-evaluate this precise ID after a pull or an index read. A shorter
  // activity feed, empty journal, or missing row cannot prove an outcome.
  NativeStatus? _observed(Movement before, DateTime? previousBTC) {
    final record = _record(before);
    if (_etherTransfer(before, record)) {
      final indexed = logs[Asset.eth]!.rows[before.key];
      final row =
          indexed != null &&
              !_stale(Asset.eth) &&
              indexed.depth(logs[Asset.eth]!.tip) > 0
          ? indexed
          : _ether[before.id]?.value.movement ?? indexed;
      if (row != null) {
        final result = _etherStatus(row, record);
        if (result != null) return result;
      }
    }
    if (record != null) {
      if (widget.session.statusUnavailable(record.asset, record.id))
        return null;
      return widget.session.statusFor(record.asset, record.id);
    }
    if (before.token != null) {
      final row = widget.session.tokenLog.find(before);
      return row == null ? NativeStatus.unknown : _status(row, null);
    }
    if (_stale(before.asset)) return null;
    if (before.asset == Asset.btc) {
      if (previousBTC != null && previousBTC == widget.bitcoin.verifiedAt)
        return null;
      final tx = widget.bitcoin.history.entries
          .where((p) => p.txid == before.id)
          .firstOrNull;
      if (tx == null || tx.missing) return NativeStatus.unknown;
      return _status(Movement.bitcoin(tx), null);
    }
    final current = logs[before.asset.feeAsset]!.rows[before.key];
    return current == null ? NativeStatus.unknown : _status(current, null);
  }

  Future<void> _check(Movement m) async {
    if (!online || manual || _checking.contains(m.key)) return;
    final session = widget.session;
    final record = _record(m);
    final oldBTC = widget.bitcoin.verifiedAt;
    widget.bitcoin.onInteraction?.call();
    setState(() {
      _checking.add(m.key);
      _checks.remove(m.key);
    });
    NativeStatus? result;
    try {
      final ether = _etherTransfer(m, record);
      final live = ether ? _pollEther(only: m, force: true) : null;
      if (record != null && _held(record)) {
        result = await session.checkStatus(record.asset, id: record.id);
        if (mounted &&
            online &&
            session == widget.session &&
            (result == NativeStatus.success || result == NativeStatus.failed)) {
          unawaited(_read(logs[m.asset.feeAsset]!, refreshHead: ether));
          if (record.token != null)
            _readTokens(refresh: true, only: record.token!.id);
        }
      } else {
        if (m.asset == Asset.btc) {
          await widget.refresh();
          // The parent supplies the reconciled Bitcoin log on its next build.
          await WidgetsBinding.instance.endOfFrame;
        } else {
          if (m.token != null) {
            _readTokens(refresh: true, only: m.token!.id);
          } else {
            await _read(logs[m.asset.feeAsset]!, refreshHead: ether);
          }
        }
        if (mounted && online && session == widget.session) {
          result = _observed(m, oldBTC);
        }
      }
      if (live != null) {
        await live;
        if (mounted && online && session == widget.session) {
          final refreshed = _observed(m, oldBTC);
          if (refreshed == NativeStatus.success ||
              refreshed == NativeStatus.failed ||
              refreshed == NativeStatus.pending && record == null)
            result = refreshed;
        }
      }
    } catch (_) {
      // Failed reads do not change the transaction or its reservation.
    } finally {
      if (mounted && online && session == widget.session) {
        setState(() {
          _checking.remove(m.key);
          _checks[m.key] = (status: result, time: _time());
        });
      }
    }
  }

  Future<void> _refreshLog(NetworkLog log, {required bool pull}) async {
    // Re-enter at the newest page even when an older receipt needs repair.
    // A healthy cached timeline never downloads its entire tail again.
    final wasPartial = log.retrying;
    final initial = log.tip == 0;
    final session = widget.session;
    await _read(log, auto: initial || pull && wasPartial, refreshHead: true);
    if (!session.connected ||
        !mounted ||
        session != widget.session ||
        !online ||
        log.busy)
      return;
    if (!initial &&
        log.retrying &&
        !log.unavailable &&
        log.next != null &&
        (wasPartial || !log.canSkipGap)) {
      await _read(log, older: true);
    }
    // One bounded step past a stubborn gap lets other transfers appear.
    // The missing cursor is kept available for a separate exact retry.
    if (mounted &&
        online &&
        session == widget.session &&
        log.network != Asset.sol &&
        log.canSkipGap &&
        !log.busy &&
        !log.unavailable &&
        (initial || pull || wasPartial)) {
      await _read(log, older: true, skipGap: true);
    }
  }

  Future<void> _reload({bool pull = false}) async {
    if (!online || manual) return;
    final session = widget.session;
    final before = _expanded;
    final oldBTC = widget.bitcoin.verifiedAt;
    var failed = false;
    if (pull)
      setState(() {
        manual = true;
        _pullNote = null;
      });
    try {
      _readTokens(refresh: true);
      _syncTokenPrices(refresh: pull);
      await Future.wait([
        if (pull) widget.refresh(),
        if (pull) _pollEther(force: true),
        if (pull || _retryPrices) _prices(),
        for (final log in logs.values) _refreshLog(log, pull: pull),
      ]);
      if (pull && mounted) await WidgetsBinding.instance.endOfFrame;
    } catch (_) {
      failed = true;
    } finally {
      // Quiet, unchanged head replies may skip their individual rebuilds.
      // Always release the graph when the whole group completes.
      if (!pull && mounted && online && session == widget.session) {
        setState(() {});
      }
      if (pull && mounted && online && session == widget.session) {
        setState(() {
          manual = false;
          final time = _time();
          if (before != null && !_checking.contains(before.key)) {
            final status = failed ? null : _observed(before, oldBTC);
            _checks[before.key] = (status: status, time: time);
          }
          final partial =
              failed ||
              widget.bitcoin.stale ||
              widget.bitcoin.history.incomplete ||
              (oldBTC != null && widget.bitcoin.verifiedAt == oldBTC) ||
              session.tokenLog.busy ||
              session.tokenLog.partial ||
              logs.values.any((log) => !log.reliable) ||
              session.pending.any(
                (p) => session.statusUnavailable(p.asset, p.id),
              );
          // A simultaneous page request can still be loading. Its progress
          // indicator stays visible without a premature success message.
          _pullNote = partial || logs.values.any((log) => log.busy)
              ? null
              : 'Activity updated · $time';
        });
      }
    }
  }

  // This on-screen snapshot is scoped to a single unlocked view. The
  // session cache deliberately omits Now, including on a return to this tab.
  ({
    (int, FiatCurrency, int, String) scope,
    ChartPlot plot,
    BigInt? total,
    int limited,
  })?
  _settled;

  Widget _chart(List<Movement> rows) {
    final amounts = <Asset, BigInt?>{
      for (final a in Asset.values)
        a: a == Asset.btc
            ? (widget.btc == null ? null : BigInt.from(widget.btc!))
            : widget.session.observed(a),
    };
    final adjusted = <Asset, BigInt?>{
      for (final a in Asset.values)
        a: a == Asset.btc
            ? (widget.adjusted == null ? null : BigInt.from(widget.adjusted!))
            : widget.session.balance(a),
    };
    final today = utcDay(DateTime.now());
    final session = widget.session;
    final watch = session.watch;
    final available = online && session.connected;
    final identity = [
      for (final token in watch.tokens)
        '${token.id}/${token.symbol}/${watch.spec(token)?.decimals}',
    ].join('|');
    final scope = (today, widget.currency, days, identity);
    if (!available || _settled?.scope != scope) _settled = null;
    final readingTokens =
        watch.loading ||
        session.tokenLog.busy ||
        _batch != null ||
        _tokenRequest != null ||
        watch.tokens.any(watch.checking);
    final waitingForQuote = widget.tokenPrices?.chartWaiting == true;
    final settling =
        available &&
        (working ||
            waitingForQuote ||
            widget.waitingForBalances ||
            session.readingBalances ||
            readingTokens);
    final tokens = online && watch.ready && watch.tokens.isNotEmpty
        ? TokenPortfolio.read(
            watch: watch,
            ledger: widget.session.tokenLog,
            prices: widget.tokenPrices,
            rates: widget.rates,
            currency: widget.currency,
            today: today,
            days: days,
            closes: _closeDay == today ? _closes : const {},
            liveOnly: settling,
          )
        : null;
    final current = online
        ? widget.rates?.portfolioCents(
            adjusted,
            widget.currency,
            tokens: tokens?.now,
          )
        : null;
    final memory = session.chartMemory;
    final market = prices;
    var limited = tokens?.withoutHistory ?? 0;
    final ChartPlot plot;
    if (settling) {
      // Never publish a succession of ETH-only, native-only, then token
      // curves. Keep the same settled line if the live total still agrees.
      // Otherwise use only previously verified closes, never a stale Now.
      final held = _settled;
      if (held != null &&
          held.total == current &&
          (tokens?.unavailable ?? 0) == 0) {
        plot = held.plot;
        limited = held.limited;
      } else {
        plot =
            memory.previous(
              today: today,
              currency: widget.currency,
              identity: identity,
              days: days,
            ) ??
            ChartPlot(List<BigInt?>.filled(days + 1, null));
      }
    } else {
      final chartCurrent = tokens != null && limited > 0
          ? widget.rates?.portfolioCents(
              adjusted,
              widget.currency,
              tokens: tokens.chartNow,
            )
          : current;
      final fresh =
          available &&
              market != null &&
              market.today == today &&
              market.currency == widget.currency
          ? market.plot(
              observed: amounts,
              adjusted: adjusted,
              current: chartCurrent,
              tokenUsd: tokens?.dailyUsd,
              tokenNow: tokens?.chartNow,
              rates: widget.rates,
              rows: rows,
              days: days,
              logs: logs.values,
              bitcoinReady:
                  !widget.bitcoin.stale && !widget.bitcoin.history.incomplete,
            )
          : ChartPlot(List<BigInt?>.filled(days + 1, null)..last = current);
      plot = available
          ? memory.display(
              fresh,
              today: today,
              currency: widget.currency,
              identity: identity,
              tokensReady:
                  (!watch.connected || watch.ready) &&
                  limited == 0 &&
                  (tokens?.unavailable ?? 0) == 0,
            )
          : fresh;
      if (available && plot.hasHistory) {
        _settled = (scope: scope, plot: plot, total: current, limited: limited);
      } else {
        _settled = null;
      }
    }
    return PortfolioGraph(
      key: ValueKey((session, today, widget.currency, identity, available)),
      samples: plot.values,
      excluded: plot.excluded,
      previous: plot.previous,
      liveTotal: current,
      tokensIncluded: tokens?.included ?? 0,
      tokenCents: tokens?.now.cents,
      tokensUnavailable: tokens?.unavailable ?? 0,
      tokensWithoutHistory: limited,
      listUnavailable: online && watch.connected && !watch.ready,
      loadingTokens: online && (readingTokens || waitingForQuote),
      today: today,
      currency: widget.currency,
      changeDays: (d) {
        if (online) widget.session.activityDays = d;
        setState(() => days = d);
        _extendChart();
      },
      loading: settling,
      offline: !online,
    );
  }

  Widget _receiptCheck(Movement m, NativeStatus? status) {
    final waiting =
        status != NativeStatus.success &&
        status != NativeStatus.failed &&
        status != NativeStatus.released;
    final checking = _checking.contains(m.key) || (manual && waiting);
    final loadingHistory = m.token != null
        ? !m.local && widget.session.tokenLog.loading(m.token!)
        : m.asset == Asset.btc
        ? widget.bitcoin.refreshing
        : !m.local && logs[m.asset.feeAsset]!.busy && _record(m) == null;
    final checked = _checks[m.key];
    final hold = _record(m);
    if (!online) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (checking)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Semantics(
              liveRegion: true,
              child: const Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.center,
                spacing: 9,
                children: [
                  SnugLoader(size: 16, label: 'Checking payment'),
                  Text('Checking status…', style: _muted),
                ],
              ),
            ),
          )
        else ...[
          if (checked != null &&
              (checked.status == status ||
                  waiting &&
                      checked.status != NativeStatus.released &&
                      checked.status != NativeStatus.success &&
                      checked.status != NativeStatus.failed))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  '${switch (checked.status) {
                    NativeStatus.pending => 'Still waiting for confirmation',
                    NativeStatus.unknown => 'No verified receipt yet',
                    NativeStatus.success => 'Payment confirmed',
                    NativeStatus.failed => 'Payment failed',
                    NativeStatus.released => 'Hold released',
                    null => 'Couldn’t check the network. Try again',
                  }} · ${checked.time}',
                  style: _muted.copyWith(
                    color: checked.status == null
                        ? const Color(0xff925000)
                        : Snug.navy,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          if (waiting)
            FilledButton.icon(
              key: ValueKey('status-${m.key}'),
              style: FilledButton.styleFrom(
                backgroundColor: Snug.blue,
                foregroundColor: Colors.white,
                minimumSize: const Size(48, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: loadingHistory ? null : () => _check(m),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Check status'),
            ),
        ],
        if (m.asset == Asset.btc && waiting)
          BitcoinRecovery(
            bitcoin: widget.bitcoin,
            id: m.id,
            busy: checking || loadingHistory,
            observed: widget.bitcoinInfo?.call(m.id) != null,
            closeReceipt: _hide,
            reviewReturn: widget.reviewReturn,
            submitReturn: widget.submitReturn,
            returnRecord: widget.bitcoinReturns[m.id],
            active: () =>
                mounted &&
                detail == m.key &&
                online &&
                _motion.status != AnimationStatus.reverse,
          ),
        if (hold != null &&
            waiting &&
            _held(hold) &&
            widget.session.service is NativeRpc)
          _RecoveryPanel(
            key: ValueKey('recovery-${m.key}'),
            session: widget.session,
            record: hold,
            approve: widget.cancelPayment,
            disabled: checking,
            active: () =>
                mounted &&
                detail == m.key &&
                online &&
                _motion.status != AnimationStatus.reverse,
            interact: _touch,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (bitcoinTools) {
      return Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 16),
              onPressed: dismissPanel,
              label: const Text('All activity'),
            ),
          ),
          Expanded(child: widget.bitcoin),
        ],
      );
    }
    final ledger = ledgerRows(
      widget.bitcoin.history,
      logs.values,
      online ? widget.session : null,
      approved: widget.bitcoin.approved,
    );
    final all = _withEther(ledger);
    final selected = _expanded;
    final receipt = selected == null
        ? null
        : all.where((m) => m.key == selected.key).firstOrNull ??
              selected.unverified();
    final gas = receipt?.asset != Asset.usdt && receipt?.token == null
        ? null
        : all
              .where(
                (m) =>
                    m.token == null &&
                    m.asset == receipt!.asset.feeAsset &&
                    m.id == receipt.id,
              )
              .firstOrNull;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) =>
          !_presented ? const SizedBox.shrink() : _panel(context, receipt, gas),
      child: ExcludeFocus(excluding: _presented, child: _timeline(all, ledger)),
    );
  }
}
