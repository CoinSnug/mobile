import "dart:typed_data" show Uint32List;
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show
        LicenseRegistry,
        LicenseEntryWithLineBreaks,
        defaultTargetPlatform,
        kDebugMode,
        kReleaseMode;

import 'dart:math' show Random;

import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/scheduler.dart' show SchedulerPhase;
import 'package:flutter/services.dart';

import 'address_paste.dart';
import 'assets.dart';
import 'asset_rows.dart';
import 'dashboard_holdings.dart';
import 'token_dashboard.dart';
import 'token_prices.dart';
import 'portfolio_activity.dart';
import 'portfolio_prices.dart' show MarketHistory;
import 'token_market_history.dart' show TokenMarketHistory, PublicTokenHistory;
import 'portfolio_graph.dart' show ActivityGraphPreview;
import 'native_rpc.dart';
import 'native_session.dart';
import 'wallet.dart';
import 'wallet_options.dart';
import 'finish.dart';
import 'motion.dart';
import 'gold_thread.dart';
import 'tidal.dart' show skyRibbon;
import 'gold_trace.dart';
import 'artwork.dart';
import 'entry_screen.dart';
import 'inlay.dart' show inlayMark;
import 'payment_finish.dart';
import 'silk_review.dart';
import 'bitcoin_address.dart';
import 'bitcoin_reader.dart';
import 'bitcoin_activity.dart';
import 'bitcoin_results.dart';
import 'bitcoin_recovery.dart';
import 'bitcoin_probe.dart' show ProbeFailure;
import 'live.dart';
import 'network_fees.dart';
import 'fee_picker.dart';
import 'fiat.dart';
import 'week_feed.dart';
import 'price_week.dart';
import 'moonpay_sandbox.dart';
import 'buy_sandbox.dart';
import 'service_limits.dart';
import 'payment_log.dart';
import 'flow_notes.dart';
import 'folio_settings.dart';
import 'recovery_scope.dart';
import 'folio_store.dart';
import 'pending_sends.dart';
import 'pending_notice.dart';
import 'ripple.dart';
import 'halo.dart';
import 'halo_setup.dart';

// The version shown in Wallet options, Privacy and Settings are checked against pubspec.yaml.
part 'native_flow.dart';
part 'bitcoin_return.dart';
part 'token_flow.dart';
part 'native_fees.dart';

const String appVersion = '1.0.132';
// Set only by run-iphone.sh for pre-publication testing. An ordinary release
// needs a verified listing. No runtime preference can enable review mode.
const bool _localReview = bool.fromEnvironment('COINSNUG_LOCAL_REVIEW');
const bool _directApk = bool.fromEnvironment('COINSNUG_DIRECT_APK');

void main() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'DM Sans and SnugFigures',
    ], await rootBundle.loadString('assets/OFL.txt'));
    yield LicenseEntryWithLineBreaks([
      'DM Mono',
    ], await rootBundle.loadString('assets/DMMono-OFL.txt'));
    yield LicenseEntryWithLineBreaks([
      'ZXing core 3.5.3',
    ], await rootBundle.loadString('assets/ZXing-LICENSE.txt'));
    yield LicenseEntryWithLineBreaks([
      'Manrope',
    ], await rootBundle.loadString('assets/Manrope-OFL.txt'));
  });
  // Keep the native wordmark in place until the entry artwork has
  // decoded. Storage checks still start on the first framework frame.
  final binding = WidgetsFlutterBinding.ensureInitialized();
  binding.deferFirstFrame();
  final launchReady = Completer<void>();
  runApp(BitcoinApp(launchReady: launchReady.future));
  binding.addPostFrameCallback((_) async {
    try {
      final context = binding.rootElement!;
      // Warm Sky in parallel without extending the launch gate.
      unawaited(precacheImage(skyRibbon, context));
      await Future.wait([
        precacheImage(wordmark, context),
        precacheImage(inlayMark, context),
        ...preloadEntry(context),
      ]).timeout(const Duration(milliseconds: 350));
    } catch (_) {
      // An image failure must not block access to the app.
    } finally {
      binding.allowFirstFrame();
      launchReady.complete();
    }
  });
}

class _PasscodeNeeded implements Exception {
  const _PasscodeNeeded();
}

// One visit to the private sheet. Never reuse setup or verification state.
class _RecoveryReview {
  bool pending = false;
  String? request, error;
  List<int>? indices;
  Timer? expiry;
}

// Only this non-identifying state can survive an in-process lock. Never
// carry a plan, address, transaction ID or approval into the next session.
enum _SendStage { beforeWrite, retry, uncertain, submitted }

enum _HomeEntrance { regular, unlock, create, restore, sent }

enum _PaymentStop { expired, approvalInterrupted }

class BitcoinApp extends StatelessWidget {
  const BitcoinApp({
    super.key,
    this.connect,
    this.activityReader,
    this.activityPrices,
    this.activityTokenPrices,
    this.prices,
    this.weeks,
    this.tokenPrices,
    this.nativeConnect,
    this.checkoutFactory,
    this.launchReady,
    this.checkUpdates = false,
  });
  final Live Function()? connect;
  final FiatSource Function()? prices;
  final WeekSource Function()? weeks;
  final TokenPriceSource Function()? tokenPrices;
  final NativeService Function()? nativeConnect;
  @visibleForTesting
  final SandboxCheckout Function()? checkoutFactory;
  final BitcoinReader Function()? activityReader;
  final MarketHistory Function()? activityPrices;
  final TokenMarketHistory Function()? activityTokenPrices;
  final bool checkUpdates;
  final Future<void>? launchReady;
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'CoinSnug',
    theme: Snug.theme(),
    home: Home(
      connect ?? Live.new,
      activityReader:
          activityReader ??
          (connect == null || connect == Live.new ? BitcoinReader.new : null),
      activityPrices:
          activityPrices ??
          (connect == null || connect == Live.new ? MarketHistory.new : null),
      activityTokenPrices:
          activityTokenPrices ??
          (connect == null || connect == Live.new
              ? PublicTokenHistory.new
              : null),
      nativeConnect:
          nativeConnect ??
          (connect == null || connect == Live.new ? NativeRpc.new : null),
      // Tests injecting an offline wallet never create a real price client.
      prices:
          prices ??
          (connect == null || connect == Live.new ? CoinbaseRates.new : null),
      weeks:
          weeks ??
          (connect == null || connect == Live.new ? PublicWeek.new : null),
      tokenPrices:
          tokenPrices ??
          (connect == null || connect == Live.new
              ? PublicTokenPrices.new
              : null),
      checkoutFactory: kDebugMode ? checkoutFactory : null,
      launchReady: launchReady,
      // Always check the installed version before using real network clients. A debug-only
      // fixture can test wallet operations independently of the Store.
      checkUpdates:
          kReleaseMode ||
          connect == null ||
          connect == Live.new ||
          checkUpdates,
    ),
  );
}

class Home extends StatefulWidget {
  const Home(
    this.connect, {
    this.activityReader,
    this.activityPrices,
    this.activityTokenPrices,
    super.key,
    this.prices,
    this.weeks,
    this.tokenPrices,
    this.nativeConnect,
    this.checkoutFactory,
    this.launchReady,
    this.checkUpdates = true,
  });
  final bool checkUpdates;
  final Live Function() connect;
  final FiatSource Function()? prices;
  final WeekSource Function()? weeks;
  final TokenPriceSource Function()? tokenPrices;
  final NativeService Function()? nativeConnect;
  @visibleForTesting
  final SandboxCheckout Function()? checkoutFactory;
  final BitcoinReader Function()? activityReader;
  final MarketHistory Function()? activityPrices;
  final TokenMarketHistory Function()? activityTokenPrices;
  final Future<void>? launchReady;
  @override
  State<Home> createState() => _Home();
}

enum View {
  lock,
  notice,
  backup,
  verify,
  skipVerification,
  restore,
  home,
  receive,
  send,
  scan,
  review,
  buy,
  activity,
  settings,
  checkBackup,
  checkingBackup,
  backupMatched,
  backupMismatch,
  backupError,
  privacy,
  checkingRemoval,
  recheckingRemoval,
  remove,
  finalDelete,
}

// Acknowledgement is valid for one visit only. No words or answers are
// copied into this object or persisted in the wallet.
class _SkipReview {
  _SkipReview(this.from);
  final View from;
  bool acknowledged = false;
}

const _tabs = [
  View.home,
  if (sandboxBuyEnabled) View.buy,
  View.activity,
  View.settings,
];

typedef _RemovalFunds = ({int confirmed, int incoming, int pending});

enum _RemovalChange { unverified, payments }

class _Home extends State<Home>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  late final AnimationController intro;
  late final AnimationController halo;
  HaloExit? departure;
  bool manualPulse = false;
  // Only retain public lock artwork while rechecking after a seal or
  // cancelled prompt. Actions require a new result from the vault.
  bool keepLockDuringCheck = false;
  bool showWalletOptions = false;

  void startEntryIfReady() {
    if (!mounted ||
        !launchArtworkReady ||
        returningFromBackground ||
        page != View.lock ||
        !intro.isDismissed ||
        intro.isAnimating)
      return;
    if (reduced || statusFailed) {
      intro.value = 1;
    } else if (stored != null && !busy) {
      // The same launch clock serves cold starts and returns to the Android app.
      intro.duration = stored == false ? Pace.setupLaunch : Pace.launch;
      intro.forward();
    }
  }

  void animateHalo() {
    if (!mounted || departure == null) return;
    if (manualPulse && halo.value >= .314) {
      manualPulse = false;
      feedback(SnugCue.impact);
    }
    if (halo.isCompleted) setState(() => departure = null);
  }

  void endHalo() {
    departure = null;
    manualPulse = false;
    halo.value = 1;
  }

  // Overlap the public transition with the existing work. A reset releases
  // the waiter immediately. The operation must check its epoch again.
  Future<void> setupBeat(Duration duration) {
    if (reduced) return Future<void>.value();
    final done = Completer<void>();
    halo.duration = duration;
    halo.forward(from: 0).whenCompleteOrCancel(done.complete);
    return done.future;
  }

  // The app switcher can return directly from inactive without ever
  // reaching hidden. Hold the public first frame until the app is active.
  bool returningFromBackground = false;
  bool launchArtworkReady = true;
  static const appearance = MethodChannel('com.coinsnug.bitcoin/motion');

  Future<void> readLaunchMotion() async {
    try {
      // This is an independent preference read. Ignore late answers without
      // scheduling a timeout callback that can outlive the entry route.
      final elapsed = Stopwatch()..start();
      final quiet = await appearance.invokeMethod<bool>('reduceMotion');
      if (quiet == true &&
          elapsed.elapsedMilliseconds < 250 &&
          mounted &&
          page == View.lock) {
        endHalo();
        intro.value = 1;
        setState(() => options |= 4);
      }
    } catch (_) {
      // A missing preference never blocks startup or changes wallet access.
    }
  }

  static const local = MethodChannel('com.coinsnug.bitcoin/local'),
      vault = MethodChannel('com.coinsnug.bitcoin/vault');
  static const lifecycle = MethodChannel('com.coinsnug.bitcoin/lifecycle');
  bool openingWallet = false;
  bool Function()? _notificationPrompt;
  bool _notificationAnswered = false;

  // The method reply and Android lifecycle events travel on different channels.
  // Keep the exception local to this sheet until both the answer and a
  // resumed frame arrive. It never extends either of the wallet timeouts.
  VoidCallback _beginNotificationPrompt(bool Function() isCurrent) {
    _notificationPrompt = isCurrent;
    _notificationAnswered = false;
    return () {
      if (!identical(_notificationPrompt, isCurrent)) return;
      _notificationAnswered = true;
      final binding = WidgetsBinding.instance;
      binding.addPostFrameCallback((_) {
        if (identical(_notificationPrompt, isCurrent) &&
            binding.lifecycleState == AppLifecycleState.resumed) {
          _notificationPrompt = null;
        }
      });
      binding.ensureVisualUpdate();
    };
  }

  static const _observations = MethodChannel(
    'com.coinsnug.bitcoin/observations',
  );

  // Only fresh, reconciled public rows can catch up a delayed Android refresh.
  // Never use the display cache, a pending send or an unverified receipt.
  Future<void> _observeConfirmations(AddressHistory h) async {
    if (!onlineAllowed || owner != h.address.text) return;
    try {
      // Keep transfer of history opt-in too. The height alone establishes
      // a fresh starting point for someone opening Settings on this visit.
      final visit = folio;
      final enrolled = await _observations.invokeMethod<bool>(
        'tip',
        h.tip.height,
      );
      if (enrolled != true ||
          !mounted ||
          !identical(visit, folio) ||
          !onlineAllowed ||
          owner != h.address.text) {
        return;
      }
      await _observations.invokeMethod<void>('observe', [
        h.tip.height,
        h.tip.hash,
        h.confirmedCount,
        [
          for (final tx
              in h.entries.where((tx) => tx.height != null).take(2048))
            [tx.txid, tx.height, tx.blockHash, tx.delta],
        ],
      ]);
    } catch (_) {
      // Notifications are optional and can never affect payment decisions.
    }
  }

  View page = View.lock;
  // A gesture can finish after a lock, tab change or even a second unlock.
  // Normal balance updates must not invalidate controls on the same visit.
  int _viewVisit = 0;
  bool _currentTab(View expected, int visit) =>
      mounted &&
      visit == _viewVisit &&
      owner != null &&
      page == expected &&
      tab;

  PageStorageBucket sessionScroll = PageStorageBucket();
  late final AnimationController _thread;
  late final AnimationController _trace;
  final _sendShortcut = GlobalKey(), _receiveShortcut = GlobalKey();
  final _dashboardPanel = GlobalKey();
  // Only the decorative painters move to the first 182 ms of the fade.
  // Balance semantics, controls and the network feed stay on Home.
  final _skyKey = GlobalKey(), _plotKey = GlobalKey();
  double? _assetExtentAfter;
  TraceVisit? _traceVisit;
  bool get _traceEntry =>
      _traceVisit != null && (page == View.send || page == View.receive);

  TraceVisit? _measureTrace(View next) {
    if (page != View.home ||
        reduced ||
        (next != View.send && next != View.receive))
      return null;
    final send = TraceVisit.face(_sendShortcut);
    final receive = TraceVisit.face(_receiveShortcut);
    final view = _dashboardPanel.currentWidget;
    final panel = TraceVisit.bounds(_dashboardPanel);
    final viewport = TraceVisit.bounds(_dashboardPanel, viewport: true);
    if (send == null ||
        receive == null ||
        panel == null ||
        viewport == null ||
        view is! BitcoinPanel)
      return null;
    return TraceVisit(
      clock: _trace.view,
      viewport: viewport,
      receive: next == View.receive,
      sendButton: send,
      receiveButton: receive,
      panel: panel,
      opening: _threadEntry ? _thread.value : 1,
      ripple: _rippleEntry,
      week: hidden ? null : view.week,
      quotes: {
        if (!hidden)
          for (final t in networks?.watch.tokens ?? const <WatchedToken>[])
            if (_markets?.quote(t) case final q?) t.id: q,
      },
      loadingWeek: !hidden && view.loadingWeek,
    );
  }

  void _endTrace() {
    _traceVisit = null;
    if (!_trace.isCompleted) _trace.value = 1;
  }

  final _loaderKey = GlobalKey();
  _HomeEntrance _homeEntrance = _HomeEntrance.regular;
  final _setupHalo = GlobalKey();
  bool _setupApproved = false;
  bool get _threadEntry =>
      _homeEntrance == _HomeEntrance.unlock || _rippleEntry;
  bool get _rippleEntry =>
      _homeEntrance == _HomeEntrance.create ||
      _homeEntrance == _HomeEntrance.restore;

  // Home can also be reached from a pending-payment resolution or from the
  // approval finally block. A second home assignment is the same visit.
  void _showPage(View next, {_HomeEntrance opening = _HomeEntrance.regular}) {
    if (next == page) return;
    if (page == View.settings) _clearRecovery();
    if (page == View.skipVerification) _skipReview = null;
    ++_viewVisit;
    _assetExtentAfter = null;
    walletPull = null;
    if (selected != Asset.btc) {
      if (page == View.send || next == View.home) {
        _stopNativePricing(reset: next == View.home);
      }
    }
    _endTrace();
    // Only a completed vault opening can request an entrance. A second
    // home assignment, a payment update or a tab change must not replay it.
    _homeEntrance = next != View.home
        ? _HomeEntrance.regular
        : justSubmitted != null
        ? _HomeEntrance.sent
        : opening;
    if (next == View.home || next == View.lock) {
      _custom = null;
      _settingLimit = false;
    }
    // An explicit transfer (including a custom token or a BTC retry) owns
    // its network even if the initial balance requests are still in flight.
    if (next == View.send || next == View.receive) _needsInitialAsset = false;
    page = next;
    _updateFiatVisibility();
    if (_threadEntry && !reduced) {
      _thread.forward(from: 0);
    } else if (!_thread.isCompleted) {
      _thread.value = 1;
    }
  }

  double direction = 1;
  // Tabs keep their position. A completed approval is a new visit to the
  // wallet so its outcome must start in view, even after a deep scroll.
  int outcomeVisit = 0;
  int? approving;
  _SendStage? _sending, _interrupted;
  String? justSubmitted;
  String? _nativeUncertain;
  // The only payment allowed to replace the outcome of this visit.
  String? outcomeId;
  static const _conflict =
      'This payment did not confirm. A different payment spent its funds.';
  static const _retryStopped =
      'No new submission. The original payment may still confirm. Check Activity before doing anything else.';
  static const _uncertain =
      'Status uncertain. Your payment may have gone through. Do not resend. Check Activity for updates.';
  static const _stoppedBeforeWrite =
      'Nothing sent. The payment was interrupted before submission. Review it again when you’re ready.';
  void _showInterruptedPayment({required bool clearedPreparation}) {
    final stage = _interrupted;
    _interrupted = null;
    if (clearedPreparation || stage == _SendStage.beforeWrite) {
      message = _stoppedBeforeWrite;
    } else if (stage == _SendStage.retry) {
      message = _retryStopped;
      if (outbox.items.length == 1) outcomeId = outbox.items.keys.single;
    } else if (stage != null || outbox.dispatchedId != null) {
      // Only the encrypted journal can identify a payment after unlock.
      // A retry may refer to any row. Don't infer its ID from row order.
      outcomeId =
          outbox.dispatchedId ??
          (outbox.items.length == 1 ? outbox.items.keys.single : null);
      message = stage == _SendStage.submitted ? '' : _uncertain;
    }
  }

  int captureFeedback = 0;
  bool get privateEntry => const {
    View.backup,
    View.restore,
    View.verify,
    View.skipVerification,
    View.checkBackup,
  }.contains(page);
  bool get tab => _tabs.contains(page);
  Arrival get arrival {
    if (reduced || privateEntry || page == View.lock || page == View.scan) {
      return Arrival.instant;
    }
    if (_traceEntry || _homeEntrance != _HomeEntrance.regular) {
      return Arrival.instant;
    }
    if (page == View.receive) return Arrival.stationary;
    if (page == View.send) return Arrival.ripple;
    return tab ? Arrival.tab : Arrival.detail;
  }

  bool busy = false, hidden = false, consent = false;
  bool _cancelling = false;
  bool? stored;
  String? owner, expected, auth, retryId;
  Outbox outbox = Outbox.empty;
  final _bitcoinReturns = <String, String>{};
  bool _returnsReadable = true;
  bool outboxStale = false;
  int? get retryRate => outbox.items[retryId]?.rate;
  bool get retryingOriginal => retryId != null;
  String message = '', prefix = '';
  List<int> words = <int>[];
  int _restoreCount = 24;
  bool _choosingCount = false;
  final positions = <int>[];
  final answers = <int>[];
  _SkipReview? _skipReview;
  bool statusFailed = false;
  bool needsPasscode = false;

  void clearAnswers() {
    answers.fillRange(0, answers.length, 0);
    answers.clear();
    prefix = '';
  }

  void startChallenge() {
    if (busy || page != View.backup || words.length != 24) return;
    clearAnswers();
    final order = List<int>.generate(24, (i) => i)..shuffle(Random.secure());
    positions
      ..clear()
      ..addAll(order.take(3));
    go(View.verify);
  }

  bool get _generatedBackup =>
      stored == false &&
      owner == null &&
      consent &&
      !restoring &&
      expected != null &&
      words.length == 24;

  Widget _skipLink() {
    final visit = _viewVisit;
    return TextButton(
      onPressed: () {
        if (!mounted ||
            busy ||
            visit != _viewVisit ||
            (page != View.backup && page != View.verify) ||
            !_generatedBackup) {
          return;
        }
        // Replace the private screen, so no word grid or typed answers
        // remain behind the warning. Back keeps the same generated wallet.
        clearAnswers();
        _skipReview = _SkipReview(page);
        feedback(SnugCue.warning);
        go(View.skipVerification);
      },
      child: const Text('Skip verification', textAlign: TextAlign.center),
    );
  }

  Widget _skipWarning() {
    final review = _skipReview!;
    bool current() =>
        mounted &&
        !busy &&
        page == View.skipVerification &&
        _skipReview == review;
    return HaloSkipWarning(
      acknowledged: review.acknowledged,
      onChanged: (value) {
        if (!current()) return;
        feedback();
        setState(() => review.acknowledged = value);
      },
      cancel: () {
        if (current()) back();
      },
      save: () {
        if (current()) unawaited(open(save: true, skip: review));
      },
    );
  }

  void _mutate(VoidCallback action) => setState(action);
  // Keep the dashboard choice separate from the in-flight payment draft.
  // ETH, for example, is not interchangeable with any of its contracts.
  Asset selected = Asset.btc;
  WatchedToken? _dashboardToken;
  Timer? _openingTokenTimer;
  void _finishSelection(Asset asset, WatchedToken? token) {
    assert(token == null || token.network == asset);
    _openingTokenTimer?.cancel();
    _openingTokenTimer = null;
    _needsInitialAsset = false;
    selected = asset;
    _dashboardToken = token;
  }

  List<DashboardHolding> _holdings(
    Map<Asset, BigInt?> units,
    FiatCurrency currency, {
    bool opening = false,
    bool leadIn = false,
  }) => dashboardHoldings(
    units,
    _fiat?.rates,
    currency,
    watch: networks?.watch,
    quoteFor: leadIn
        ? (token) => _traceVisit?.quotes[token.id]
        : _markets?.quote,
    concealed: hidden,
    opening: opening,
  );

  void _selectFirstHolding() {
    final first = _holdings(
      _dashboardUnits(_shownBitcoin),
      FiatCurrency.fromOptions(options),
    ).first;
    _finishSelection(first.asset, first.token);
  }

  void _watchChanged(NativeSession session) {
    if (!mounted || networks != session) return;
    _updateTokenPrices();
    _prepareActivityTokens(session);
    if (page == View.home) {
      setState(() {
        if (_dashboardToken != null &&
            !session.watch.tokens.contains(_dashboardToken)) {
          _selectFirstHolding();
          justSubmitted = outcomeId = _nativeUncertain = null;
        } else {
          _resolveInitialAsset();
        }
      });
    } else if (_custom != null && (page == View.send || page == View.receive)) {
      setState(() {});
    }
  }

  bool _needsInitialAsset = false;

  // A private dashboard uses the public default order until first reveal.
  // Offline access must still work without any network replies.
  bool get _choosingAsset =>
      _needsInitialAsset &&
      !hidden &&
      (onlineAllowed || updateState == 'checking' || updateState.isEmpty);

  // The rows and the initial choice must see exactly the same pending-send
  // limits and full precision amounts, even if the displayed values round.
  int? get _shownBitcoin => _initiallyEmpty ? 0 : displayedBalance;
  Map<Asset, BigInt?> _dashboardUnits(int? bitcoin) => {
    Asset.btc: bitcoin == null ? null : BigInt.from(bitcoin),
    for (final a in Asset.values.skip(1)) a: networks?.balance(a),
  };

  // Called in the state change that supplies the last input. Never infer
  // completion from an empty request queue: pending payments can delay a
  // network's first balance lookup. A failed read is a completed attempt.
  void _resolveInitialAsset() {
    if (!_choosingAsset || page != View.home || !onlineAllowed) return;
    final session = networks;
    if (session == null ||
        !session.connected ||
        (checked == null && readFailures == 0))
      return;
    final units = _dashboardUnits(_shownBitcoin);
    if (session.addresses.keys.any(
      (a) => units[a] == null && !session.unavailable(a),
    ))
      return;
    final watch = session.watch;
    final funded = watch.tokens.where((t) {
      final value = watch.reading(t)?.amount;
      return value != null &&
          !value.startsWith('-') &&
          value.contains(RegExp('[1-9]'));
    });
    if (_fiat?.awaitingRates == true &&
        units.values.where((u) => u != null && u > BigInt.zero).length +
                funded.length >
            1) {
      return;
    }
    // Give price and balance lookups a short grace period. A slow token
    // never blocks the wallet indefinitely or reselects itself afterwards.
    if (watch.loading ||
        (watch.connected &&
            watch.ready &&
            (watch.tokens.any(
                  (t) => !watch.failed(t) && watch.reading(t) == null,
                ) ||
                (_markets?.loading == true &&
                    funded.any((t) => _markets?.quote(t) == null))))) {
      _openingTokenTimer ??= Timer(const Duration(milliseconds: 1200), () {
        _openingTokenTimer = null;
        if (mounted &&
            networks == session &&
            _choosingAsset &&
            page == View.home &&
            onlineAllowed) {
          setState(_selectFirstHolding);
        }
      });
      return;
    }
    _selectFirstHolding();
  }

  NativeSession? networks;
  NativePlan? nativePlan;
  WatchedToken? _custom;
  bool _settingLimit = false;
  NativeFee _nativeFee = NativeFee.standard;
  NativeQuote? _nativeQuote;
  String? _nativeQuoteError, _maxDestination;
  bool _nativeMax = false, _quoting = false;
  Timer? _quoteTimer;
  int _quoteRequest = 0;
  final destinationTag = TextEditingController();
  String? get receiveAddress =>
      selected == Asset.btc ? owner : networks?.addresses[selected];
  // Resolve only a public Receive address, independent of dashboard selection.
  // Never substitute an address from another session or another chain.
  String? _buyAddress(Asset asset) {
    if (asset == Asset.btc) return owner;
    final session = networks;
    if (session == null || session.owner != owner) return null;
    final accounts = session.addresses;
    if (asset.evm &&
        (accounts[Asset.eth] != accounts[Asset.bnb] ||
            accounts[Asset.eth] != accounts[Asset.usdt])) {
      return null;
    }
    return accounts[asset];
  }

  final amountFocus = FocusNode();
  final to = TextEditingController(),
      amount = TextEditingController(),
      rate = TextEditingController();
  int? lastBalance;
  // First presentation only. Never persist a zero or use it to prepare a spend.
  bool _initiallyEmpty = false;
  FeeSpeed speed = FeeSpeed.standard;
  NetworkFees? feeTable;
  int? get feeRate => retryingOriginal ? retryRate : feeTable?[speed];
  bool pickingFee = false;
  // Revealing a figure to prepare a payment must not reveal the dashboard
  // or the next draft. Returning from the scanner or review keeps this draft.
  bool _sendBalanceShown = false;
  bool get _maskSend => hidden && !_sendBalanceShown;

  void _showSendBalance() {
    if (busy || page != View.send || pickingFee || !_maskSend) return;
    touch();
    feedback();
    setState(() => _sendBalanceShown = true);
  }

  DateTime? lastUpdate;
  bool loadingFee = false, usingMax = false;
  String? maxRecipient;
  bool get waitingForMax => usingMax && amount.text.isEmpty;

  // Only the public rate can be reused, never an amount or payment plan.
  // Review still fetches a new rate and checks all inputs again.
  NetworkFees? recentFees;
  Timer? rateExpiry;
  void useFees(NetworkFees? fees) {
    rateExpiry?.cancel();
    feeTable = recentFees = fees;
    rateExpiry = fees == null
        ? null
        : Timer(const Duration(seconds: 30), () {
            recentFees = null;
          });
  }

  Live? pricing;
  int quoteGeneration = 0;

  PaymentLog payments = PaymentLog.empty;
  FlowNotes notes = const FlowNotes();
  late final buyKey = GlobalKey<BuySandboxState>();
  final tokenKey = GlobalKey<TokenDashboardState>();
  final portfolioKey = GlobalKey<PortfolioActivityState>();
  final activityKey = GlobalKey<BitcoinResultsState>();
  Future<void> readLastBalance(String address, int id) async {
    try {
      final saved = await local
          .invokeListMethod<Object?>('readBalance', address)
          .timeout(const Duration(seconds: 2));
      guard(id);
      if (saved == null || (saved.length != 2 && saved.length != 3)) return;
      final value = saved[0] as int, time = saved[1] as int;
      if (value < 0 ||
          value > 2100000000000000 ||
          time < 1231006505000 ||
          time > DateTime.now().millisecondsSinceEpoch + 60000)
        return;
      lastBalance = value;
      lastUpdate = DateTime.fromMillisecondsSinceEpoch(time);
      if (saved.length == 3) {
        final cached = FlowNotes.read(saved[2] as String);
        payments = cached.$1;
        notes = cached.$2;
      }
    } catch (_) {
      /* Optional display data cannot prevent unlock. */
    }
  }

  Future<bool> saveDisplay({bool strict = false}) async {
    if (owner == null || lastBalance == null || lastUpdate == null)
      return false;
    try {
      return await local
              .invokeMethod<bool>('writeBalance', [
                owner,
                lastBalance,
                lastUpdate!.millisecondsSinceEpoch,
                notes.encode(payments, strict: strict),
              ])
              .timeout(const Duration(seconds: 2)) ==
          true;
    } catch (_) {
      // A display cache failure never affects spendable funds.
      return false;
    }
  }

  Future<bool> updateFlowNotes(FlowNotes next) async {
    if (owner == null ||
        page != View.activity ||
        hidden ||
        busy ||
        lastBalance == null ||
        lastUpdate == null)
      return false;
    final before = notes;
    setState(() => notes = next);
    final ok = await saveDisplay(strict: true);
    // A lock or wallet switch discards the entire session, including notes.
    if (!mounted || !identical(notes, next)) return false;
    if (!ok) setState(() => notes = before);
    return ok;
  }

  int? get displayedBalance {
    final confirmed = history?.balance ?? lastBalance;
    return confirmed == null ? null : payments.afterPendingSends(confirmed);
  }

  FiatFeed? _fiat;
  int _weekRefresh = 0;
  bool get _showPrices =>
      (page == View.home || (page == View.activity && networks != null)) &&
      owner != null &&
      onlineAllowed &&
      !hidden;

  TokenPriceFeed? _markets;
  void _updateTokenPrices() {
    final watch = networks?.watch;
    final open = widget.tokenPrices;
    if (!_showPrices ||
        open == null ||
        watch == null ||
        !watch.connected ||
        !watch.ready ||
        watch.tokens.isEmpty) {
      _markets?.close();
      _markets = null;
      return;
    }
    _markets ??= TokenPriceFeed(open, () {
      if (mounted && _showPrices) setState(_resolveInitialAsset);
    });
    _markets!.track(watch.tokens);
  }

  // The live Bitcoin sync already fills the Bitcoin ledger. Prepare the
  // remaining inputs in the same unlock, without mounting an offscreen tab
  // or waiting for history before showing the dashboard.
  void _prepareActivity() {
    final session = networks;
    if (page != View.home ||
        !_showPrices ||
        session == null ||
        !session.connected)
      return;
    final activity = session.activity;
    activity.prepareHistory(session);
    final open = widget.activityPrices;
    if (open != null) {
      activity.preparePrices(FiatCurrency.fromOptions(options), open);
    }
    _prepareActivityTokens(session);
  }

  void _prepareActivityTokens(NativeSession session) {
    if (page != View.home || !_showPrices || !session.connected) return;
    session.readActivityTokens();
    session.extendTokenChart(session.activityDays);
    final open = widget.activityTokenPrices;
    if (open != null) session.activity.syncTokens(session.watch, open);
  }

  void _updateFiatVisibility() {
    if (hidden || !onlineAllowed) networks?.activity.pausePrices();
    _updateTokenPrices();
    _prepareActivity();
    final open = widget.prices;
    if (open == null) {
      _resolveInitialAsset();
      return;
    }
    if (!_showPrices) {
      _fiat?.show(false);
      return;
    }
    _fiat ??= FiatFeed(open, () {
      if (mounted && _showPrices) setState(_resolveInitialAsset);
    });
    _fiat!.show(true);
    _resolveInitialAsset();
  }

  // Recalculate from exactly the satoshis displayed above, including pending
  // sends. Fiat is never saved to the wallet, journal or a payment plan.
  String? _fiatValue(int? shown, FiatCurrency currency) {
    if (hidden || widget.prices == null || updateState == 'offline')
      return null;
    if (shown == null || snapshotStale || !onlineAllowed) return '—';
    return _fiat?.rates?.format(shown, currency) ?? '—';
  }

  void remember(AddressHistory h, DateTime when, {Plan? submitted}) {
    _ackClocks.removeWhere((id, _) => !outbox.items.containsKey(id));
    _initiallyEmpty = false;
    lastBalance = h.balance;
    lastUpdate = when;
    payments = payments.update(
      h,
      outbox.items.keys.toSet(),
      pending: outbox.items,
    );
    payments = payments.restorePending(outbox.items);
    if (submitted != null) {
      payments = payments.submitted(
        submitted.txid,
        submitted.amount + submitted.fee,
        submitted.fee,
      );
    }
    // A submission is shown on acknowledgement, but the durable journal
    // must be written before the optional display cache.
    if (submitted == null) unawaited(saveDisplay());
  }

  // An explicitly approved retry preserves the original attempt date. Time
  // the new acknowledgement separately and discard these clocks on lock.
  final _ackClocks = <String, Stopwatch>{};

  // Indexing is a short read-only grace period. Never infer acceptance from
  // elapsed time or from a missing ID, or suppress a conflicting spend.
  Set<String> get indexing {
    if (outbox.items.isEmpty) return const {};
    final now = DateTime.now();
    final ids = <String>{};
    for (final p in payments.entries) {
      if (!p.acknowledged || p.missing || p.height != null) continue;
      final start = outbox.items[p.txid]?.firstAttemptAt;
      final age =
          _ackClocks[p.txid]?.elapsed ??
          (start == null ? null : now.difference(start));
      if (age != null && !age.isNegative && age < const Duration(minutes: 2)) {
        ids.add(p.txid);
      }
    }
    if (ids.isNotEmpty && history != null) {
      ids.removeAll(history!.entries.map((tx) => tx.txid));
    }
    return ids;
  }

  Future<bool> replaceJournal(
    String address,
    Outbox expected,
    Outbox next,
  ) async {
    final written = await local
        .invokeMethod<bool>('replacePending', [address, expected.raw, next.raw])
        .timeout(const Duration(seconds: 8));
    return written == true;
  }

  // Called only before this attempt could write any bytes. The expected journal
  // includes a one-off attempt token. Even a late reply after locking cannot
  // clear a retry, another payment, or an unrelated session's newer snapshot.
  Future<void> abandonPreparation(
    String address,
    ({Outbox staged, Outbox dispatch}) attempt,
    Outbox previous,
    int session,
  ) async {
    try {
      // A failed storage call can have committed before losing its reply.
      // Identify the exact state before attempting any compare-and-replace.
      final current = valid(session) && !outboxStale
          ? outbox.raw
          : await local
                .invokeMethod<String>('pending', address)
                .timeout(const Duration(seconds: 8));
      final Outbox expected;
      if (current == attempt.staged.raw) {
        expected = attempt.staged;
      } else if (current == attempt.dispatch.raw) {
        expected = attempt.dispatch;
      } else {
        if (valid(session)) outboxStale = true;
        return;
      }
      final restored = await replaceJournal(address, expected, previous);
      if (valid(session)) {
        if (restored) outbox = previous;
        outboxStale = !restored;
      }
    } catch (_) {
      if (valid(session)) outboxStale = true;
    }
  }

  Future<void> persist(Outbox next, int session, {bool verify = false}) async {
    guard(session);
    if (outboxStale) throw StateError('Reopen');
    if (!verify && next.raw == outbox.raw) return;
    try {
      final written = await replaceJournal(owner!, outbox, next);
      guard(session);
      if (written != true) throw StateError('Storage');
      outbox = next;
      _bitcoinReturns.removeWhere((id, _) => !next.items.containsKey(id));
    } catch (_) {
      if (valid(session)) outboxStale = true;
      rethrow;
    }
  }

  // Only retry reads. The single user-approved broadcast has no retry timer.
  static const _delays = [5, 10, 20, 30];
  int readFailures = 0, feeFailures = 0;
  Timer? feeTimer;

  Duration retryDelay(int failures) {
    final wait = Duration(
      seconds: _delays[failures.clamp(0, _delays.length - 1)],
    );
    final pause = ServiceLimits.remaining(ServiceGroup.bitcoin);
    return pause > wait ? pause : wait;
  }

  void stopPricing() {
    ++quoteGeneration;
    feeTimer?.cancel();
    feeTimer = null;
    feeFailures = 0;
    pricing?.close();
    pricing = null;
    loadingFee = false;
  }

  void resetMaximum({bool keepText = false}) {
    if (usingMax && !keepText) amount.clear();
    usingMax = false;
    maxRecipient = null;
  }

  // A Max tap may precede the address or fee. Wait for both, then use
  // exactly the same recipient-specific calculation as the review step.
  // Never silently transfer an existing Max choice to another address.
  void resolveMaximum() {
    if (!usingMax || page != View.send || busy) return;
    final recipient = BitcoinAddress.parse(to.text)?.text;
    if (maxRecipient != null && maxRecipient != recipient) {
      resetMaximum();
      return;
    }
    if (!waitingForMax) return;
    maxRecipient = recipient;
    if (refreshing) return;
    if (!canPrepare || retryingOriginal) {
      resetMaximum();
      return;
    }
    final price = feeRate;
    if (price == null || recipient == null) return;
    try {
      final sweep = Plan.maximum(owner!, funds, recipient, price);
      amount.text = btcInput(sweep.amount);
    } on FormatException {
      // paymentFields displays the validator's reason.
      resetMaximum();
    }
  }

  void selectMaximum() {
    if (busy ||
        page != View.send ||
        retryingOriginal ||
        _maskSend ||
        !hasFunds) {
      return;
    }
    feedback();
    setState(() {
      if (waitingForMax) {
        resetMaximum();
      } else {
        amount.clear();
        usingMax = true;
        maxRecipient = null;
        resolveMaximum();
      }
      message = '';
    });
    FocusScope.of(context).unfocus();
  }

  // Never let the balance cache supply payment inputs. Reuse the result
  // while typing, invalidating on a new snapshot, reservation or retry.
  (AddressHistory, Outbox, String?)? fundKey;
  List<Coin> readyCoins = const [];
  String? coinError;
  List<Coin> get funds {
    final h = history;
    if (h == null || outboxStale) return const [];
    final key = (h, outbox, retryId);
    if (fundKey != key) {
      fundKey = key;
      coinError = null;
      try {
        readyCoins = _guardChange(outbox.available(h, retry: retryId));
      } on FormatException catch (e) {
        readyCoins = const [];
        coinError = e.message;
      }
    }
    return readyCoins;
  }

  List<Coin> _guardChange(List<Coin> coins) => coins
      .where(
        (c) =>
            !_bitcoinReturns.containsKey(c.txid) &&
            (_returnsReadable || !outbox.items.containsKey(c.txid)),
      )
      .toList(growable: false);
  int get availableSats => funds.fold<int>(0, (sum, c) => sum + c.sats);
  bool get waitingForChange {
    final h = history;
    if (h == null || retryingOriginal || outboxStale) return false;
    final known = h.entries.map((t) => t.txid).toSet();
    return outbox.items.values.any(
      (p) =>
          p.accepted &&
          p.change > 0 &&
          !known.contains(p.id) &&
          !outbox.items.values.any(
            (other) => other.inputs.containsKey('${p.id}:1'),
          ),
    );
  }

  String? get sendHold {
    final h = history;
    if (outboxStale)
      return 'Lock and reopen your wallet to check pending payments.';
    if (h == null) return null;
    if (h.pendingTruncated ||
        h.entries.length != h.confirmedCount + h.pendingCount) {
      return 'Sending requires a complete payment history.';
    }
    if (funds.isNotEmpty) return null;
    if (coinError != null) return coinError;
    if (waitingForChange)
      return 'Checking your change. It will be available when the network sees your payment.';
    if (outbox.items.isNotEmpty || h.pendingCount != 0)
      return 'No more Bitcoin is available to send yet.';
    if (h.balance > 0) return 'These funds need more confirmations.';
    return 'Receive Bitcoin to start sending.';
  }

  // A previous live snapshot can start a fee lookup alongside a refresh.
  // A display-only balance can never enable Max or supply payment inputs.
  bool get hasFunds => onlineAllowed && !snapshotStale && sendHold == null;
  bool get canPrepare => !refreshing && hasFunds;

  void startPricingIfReady() {
    if (selected != Asset.btc) return;
    if (mounted &&
        page == View.send &&
        owner != null &&
        !busy &&
        !retryingOriginal &&
        !loadingFee &&
        feeTimer == null &&
        feeRate == null &&
        onlineAllowed &&
        !snapshotStale) {
      unawaited(loadFee());
    }
  }

  void retryFee() {
    feeTimer?.cancel();
    feeTimer = Timer(retryDelay(feeFailures++), () {
      feeTimer = null;
      startPricingIfReady();
    });
  }

  Future<void> loadFee() async {
    if (!onlineAllowed) return;
    if (ServiceLimits.remaining(ServiceGroup.bitcoin) > Duration.zero) {
      retryFee();
      return;
    }
    final gen = ++quoteGeneration;
    final client = pricing = widget.connect();
    setState(() => loadingFee = true);
    NetworkFees? result;
    try {
      result = await client.fees().timeout(const Duration(seconds: 14));
    } catch (_) {
    } finally {
      client.close();
      if (mounted && gen == quoteGeneration && page == View.send) {
        setState(() {
          pricing = null;
          loadingFee = false;
          useFees(result);
          if (feeRate == null) {
            retryFee();
          } else {
            feeFailures = 0;
            resolveMaximum();
          }
        });
      }
    }
  }

  Widget costLine(
    String label,
    int? sats, {
    bool strong = false,
    bool beforePicker = false,
  }) => Padding(
    padding: EdgeInsets.only(top: 8, bottom: beforePicker ? 2.5 : 8),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        Text(
          label,
          style: TextStyle(
            color: strong ? const Color(0xff161d37) : const Color(0xff465572),
            fontWeight: strong ? FontWeight.bold : FontWeight.normal,
            fontSize: strong ? 16.5 : 14.7,
            letterSpacing: -.22,
          ),
        ),
        QuotedValue(sats == null ? '—' : bitcoinText(sats), strong: strong),
      ],
    ),
  );

  // Share the actual coin selection, recipient script and change calculation
  // between the three comparisons and Send. Never reuse a preview for signing.
  ({Plan? maximum, Plan? draft, String? error}) priceDraft(
    int? price, {
    bool sweep = false,
  }) {
    final n = parseBtc(amount.text);
    final recipient = BitcoinAddress.parse(to.text);
    Plan? maximum, draft;
    String? error;
    if (canPrepare && price != null && recipient != null) {
      try {
        final coins = funds;
        maximum = Plan.maximum(owner!, coins, recipient.text, price);
        if (sweep) {
          draft = maximum;
        } else if (n != null && n > 0) {
          draft = outbox.payment(owner!, coins, recipient.text, n, price);
        }
      } on FormatException catch (e) {
        error = e.message;
      }
    }
    return (maximum: maximum, draft: draft, error: error);
  }

  void customiseFee() {
    if (!mounted ||
        owner == null ||
        page != View.send ||
        busy ||
        pickingFee ||
        retryingOriginal)
      return;
    FocusScope.of(context).unfocus();
    feedback();
    touch();
    setState(() => pickingFee = true);
  }

  void finishPicking([FeeSpeed? choice]) {
    if (!mounted ||
        !pickingFee ||
        page != View.send ||
        busy ||
        owner == null ||
        retryingOriginal)
      return;
    touch();
    setState(() {
      pickingFee = false;
      if (choice == null || choice == speed) return;
      feedback();
      speed = choice;
      ++edit;
      message = '';
      // Only recompute automatic amounts. Keep an explicitly typed amount
      // even if the newly selected rate puts it over the available balance.
      if (usingMax) {
        amount.clear();
        resolveMaximum();
      }
      // A retry for a missing speed can still be in flight. It must
      // not overwrite the user's new choice or change its calculated Max.
      if (feeRate != null) stopPricing();
    });
    startPricingIfReady();
  }

  FeePreview feePreview(FeeSpeed option) {
    final price = feeTable?[option];
    // Public rates remain selectable. An exact fee for a no-change payment
    // can expose the entire input when added to the typed amount.
    if (_maskSend) {
      return FeePreview(rate: price, cost: null, overBalance: false);
    }
    final preview = priceDraft(price, sweep: usingMax);
    final estimate =
        preview.draft ?? (amount.text.isEmpty ? preview.maximum : null);
    final maximum = preview.maximum;
    final n = parseBtc(amount.text);
    return FeePreview(
      rate: price,
      cost: estimate?.fee,
      overBalance:
          !usingMax && n != null && maximum != null && n > maximum.amount,
    );
  }

  // Max is the best net payment, not necessarily a whole-wallet sweep.
  // Very small deposits or the transaction limits can leave coins behind.
  Widget? maximumWarning(Plan? sweep) {
    if (!usingMax || sweep == null || retryingOriginal) return null;
    final left = availableSats - sweep.amount - sweep.fee;
    if (left > 0) {
      return InlineAdvice(
        hidden
            ? 'Max leaves some Bitcoin in this wallet. Check your balance after sending.'
            : 'Max leaves ${bitcoinText(left)} in this wallet. Check your balance after sending.',
        warning: true,
      );
    }
    if ((history?.pendingCount ?? 0) > 0 ||
        (displayedBalance ?? 0) > availableSats) {
      return const InlineAdvice(
        'Max only sends available Bitcoin. Check your balance again after payments confirm.',
      );
    }
    return null;
  }

  List<Widget> paymentFields(Widget available, List<Widget> notices) {
    final n = parseBtc(amount.text);
    final recipient = BitcoinAddress.parse(to.text);
    final hold = refreshing ? null : sendHold;
    final legacy = retryingOriginal && retryRate == null;
    final price = legacy ? int.tryParse(rate.text) : feeRate;
    final preview = priceDraft(price);
    final maximum = preview.maximum, draft = preview.draft;
    String? error = preview.error;
    if (amount.text.isNotEmpty &&
        n == null &&
        amount.text != '.' &&
        amount.text != ',')
      error = 'Enter a BTC amount with up to 8 decimal places.';
    if (to.text.isNotEmpty &&
        recipient == null &&
        (to.text.length >= 26 || amount.text.isNotEmpty))
      error = 'Enter a valid Bitcoin address.';
    final cost = _maskSend
        ? null
        : draft?.fee ?? (amount.text.isEmpty ? maximum?.fee : null);
    final canMax =
        !_maskSend &&
        !retryingOriginal &&
        hasFunds &&
        (maximum != null || recipient == null || price == null || refreshing);
    return [
      // Preserve the address → amount editing sequence. Present the amount
      // above the address, with its available balance and any notices.
      FocusTraversalGroup(
        policy: WidgetOrderTraversalPolicy(),
        child: Column(
          verticalDirection: VerticalDirection.up,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...notices,
                TraceReveal(
                  TracePart.recipient,
                  child: const Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: Text(
                      'Bitcoin address',
                      style: TextStyle(
                        fontSize: 16.7,
                        fontWeight: FontWeight.bold,
                        height: 1.3,
                        letterSpacing: -.42,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TraceReveal(
                  TracePart.field,
                  child: SendAddressField(
                    controller: to,
                    onScan: scan,
                    onNext: amountFocus.requestFocus,
                    captureFeedback: captureFeedback,
                    onChanged: (_) => setState(() {
                      ++edit;
                      captureFeedback = 0;
                      resolveMaximum();
                      message = '';
                    }),
                  ),
                ),
              ],
            ),
            RippleAmount(
              controller: amount,
              focus: amountFocus,
              selected: usingMax,
              waiting: waitingForMax,
              onMaximum: canMax ? selectMaximum : null,
              balance: available,
              onShowBalance: _maskSend ? _showSendBalance : null,
              onChanged: (_) => setState(() {
                resetMaximum(keepText: true);
                message = '';
              }),
            ),
          ],
        ),
      ),
      // Leave the scanner and amount in easy reach together on short phones.
      SizedBox(height: MediaQuery.sizeOf(context).height < 750 ? 16 : 26),
      if (legacy) ...[
        TextField(
          controller: rate,
          onTapOutside: (_) => FocusScope.of(context).unfocus(),
          keyboardType: TextInputType.number,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Original fee rate · sat/vB',
          ),
        ),
        const SizedBox(height: 16),
      ],

      TraceReveal(
        TracePart.fees,
        child: SnugSurface(
          radius: 25,
          padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!retryingOriginal) ...[
                costLine(
                  'Max after fee',
                  _maskSend ? null : maximum?.amount,
                  beforePicker: true,
                ),
                NetworkFeeRow(
                  speed: speed,
                  // A public rate is useful before pricing is possible.
                  // An invalid draft has no cost. Keep that slot empty so
                  // the row cannot reflow beneath an active address scan.
                  rate: (recipient == null || !hasFunds || _maskSend)
                      ? price
                      : null,
                  onPressed: customiseFee,
                  cost: cost,
                  loading: loadingFee && feeFailures == 0,
                ),
              ] else
                costLine('Network fee', cost),
              if (retryingOriginal)
                const Divider(height: 18)
              else
                const Padding(
                  padding: EdgeInsets.only(bottom: 5.5),
                  child: Divider(height: 7),
                ),
              costLine(
                'Total to pay',
                _maskSend || draft == null ? null : draft.amount + draft.fee,
                strong: true,
              ),
            ],
          ),
        ),
      ),
      TraceReveal(
        TracePart.hint,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (error != null) InlineAdvice(error, warning: true),
                  if (hold != null)
                    InlineAdvice(hold)
                  else if (error == null && _maskSend)
                    const InlineAdvice(
                      'Show your balance to see Max and the total fee.',
                    )
                  else if (error == null && waitingForMax)
                    InlineAdvice(
                      recipient == null
                          ? 'Max selected. Enter a Bitcoin address.'
                          : 'Calculating Max after the network fee…',
                    )
                  else if (maximumWarning(draft) case final warning?)
                    warning
                  else if (error == null && recipient == null)
                    const Text(
                      'Enter an address to calculate the total fee\nand the most you can send.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.35,
                        color: Snug.muted,
                        height: 1.38,
                      ),
                    )
                  else if (error == null &&
                      maximum != null &&
                      amount.text.isEmpty)
                    const InlineAdvice(
                      'Fee shown for Max. It updates as you type.',
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      // A separate layout slot keeps Review at the bottom when space permits.
      KeyedSubtree(
        key: const ValueKey('review-action'),
        child: TraceReveal(
          TracePart.review,
          child: Settle(
            enabled: !reduced && !_traceEntry,
            travel: 8,
            duration: Pace.forward,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(2, 12, 2, 0),
              child: SilkPaymentButton(
                label: 'Review payment',
                action: draft == null
                    ? null
                    : () => sync(review: true, quoted: draft),
              ),
            ),
          ),
        ),
      ),
    ];
  }

  int epoch = 0, edit = 0;
  AddressHistory? history;
  DateTime? checked;
  Plan? plan;
  Stopwatch? reviewClock;
  final _silkReviewKey = GlobalKey<SilkReviewState>();
  bool get _showSilkReview => page == View.review && !busy && !_settingLimit;
  Timer? idle, refreshTimer, expiryTimer, sessionTimer;
  bool expired = false;
  bool get snapshotStale => history == null || expired;

  // No wallet network calls before authentication and a fresh version check.
  // The offline option lasts only until the wallet locks.
  bool connected = false;
  bool get onlineAllowed =>
      updateState != 'offline' &&
      (connected ||
          (!kReleaseMode &&
              !widget.checkUpdates &&
              widget.connect != Live.new));
  String updateState = '';
  bool openingStore = false, storeFailed = false;
  int connectionRequest = 0;

  Future<void> connectWallet() async {
    if (busy ||
        owner == null ||
        page != View.home ||
        onlineAllowed ||
        updateState == 'checking' ||
        updateState == 'offline' ||
        updateState == 'required' ||
        openingStore) {
      return;
    }
    final operation = ++connectionRequest;
    bool current() =>
        mounted && operation == connectionRequest && owner != null;
    setState(() {
      updateState = 'checking';
      storeFailed = false;
    });
    String? result;
    try {
      result = await local
          .invokeMethod<String>('checkForUpdate')
          .timeout(const Duration(seconds: 14));
      if (!current()) return;
      if (_localReview && !_directApk && result == 'unlisted') {
        // Only a private USB test install without a recorded Play version
        // may consume a one-use grant for this authenticated visit.
        final allowed = await local
            .invokeMethod<bool>('allowUnlisted')
            .timeout(const Duration(seconds: 3));
        result = allowed == true ? 'ok' : 'unavailable';
      }
    } catch (_) {
      result = 'unavailable';
    }
    if (!current()) return;
    setState(() {
      connected = result == 'ok';
      updateState = switch (result) {
        'required' => 'required',
        'ok' => 'ok',
        _ => 'unavailable',
      };
    });
    _updateFiatVisibility();
    if (connected) {
      networks?.online();
      sessionTimer?.cancel();
      sessionTimer = Timer(
        const Duration(minutes: 15),
        () => lock(idleLock: true),
      );
      // Navigating to Receive or Activity must not lose the initial refresh.
      // Defer reads during backup verification, removal and settings changes.
      refreshDue = true;
      refreshIfDue();
      _prepareActivity();
    }
  }

  Future<void> openStore() async {
    if (owner == null || updateState != 'required' || openingStore) return;
    final operation = ++connectionRequest;
    setState(() => openingStore = true);
    bool opened;
    try {
      opened =
          await local
              .invokeMethod<bool>('openUpdate')
              .timeout(const Duration(seconds: 10)) ==
          true;
    } catch (_) {
      opened = false;
    }
    if (!mounted || operation != connectionRequest) return;
    setState(() {
      openingStore = false;
      storeFailed = !opened;
    });
  }

  Widget connectionCard() {
    final required = updateState == 'required';
    const unavailable = _directApk
        ? 'Could not check for updates at coinsnug.com. Check your internet connection and try again. You can still view your address and verify your backup.'
        : 'Could not check for updates. You can still view your address and verify your backup.';
    const update = _directApk
        ? 'Install the latest Android version from coinsnug.com to go online. Your address and backup check are still available offline.'
        : 'Install the latest CoinSnug version to go online. Your address and backup check are still available offline.';
    return card([
      note(
        required ? 'Update required' : 'Wallet offline',
        required ? update : unavailable,
        Icons.shield_outlined,
      ),
      if (storeFailed)
        const Text(
          _directApk
              ? 'Could not open coinsnug.com. Visit https://coinsnug.com/download/android/ in your browser.'
              : 'Could not open Google Play. Find CoinSnug in Google Play to update.',
        ),
      if (required)
        button(
          _directApk ? 'Open coinsnug.com' : 'Open Google Play',
          openingStore ? null : openStore,
        )
      else
        button('Check again', connectWallet),
    ]);
  }

  void markChecked([Duration age = Duration.zero]) {
    expiryTimer?.cancel();
    final remaining = const Duration(seconds: 90) - age;
    expired = remaining <= Duration.zero;
    if (expired) return;
    expiryTimer = Timer(remaining, () {
      if (!mounted || owner == null) return;
      setState(() {
        expired = true;
        refreshDue = true;
      });
      refreshIfDue();
    });
  }

  bool refreshDue = false, manualRefresh = false;

  // Keep the pull feedback in the header, clear of the balance and eye.
  RefreshIndicatorStatus? walletPull;

  void showWalletPull(RefreshIndicatorStatus? status) {
    if (!mounted || page != View.home) return;
    // A rapid release can finish a bounce during layout. Update the header
    // after that frame, only if this is still the same wallet and page.
    final binding = WidgetsBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      final visit = _viewVisit;
      binding.addPostFrameCallback((_) {
        if (_currentTab(View.home, visit)) showWalletPull(status);
      });
      return;
    }
    if (status == RefreshIndicatorStatus.armed &&
        walletPull != RefreshIndicatorStatus.armed &&
        !busy &&
        !refreshing) {
      feedback(SnugCue.impact);
    }
    setState(() {
      walletPull = switch (status) {
        RefreshIndicatorStatus.done || RefreshIndicatorStatus.canceled => null,
        _ => status,
      };
    });
  }

  // Share one mark across the initial connection gate and Bitcoin read.
  // Automatic polls and retries after a failure stay quiet.
  bool get _connectingWallet =>
      _choosingAsset ||
      updateState == 'checking' ||
      (onlineAllowed && refreshing && checked == null && readFailures == 0);

  Widget pullFeedback(RefreshIndicatorStatus status) => SizedBox(
    width: 34,
    child: Center(
      child: AnimatedOpacity(
        opacity: status == RefreshIndicatorStatus.drag ? .6 : 1,
        duration: reduced ? Duration.zero : Snug.quick,
        child: SnugLoader.send(
          SendMotion.process,
          immediate: true,
          label: switch (status) {
            RefreshIndicatorStatus.drag => 'Pull to refresh',
            RefreshIndicatorStatus.armed => 'Release to refresh',
            _ => 'Refreshing balance and payments',
          },
        ),
      ),
    ),
  );

  Future<void> pullWallet() async {
    if (!mounted || page != View.home || owner == null || busy || refreshing)
      return;
    if (updateState == 'unavailable') {
      await connectWallet();
      return;
    }
    if (_showPrices) {
      setState(() => _weekRefresh++);
      _fiat?.pull();
      _markets?.pull();
    }
    await Future.wait([
      sync(keepNotice: true),
      if (onlineAllowed && networks != null) networks!.refresh(),
    ]);
  }

  BitcoinReader? _activityReader;

  void _stopActivityProbe() {
    _activityReader?.close();
    _activityReader = null;
  }

  Future<void> _refreshActivityBitcoin() async {
    final open = widget.activityReader;
    if (open == null ||
        _activityReader != null ||
        page != View.activity ||
        !onlineAllowed ||
        hidden ||
        refreshing ||
        busy ||
        readFailures > 0 ||
        ServiceLimits.remaining(ServiceGroup.bitcoin) > Duration.zero)
      return;
    final before = history;
    if (before != null && !snapshotStale && outbox.items.isEmpty) {
      // This read may only trigger a new full sync. It never replaces the
      // spending snapshot, marks it fresh, or moves the normal refresh timer.
      final probe = _activityReader = open();
      final visit = epoch;
      try {
        if (!await probe.activityChanged(before)) return;
      } on ProbeFailure catch (error) {
        // Different orders inside a block can require independent cursors.
        if (error != ProbeFailure.disagreement) return;
      } catch (_) {
        return;
      } finally {
        probe.close();
        if (_activityReader == probe) _activityReader = null;
      }
      if (!mounted ||
          visit != epoch ||
          !identical(history, before) ||
          page != View.activity ||
          !onlineAllowed ||
          hidden ||
          refreshing ||
          busy ||
          readFailures > 0 ||
          ServiceLimits.remaining(ServiceGroup.bitcoin) > Duration.zero)
        return;
    }
    refreshDue = true;
    refreshIfDue();
  }

  // Chain reads never extend the idle timeout or replace a payment review.
  void refreshIfDue() {
    if (!mounted || !refreshDue || owner == null || busy || refreshing) return;
    final waitingToSend =
        selected == Asset.btc &&
        page == View.send &&
        (snapshotStale ||
            (!retryingOriginal && (sendHold != null || waitingForChange)));
    if (waitingToSend ||
        const [View.home, View.activity, View.receive].contains(page)) {
      unawaited(sync(keepNotice: true));
    }
  }

  void scheduleRefresh({required bool failed}) {
    refreshTimer?.cancel();
    if (owner == null) return;
    final followUp = failed || indexing.isNotEmpty;
    if (!followUp) readFailures = 0;
    final wait = followUp
        ? retryDelay(readFailures++)
        : const Duration(seconds: 30);
    refreshTimer = Timer(wait, () {
      refreshDue = true;
      refreshIfDue();
    });
  }

  Live? link;
  @override
  void initState() {
    super.initState();
    _trace = AnimationController(
      vsync: this,
      duration: GoldTrace.duration,
      value: 1,
    );
    _thread = AnimationController(
      vsync: this,
      duration: GoldThread.duration,
      value: 1,
    );
    intro = AnimationController(vsync: this, duration: Pace.launch);
    halo = AnimationController(vsync: this, duration: haloLockTime, value: 1)
      ..addListener(animateHalo);
    if (defaultTargetPlatform == TargetPlatform.android) {
      unawaited(readLaunchMotion());
      // The storage probe and decoding can complete in either order.
      // Never infer an empty wallet while waiting for the native vault.
      final ready = widget.launchReady;
      if (ready != null) {
        launchArtworkReady = false;
        unawaited(
          ready.then((_) {
            if (!mounted) return;
            setState(() => launchArtworkReady = true);
            startEntryIfReady();
          }),
        );
      }
    } else {
      intro.value = 1;
    }
    WidgetsBinding.instance.addObserver(this);
    lifecycle.setMethodCallHandler((call) async {
      if (!mounted) return false;
      if (call.method == 'hideRecoveryWords') {
        if (_review != null) closeFolio();
        return true;
      }
      if (call.method == 'lockForCapture') {
        setState(() {
          reset();
          stored = null;
        });
        return true;
      }
      if (call.method == 'showLock') {
        if (page != View.lock || auth != null || owner != null) {
          lock();
        } else if (!returningFromBackground && !busy && stored == null) {
          unawaited(status());
        }
        // The native app-switcher cover stays until a safe frame is drawn.
        await WidgetsBinding.instance.endOfFrame;
        return mounted && page == View.lock && owner == null;
      }
      throw MissingPluginException();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) status();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      if (!intro.isCompleted) intro.value = 1;
      if (!_thread.isCompleted) _thread.value = 1;
      if (!_trace.isCompleted) _trace.value = 1;
      endHalo();
    }
  }

  void touch() {
    idle?.cancel();
    if (page != View.lock)
      idle = Timer(
        Duration(seconds: owner == null ? 300 : folioTimes[(options >> 4) & 3]),
        () => lock(idleLock: true),
      );
  }

  void forget() {
    _restoreCount = 24;
    _choosingCount = false;
    _skipReview = null;
    clearAnswers();
    positions.clear();
    words.fillRange(0, words.length, 0);
    words.clear();
    prefix = '';
  }

  void reset({bool coverLaunch = false}) {
    ++_viewVisit;
    _assetExtentAfter = null;
    if (_sending != null) _interrupted = _sending;
    _sending = null;
    _notificationPrompt = null;
    _notificationAnswered = false;
    keepLockDuringCheck = false;
    showWalletOptions = false;
    ++connectionRequest;
    connected = openingStore = storeFailed = expired = false;
    updateState = '';
    expiryTimer?.cancel();
    expiryTimer = null;
    sessionTimer?.cancel();
    sessionTimer = null;
    endHalo();
    if (coverLaunch) {
      // Stop at the same public frame as the native scene cover. Never
      // force the artwork visible between inactive and hidden.
      intro.value = 0;
    } else if (!intro.isCompleted) {
      intro.value = 1;
    }
    openingWallet = false;
    _setupApproved = false;
    unawaited(lifecycle.invokeMethod<void>('close').catchError((Object _) {}));
    _stopNativePricing(reset: true);
    networks?.close();
    networks = null;
    _finishSelection(Asset.btc, null);
    _custom = null;
    _settingLimit = false;
    nativePlan = null;
    destinationTag.clear();
    _markets?.close();
    _markets = null;
    _fiat?.close();
    _fiat = null;
    folio?.close();
    folio = null;
    _clearRecovery();
    sheets.clear();
    sessionScroll = PageStorageBucket();
    walletPull = null;
    outcomeVisit = 0;
    approving = null;
    justSubmitted = null;
    _nativeUncertain = null;
    outcomeId = null;
    _endTrace();
    _homeEntrance = _HomeEntrance.regular;
    if (!_thread.isCompleted) _thread.value = 1;
    captureFeedback = 0;
    backFrom = null;
    backOffset.value = 0;
    if (page == View.scan) stopCamera();
    stopPricing();
    useFees(null);
    speed = FeeSpeed.standard;
    pickingFee = false;
    _sendBalanceShown = false;
    _initiallyEmpty = false;
    lastBalance = null;
    outbox = Outbox.empty;
    _bitcoinReturns.clear();
    _returnsReadable = true;
    _ackClocks.clear();
    outboxStale = false;
    fundKey = null;
    readyCoins = const [];
    coinError = null;
    lastUpdate = null;
    payments = PaymentLog.empty;
    notes = const FlowNotes();
    retryId = null;
    resetMaximum();
    refreshTimer?.cancel();
    refreshTimer = null;
    readFailures = 0;
    refreshDue = manualRefresh = false;
    refreshing = writingOptions = false;
    ++epoch;
    ++edit;
    idle?.cancel();
    _stopActivityProbe();
    link?.close();
    link = null;
    _cancelApproval();
    owner = expected = null;
    history = null;
    plan = null;
    checked = null;
    reviewClock = null;
    forget();
    to.clear();
    amount.clear();
    rate.clear();
    page = View.lock;
    statusFailed = false;
    typed.clear();
    clearRemovalCheck();
    understands = restoring = false;
    hidden = consent = busy = _cancelling = false;
    message = '';
  }

  void lock({
    bool manual = false,
    bool idleLock = false,
    bool returnToSetup = false,
  }) {
    if (!mounted) return;
    final seal = owner != null && (manual || idleLock);
    final animate =
        !returningFromBackground &&
        !reduced &&
        (seal || returnToSetup || (idleLock && stored == false));
    ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
    setState(() {
      // Close the session and remove private state before painting the lock.
      reset();
      keepLockDuringCheck = seal;
      if (animate) {
        departure = seal ? HaloExit.seal : HaloExit.setup;
        manualPulse = manual && seal;
        halo.duration = seal ? haloLockTime : haloBackTime;
        halo.forward(from: 0);
      }
    });
    status();
  }

  @override
  void dispose() {
    lifecycle.setMethodCallHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    reset();
    _trace.dispose();
    _thread.dispose();
    halo.dispose();
    intro.dispose();
    backOffset.dispose();
    typed.dispose();
    destinationTag.dispose();
    to.dispose();
    amount.dispose();
    amountFocus.dispose();
    rate.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // The system can temporarily move focus away for device approval or
    // a permission prompt. Hidden, paused and detached always close it.
    if (s == AppLifecycleState.inactive &&
        (auth != null || askingCamera || _notificationPrompt?.call() == true)) {
      return;
    }
    if (s == AppLifecycleState.resumed && _notificationAnswered) {
      _notificationPrompt = null;
    }
    if (s != AppLifecycleState.resumed) {
      returningFromBackground =
          defaultTargetPlatform == TargetPlatform.android &&
          s != AppLifecycleState.detached;
      ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
      setState(() {
        reset(coverLaunch: returningFromBackground && !reduced);
        stored = null;
      });
      return;
    }
    if (returningFromBackground) {
      // Consume this return once. A fresh vault result selects either
      // Infinity or Silk Wave, with the same timing as a cold start.
      returningFromBackground = false;
      startEntryIfReady();
    }
    if (page == View.lock && !busy && stored == null) status();
  }

  bool valid(int id) => mounted && epoch == id;
  void guard(int id) {
    if (!valid(id)) throw StateError('Closed');
  }

  Future<void> status() async {
    if (busy || page != View.lock) return;
    final id = ++epoch;
    setState(() {
      if (statusFailed) message = '';
      needsPasscode = false;
      statusFailed = false;
      busy = true;
      stored = null;
    });
    try {
      final identity = await local
          .invokeMethod<String>('checkStorage')
          .timeout(const Duration(seconds: 10));
      guard(id);
      if (identity != 'btc-mainnet-v1') throw StateError('Storage');
      // The first frame can arrive before the Android activity is active.
      // Only retry a read that was interrupted or temporarily busy.
      for (final delay in const [0, 120, 250, 500, 900, 1500]) {
        if (delay != 0)
          await Future<void>.delayed(Duration(milliseconds: delay));
        guard(id);
        final reply = await vault
            .invokeMethod<String>('statusBTC')
            .timeout(const Duration(seconds: 12));
        guard(id);
        if (reply == 'interrupted' || reply == 'busy') continue;
        needsPasscode = reply == 'passcode' || reply == 'setup';
        stored = switch (reply) {
          'empty' || 'absent' => false,
          'stored' => true,
          _ => null,
        };
        if (stored == false) _interrupted = null;
        break;
      }
    } catch (_) {
      // An unreadable record must never be treated as an empty wallet.
    } finally {
      if (valid(id)) {
        setState(() {
          busy = false;
          statusFailed = stored == null;
          if (statusFailed) message = '';
          if (stored == false || statusFailed) keepLockDuringCheck = false;
        });
        startEntryIfReady();
      }
    }
  }

  Future<Uint8List> unlock(String method, int id, [Uint8List? input]) async {
    String? token;
    try {
      guard(id);
      token = challenge();
      auth = token;
      // All subsequent approvals must match the authenticated wallet. A save
      // must return the original size, even if another size is also valid.
      final requiredCount = input == null
          ? folio?.wordCount
          : recoveryWordCountForBytes(input.length);
      final job = vault.invokeMethod<Object?>(
        method,
        input == null ? token : [token, input],
      );
      input?.fillRange(0, input.length, 0);
      final r = await job
          .then((r) {
            if (r is List && r.length == 3 && r[2] is Uint8List) {
              final bytes = r[2] as Uint8List;
              final count = recoveryWordCountForBytes(bytes.length);
              try {
                if (valid(id) &&
                    auth == token &&
                    r[0] == method &&
                    r[1] == token &&
                    count != null &&
                    (requiredCount == null || count == requiredCount))
                  return Uint8List.fromList(bytes);
              } finally {
                try {
                  bytes.fillRange(0, bytes.length, 0);
                } catch (_) {}
              }
            }
            if (r == 'passcode' || r == 'setup') throw const _PasscodeNeeded();
            if ((method.startsWith('send') ||
                    method == 'returnBTC' ||
                    method == 'cancelETH' ||
                    method == 'cancelBNB' ||
                    method == 'transferCustom' ||
                    method == 'setTrustLimit') &&
                (r == 'cancelled' || r == 'interrupted')) {
              throw _PaymentStop.approvalInterrupted;
            }
            throw StateError('Approval incomplete');
          })
          .timeout(const Duration(seconds: 65));
      return r;
    } finally {
      input?.fillRange(0, input.length, 0);
      if (auth == token) auth = null;
    }
  }

  Future<void> open({
    bool save = false,
    bool offline = false,
    _SkipReview? skip,
  }) async {
    if (busy || stored != !save) return;
    final creating =
        save && (page == View.verify || page == View.skipVerification);
    if (skip != null && (!save || page != View.skipVerification)) return;
    if (save) {
      if (!creating &&
          (page != View.restore ||
              _choosingCount ||
              words.length != _restoreCount ||
              prefix.isNotEmpty)) {
        return;
      }
      if (creating && !_generatedBackup) return;
      if (!backupValid(words)) return;
      if (page == View.skipVerification) {
        if (skip == null || skip != _skipReview || !skip.acknowledged) return;
        _skipReview = null;
      } else if (page == View.verify) {
        if (positions.length != 3 || answers.length != 3 || expected == null)
          return;
        if (positions.asMap().entries.any(
          (e) => words[e.value] != answers[e.key],
        )) {
          feedback(SnugCue.warning);
          setState(() {
            clearAnswers();
            message = 'Those words didn’t match. Check the word numbers and try again.';
          });
          return;
        }
        clearAnswers();
      }
    }
    final id = ++epoch;
    setState(() {
      busy = true;
      openingWallet = !save;
      message = '';
    });
    Uint8List? bytes;
    try {
      if (save) {
        final beat = setupBeat(haloApprovalTime);
        await WidgetsBinding.instance.endOfFrame;
        guard(id);
        final address = await rebuildFromEntropy(verifiedEntropy(words));
        guard(id);
        if (creating && expected != address) {
          throw StateError('Unexpected wallet');
        }
        await beat;
        guard(id);
        expected = address;
        final input = verifiedEntropy(words);
        forget();
        bytes = await unlock('saveBTC', id, input);
      } else {
        // Commit a public frame before the system prompt. Android can restore
        // focus before the vault and local reads finish.
        await WidgetsBinding.instance.endOfFrame;
        guard(id);
        bytes = await unlock('openBTC', id);
      }
      guard(id);
      // Start only after a successful save or restore. Let the existing work
      // run during the cycle so slow devices don't pay for it a second time.
      final afterApproval = save ? setupBeat(haloSetupCycle) : null;
      if (save) setState(() => _setupApproved = true);
      // Derive the public accounts once. Only the existing vault owns
      // persistent recovery material. A non-BTC failure leaves BTC usable.
      final nativeFactory = widget.nativeConnect;
      Map<Asset, String>? accounts;
      if (nativeFactory != null) {
        try {
          accounts = await nativeAddresses(Uint8List.fromList(bytes));
        } catch (_) {
          accounts = null;
        }
        guard(id);
      }
      final wordCount = recoveryWordCountForBytes(bytes.length)!;
      final result = await rebuildFromEntropy(bytes);
      guard(id);
      if (save && result != expected) throw StateError('Mismatch');
      final last = await local
          .invokeMethod<String>('pending', result)
          .timeout(const Duration(seconds: 8));
      guard(id);
      if (last == null) throw StateError('History');
      int? legacyRate;
      if (Outbox.isLegacy(last)) {
        final rate = await local
            .invokeMethod<int>('pendingRate', last)
            .timeout(const Duration(seconds: 2))
            .catchError((Object _) => null);
        guard(id);
        if (rate != null && rate > 0 && rate <= 1000) legacyRate = rate;
      }
      final journal = Outbox.decode(last, legacyRate: legacyRate);
      final interrupted = journal.beforeDispatch;
      if (interrupted != null) {
        // A staging marker can never authorise a network submission. A
        // dispatch marker, even one with no reply, is deliberately retained.
        if (!await replaceJournal(result, journal, interrupted)) {
          throw StateError('Pending payments changed');
        }
        guard(id);
      }
      outbox = interrupted ?? journal;
      if (outbox.items.isNotEmpty && nativeFactory != null) {
        await _loadBitcoinReturns(result, id);
        guard(id);
      }
      if (nativeFactory != null && accounts != null) {
        late final NativeSession session;
        session = NativeSession(result, accounts, local, nativeFactory, () {
          if (!mounted || networks != session || owner != result) return;
          setState(() {
            _resolveInitialAsset();
            final key = _nativeUncertain;
            if (key == null ||
                page != View.home ||
                selected == Asset.btc ||
                message != _uncertain)
              return;
            final status = networks?.statusFor(selected, key);
            if (status != null && status != NativeStatus.unknown) {
              message = '';
              _nativeUncertain = null;
            }
          });
        });
        networks = session;
        session.tokenLog.addListener(() {
          if (mounted &&
              networks == session &&
              page == View.home &&
              _showPrices) {
            session.extendTokenChart(session.activityDays);
          }
        });
        session.watch.addListener(() => _watchChanged(session));
        unawaited(session.watch.load());
        unawaited(session.loadActivity());
        try {
          await session.restore();
        } catch (_) {
          // The public addresses remain usable. Sending fails closed.
        }
        guard(id);
      }
      final prefs = await local
          .invokeMethod<int>('preferences')
          .timeout(const Duration(seconds: 4))
          .catchError((Object _) => null);
      guard(id);
      // Display preferences are optional. Keep amounts private on read failure.
      options = prefs != null && prefs >= 0 && prefs <= 191 ? prefs : 1;
      hidden = (options & 1) != 0;
      await readLastBalance(result, id);
      guard(id);
      if (afterApproval != null) {
        // Saved preferences can enable Reduce Motion during the local reads.
        if (reduced) endHalo();
        await afterApproval;
        guard(id);
      }
      payments = payments.restorePending(outbox.items);
      // Only a newly generated wallet starts empty, with or without the
      // optional word check. Local records always take priority.
      _initiallyEmpty = creating && last.isEmpty && lastBalance == null;
      _needsInitialAsset = !offline && !_initiallyEmpty && networks != null;
      stored = true;
      owner = result;
      updateState = offline ? 'offline' : '';
      folio = FolioStore(local, result, () {
        if (mounted && (page == View.settings || page == View.backupMatched)) {
          setState(() {});
        }
      }, wordCount: wordCount);
      unawaited(precacheImage(folioArt, context));
      feedback(SnugCue.success);
      expected = null;
      if (save) {
        _interrupted = null;
      } else {
        _showInterruptedPayment(clearedPreparation: interrupted != null);
      }
      _showPage(
        View.home,
        opening: !save
            ? _HomeEntrance.unlock
            : page == View.restore
            ? _HomeEntrance.restore
            : _HomeEntrance.create,
      );
      touch();
    } catch (error) {
      if (valid(id)) {
        // A cancelled unlock returns to the settled lock screen. It is
        // not a foreground transition and must not replay the entrance.
        reset();
        keepLockDuringCheck = !save;
        message = error is _PasscodeNeeded
            ? 'Set up an Android screen lock before saving or opening a wallet.'
            : 'Wallet closed. Check authentication and storage.';
        await status();
      }
    } finally {
      bytes?.fillRange(0, bytes.length, 0);
      if (valid(id))
        setState(() {
          openingWallet = false;
          _setupApproved = false;
          busy = false;
        });
    }
    if (valid(id) && page == View.home && owner != null && !offline) {
      if (onlineAllowed) networks?.online();
      unawaited(onlineAllowed ? sync(keepNotice: true) : connectWallet());
      _prepareActivity();
    }
  }

  Future<void> create() async {
    if (busy || stored != false || !consent || page != View.notice || restoring)
      return;
    final id = ++epoch;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      forget();
      final beat = setupBeat(haloCreateTime);
      await WidgetsBinding.instance.endOfFrame;
      guard(id);
      // Take ownership of the generated list. forget() wipes it when the
      // challenge ends, including when the user locks or leaves setup.
      words = newBackup();
      final a = await rebuildFromEntropy(verifiedEntropy(words));
      guard(id);
      await beat;
      guard(id);
      expected = a;
      page = View.backup;
      touch();
    } catch (_) {
      if (valid(id)) {
        forget();
        message = 'Setup failed. Start again.';
      }
    } finally {
      if (valid(id)) setState(() => busy = false);
    }
  }

  void go(
    View next, {
    String? retryOriginal,
    bool walletOptions = false,
    bool fromShortcut = false,
  }) {
    if (!mounted || busy || next == page || departure != null) return;
    if (owner == null && _tabs.contains(next)) return;
    if (fromShortcut && (page != View.home || owner == null)) return;
    if (next == View.send && !onlineAllowed) return;
    if (next == View.buy && (!sandboxBuyEnabled || owner == null || !tab))
      return;
    if (retryOriginal != null) {
      _finishSelection(Asset.btc, null);
      _custom = null;
    }
    if ((next == View.receive || next == View.send) && receiveAddress == null)
      return;
    if (page == View.review) {
      nativePlan = null;
      reviewClock = null;
    }
    if (next == View.home && selected != Asset.btc) {
      to.clear();
      amount.clear();
      destinationTag.clear();
    }
    // Scanner returns, Edit payment and retries keep their own entrance.
    final trace = fromShortcut && retryOriginal == null
        ? _measureTrace(next)
        : null;
    justSubmitted = null;
    _nativeUncertain = null;
    outcomeId = null;
    direction =
        next == View.home ||
            page == View.scan ||
            page == View.review ||
            (next == View.settings &&
                (page == View.privacy || backupScreen || removalScreen)) ||
            (tab && next.index < page.index)
        ? -1
        : 1;
    if (page == View.send) {
      pickingFee = false;
      captureFeedback = 0;
      stopPricing();
    }
    if (page == View.checkBackup || next == View.checkBackup) forget();
    if (next == View.home) retryId = null;
    if (next == View.send &&
        (page == View.home || page == View.activity || page == View.receive)) {
      _sendBalanceShown = false;
      _stopNativePricing(reset: true);
      destinationTag.clear();
      amount.clear();
      rate.clear();
      to.clear();
      resetMaximum();
      if (retryOriginal != null && !canReviewOriginal(retryOriginal)) return;
      if (retryOriginal != null) {
        try {
          final original = outbox.originalPayment(history!, retryOriginal);
          if (original != null) {
            to.text = original.recipient;
            amount.text = btcInput(original.amount);
          }
        } on FormatException {
          setState(
            () => message = 'The original payment could not be verified.',
          );
          return;
        }
      }
      retryId = retryOriginal;
      speed = FeeSpeed.standard;
      feeTable = retryingOriginal ? null : recentFees;
    }
    if (tab && _tabs.contains(next)) {
      feedback();
    } else if (next == View.notice ||
        next == View.receive ||
        (next == View.send && tab) ||
        next == View.checkBackup) {
      feedback(SnugCue.impact);
    }
    ++edit;
    setState(() {
      sheets.clear();
      _showPage(next);
      if (trace != null) {
        _traceVisit = trace;
        _trace.forward(from: 0);
      }
      showWalletOptions = next == View.privacy && walletOptions;
      message = '';
      plan = null;
      touch();
    });
    if (next == View.send && selected != Asset.btc) _requestNativeQuote();
    if (next == View.notice) unawaited(precacheImage(folioArt, context));
    if (next == View.settings) unawaited(folio?.load());
    if (next == View.activity) unawaited(_refreshActivityBitcoin());
    refreshIfDue();
    startPricingIfReady();
  }

  bool get backupScreen => const {
    View.checkBackup,
    View.checkingBackup,
    View.backupMatched,
    View.backupMismatch,
    View.backupError,
  }.contains(page);

  // Only the same safe destinations as the visible Back button. Never start
  // a gesture over a recovery word, scanner, approval or deletion workflow.
  bool get canSwipeBack =>
      defaultTargetPlatform == TargetPlatform.android &&
      !busy &&
      _review == null &&
      auth == null &&
      const {
        View.send,
        View.review,
        View.receive,
        View.buy,
        View.activity,
        View.settings,
        View.privacy,
        View.notice,
      }.contains(page);

  Widget _activity() {
    final bitcoin = BitcoinResults(
      key: activityKey,
      stale: snapshotStale,
      verifiedAt: lastUpdate,
      offline: !onlineAllowed,
      approved: outbox.items,
      recovery: outbox.items.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PendingNotice(
                  outbox: outbox,
                  history: snapshotStale ? null : history,
                  indexing: indexing,
                ),
                for (final id in outbox.items.keys)
                  if (!payments.entries.any(
                    (e) => e.txid == id && !e.missing,
                  )) ...[
                    const SizedBox(height: 12),
                    Text(
                      onlineAllowed
                          ? 'Checking payment status'
                          : 'Payment status unknown',
                      style: Snug.action,
                    ),
                    SelectableText(id),
                    if (canReviewOriginal(id))
                      button(
                        'Review same transaction',
                        () => go(View.send, retryOriginal: id),
                        plain: true,
                      ),
                  ],
              ],
            ),
      owner: owner,
      notes: notes,
      onNotesChanged: updateFlowNotes,
      onInteraction: touch,
      history: payments,
      initiallyEmpty: _initiallyEmpty,
      retryable: outbox.items.keys.where(canReviewOriginal).toSet(),
      reviewOriginal: (id) => go(View.send, retryOriginal: id),
      sats: useSats,
      refreshing: refreshing && manualRefresh,
      refresh: () => sync(manual: true, keepNotice: true),
    );
    final session = networks;
    if (session == null) return bitcoin;
    return PortfolioActivity(
      key: portfolioKey,
      openMarket: widget.activityPrices,
      openTokenMarket: widget.activityTokenPrices,
      bitcoinReturns: Map.unmodifiable(_bitcoinReturns),
      reviewReturn: _returnsReadable ? _reviewBitcoinReturn : null,
      submitReturn: _submitBitcoinReturn,
      cancelPayment: (quote, visible) async {
        final visit = epoch;
        final state = portfolioKey.currentState;
        bool active() =>
            valid(visit) &&
            !hidden &&
            onlineAllowed &&
            networks == session &&
            page == View.activity &&
            state != null &&
            portfolioKey.currentState == state &&
            visible();
        if (busy || auth != null || !active())
          throw const NativeError(
            'Open this payment again to review cancellation.',
          );
        touch();
        setState(() {
          busy = true;
          _cancelling = true;
        });
        try {
          await session.requestCancellation(quote, () async {
            try {
              return await unlock(
                quote.network == Asset.eth ? 'cancelETH' : 'cancelBNB',
                visit,
              );
            } catch (_) {
              throw const NativeError(
                'Approval interrupted. No cancellation was submitted.',
              );
            }
          }, active);
        } finally {
          if (valid(visit)) {
            setState(() {
              busy = false;
              _cancelling = false;
            });
            touch();
          }
        }
      },
      bitcoinInfo: (id) =>
          history?.entries.where((entry) => entry.txid == id).firstOrNull,
      bitcoin: bitcoin,
      bitcoinSyncing: refreshing || busy,
      session: session,
      btc: snapshotStale ? null : history?.balance,
      adjusted: snapshotStale ? null : displayedBalance,
      currency: FiatCurrency.fromOptions(options),
      rates: _fiat?.rates,
      waitingForBalances:
          (refreshing && (snapshotStale || history == null)) ||
          (_fiat?.rates == null && _fiat?.loading == true),
      tokenPrices: _markets,
      refresh: () async {
        if (!onlineAllowed || page != View.activity || hidden) return;
        _fiat?.pull();
        _markets?.pull();
        await Future.wait([
          sync(manual: true, keepNotice: true),
          session.refresh(),
        ]);
      },
    );
  }

  void back() {
    if (page == View.restore && !busy && _choosingCount) {
      setState(() => _choosingCount = false);
      return;
    }
    if (departure != null) return;
    if (_showSilkReview && _silkReviewKey.currentState?.dismissPanel() == true)
      return;
    if (!busy && page == View.skipVerification && _skipReview != null) {
      go(_skipReview!.from);
      return;
    }
    if (sandboxBuyEnabled &&
        page == View.buy &&
        buyKey.currentState?.dismissPanel() == true) {
      return;
    }
    if (page == View.home && tokenKey.currentState?.dismissPanel() == true)
      return;
    if (pickingFee && page == View.send) {
      finishPicking();
      return;
    }
    if (page == View.settings && sheets.isNotEmpty) {
      closeFolio();
      return;
    }
    if (page == View.activity &&
        (activityKey.currentState?.dismissPanel() == true ||
            portfolioKey.currentState?.dismissPanel() == true))
      return;
    if (removalScreen && !busy) {
      cancelRemoval();
      return;
    }
    if (backupScreen) {
      go(View.settings);
      return;
    }
    if (page == View.scan) {
      leaveCamera();
      return;
    }
    if (!busy && page == View.privacy) {
      go(owner == null ? View.lock : View.settings);
      return;
    }
    if (!busy && owner != null && page != View.home) {
      go(page == View.review ? View.send : View.home);
      return;
    }
    if (page != View.lock || busy)
      lock(
        returnToSetup: const {
          View.notice,
          View.backup,
          View.verify,
          View.skipVerification,
          View.restore,
        }.contains(page),
      );
    else
      SystemNavigator.pop();
  }

  Future<void> sync({
    bool review = false,
    bool keepNotice = false,
    bool manual = false,
    Plan? quoted,
  }) async {
    if (busy || refreshing || owner == null || !onlineAllowed) return;
    if (review &&
        (selected != Asset.btc ||
            page != View.send ||
            pickingFee ||
            !canPrepare ||
            (retryingOriginal && !outbox.items.containsKey(retryId))))
      return;
    _stopActivityProbe();
    refreshTimer?.cancel();
    refreshDue = false;
    final id = ++epoch;
    final client = link = widget.connect();
    final retry = retryId;
    final destination = to.text;
    final value = parseBtc(amount.text);
    setState(() {
      busy = review;
      refreshing = !review;
      manualRefresh = manual;
      if (!keepNotice) message = '';
    });
    try {
      final h = await client.sync(owner!);
      guard(id);
      if (h.address.text != owner) throw StateError('Address');
      final before = outbox;
      final next = before.reconcile(h);
      await persist(next, id);
      guard(id);
      history = h;
      markChecked();
      checked = DateTime.now();
      remember(h, checked!);
      unawaited(_observeConfirmations(h));
      // Never infer success from a shorter journal. A different payment
      // can confirm, or a conflicting spend can retire a reservation.
      final target = page == View.home
          ? outcomeId
          : (page == View.send || page == View.scan)
          ? retryId
          : null;
      if (target != null) {
        final exact = h.entries.where((tx) => tx.txid == target).firstOrNull;
        if (before.items.containsKey(target) &&
            !next.items.containsKey(target)) {
          message = exact?.height != null ? '' : _conflict;
          if (message == _conflict) justSubmitted = null;
          outcomeId = null;
        } else if (exact != null &&
            Outbox.historyComplete(h) &&
            (retryingOriginal ||
                message == _uncertain ||
                message == _retryStopped)) {
          // Once found, the balance line and Activity carry the status.
          message = '';
          outcomeId = null;
        }
      }
      // If the original has appeared, never reinterpret its form as a new send.
      if (retryingOriginal &&
          (page == View.send || page == View.scan) &&
          (!outbox.items.containsKey(retryId) ||
              h.entries.any((e) => e.txid == retryId))) {
        if (page == View.scan) stopCamera();
        ++edit;
        outcomeVisit++;
        if (!Outbox.historyComplete(h)) message = _uncertain;
        outcomeId = retryId;
        retryId = null;
        amount.clear();
        to.clear();
        rate.clear();
        feeTable = null;
        _showPage(View.home);
        return;
      }
      if (review) {
        final hold = sendHold;
        if (hold != null) {
          message = hold;
          resetMaximum();
          return;
        }
        if (value == null || quoted == null) return;
        // Never reprice a retry. A fresh payment must still match the
        // exact rate for the speed chosen in this draft.
        if (retry == null) {
          NetworkFees? latest;
          try {
            latest = await client.fees().timeout(const Duration(seconds: 14));
          } catch (_) {
            // The existing bounded retry path handles a missing estimate.
          }
          guard(id);
          useFees(latest);
          if (feeRate == null) {
            resetMaximum();
            retryFee();
            return;
          }
        }
        final fee = retry == null ? feeRate! : quoted.rate;
        if (fee != quoted.rate) {
          resetMaximum();
          message =
              'Network fee updated. Check the new total before continuing.';
          return;
        }
        try {
          final coins = funds;
          final fresh = usingMax
              ? Plan.maximum(owner!, coins, destination, fee)
              : outbox.payment(owner!, coins, destination, value, fee);
          if (fresh.binding != quoted.binding || fresh.amount != value) {
            resetMaximum();
            message = 'Your funds changed. Check the updated amount and fee.';
            return;
          }
          plan = fresh;
        } on FormatException catch (e) {
          resetMaximum();
          message = e.message;
          return;
        }
        if (retry != null && plan!.txid != retry) {
          plan = null;
          message = 'This would create a different payment. Only the original transaction can be retried.';
          return;
        }
        direction = 1;
        _showPage(View.review);
        reviewClock = Stopwatch()..start();
        touch();
      }
    } catch (_) {
      if (valid(id)) {
        history = null;
        expiryTimer?.cancel();
        // The form is still a draft during the automatic balance retry.
        // There is no submission outcome to announce at this point.
        if (page == View.send && !retryingOriginal) {
          stopPricing();
          useFees(null);
          resetMaximum();
        }
      }
    } finally {
      client.close();
      if (valid(id)) {
        setState(() {
          // Background BTC reads can finish during another asset’s approval.
          if (review) busy = false;
          refreshing = manualRefresh = false;
          link = null;
          if (!review) resolveMaximum();
          scheduleRefresh(failed: history == null);
          _resolveInitialAsset();
        });
        // Send may have opened while the dashboard lookup was in flight.
        if (!review) startPricingIfReady();
      }
    }
  }

  Future<void> send() async {
    final p = plan;
    if (!onlineAllowed ||
        busy ||
        page != View.review ||
        p == null ||
        p.source != owner ||
        outboxStale ||
        (retryingOriginal && retryId != p.txid))
      return;
    final id = ++epoch;
    final binding = p.binding;
    final client = link = widget.connect();
    setState(() {
      busy = true;
      approving = p.amount;
      plan = null;
      message = '';
    });
    Uint8List? bytes;
    var submissionStarted = false;
    var acknowledged = false;
    final retry = retryId;
    _sending = retry == null ? _SendStage.beforeWrite : _SendStage.retry;
    var reason =
        'Your device couldn’t complete approval. Unlock and review the payment again.';
    outcomeId = retry;
    try {
      void fresh() {
        guard(id);
        if (reviewClock!.elapsed >= bitcoinReviewWindow)
          throw _PaymentStop.expired;
      }

      fresh();
      bytes = await unlock('sendBTC', id);
      fresh();
      reason =
          'The wallet couldn’t sign this payment. Lock and reopen the wallet.';
      final wire = await signPayment(bytes, p, binding);
      bytes.fillRange(0, bytes.length, 0);
      fresh();
      reason = 'We couldn’t verify your balance. Check your connection and refresh the wallet.';
      final h = await client.sync(owner!);
      final observed = DateTime.now();
      final preflightAge = Stopwatch()..start();
      fresh();
      if (h.address.text != owner) throw StateError('Changed');
      reason = 'The available funds no longer match this payment. Review the amount and fee again.';
      final snapshot = outbox.reconcile(h);
      final available = _guardChange(snapshot.available(h, retry: retryId));
      final finalPlan = usingMax
          ? Plan.maximum(owner!, available, p.recipient, p.rate)
          : snapshot.payment(owner!, available, p.recipient, p.amount, p.rate);
      if (finalPlan.binding != binding) throw StateError('Changed');
      // Keep a new payment recoverable while opening the connection. A
      // retry was already potentially sent, so never roll it back.
      final attempt = retry == null ? snapshot.prepare(p) : null;
      try {
        reason =
            'The payment record couldn’t be saved. Lock and reopen the wallet.';
        if (attempt == null) {
          await persist(snapshot.reserve(p, retry: retry), id, verify: true);
        } else {
          await persist(attempt.staged, id);
        }
        fresh();
        reason = 'Couldn’t connect to submit the payment. Check your connection and review it again.';
        await client.broadcast(
          wire,
          p.txid,
          beforeWrite: () async {
            fresh();
            if (submissionStarted) throw StateError('Already dispatched');
            if (attempt != null) {
              reason = 'The payment record couldn’t be saved. Lock and reopen the wallet.';
              await persist(attempt.dispatch, id);
              fresh();
            }
            // From this point even a socket error could be a lost reply.
            submissionStarted = true;
            _sending = _SendStage.uncertain;
            outcomeId = p.txid;
          },
        );
        if (!submissionStarted) throw StateError('Missing dispatch');
      } catch (_) {
        if (!submissionStarted && attempt != null) {
          await abandonPreparation(p.source, attempt, snapshot, id);
        }
        rethrow;
      }
      guard(id);
      _sending = _SendStage.submitted;
      final accepted = outbox.acknowledge(p.txid);
      // The provider returned the exact signed TXID. Keep the last verified
      // outputs and their original expiry, with the dispatch inputs held.
      // Show the debit now. No new action is permitted during the commit.
      setState(() {
        history = h;
        checked = observed;
        markChecked(preflightAge.elapsed);
        _ackClocks[p.txid] = Stopwatch()..start();
        remember(h, observed, submitted: p);
        justSubmitted = p.txid;
        acknowledged = true;
        outcomeVisit++;
        _showPage(View.home);
        approving = null;
      });
      try {
        await persist(accepted, id);
      } catch (_) {
        guard(id);
        // Broadcast already succeeded. Keep its debit visible and block new
        // sends until the durable reservation is reloaded on the next unlock.
        outbox = accepted;
        message = 'Reopen the wallet to verify the saved payment record before sending again.';
      }
      guard(id);
      unawaited(saveDisplay());
      feedback(SnugCue.success);
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
    } catch (error) {
      if (valid(id)) {
        // The write boundary takes priority over all error codes. Neither a
        // timeout nor a cancelled retry proves the original was not sent.
        if (_sending == _SendStage.submitted) {
          message = 'Reopen the wallet to verify the saved payment record before sending again.';
        } else if (submissionStarted) {
          message = _uncertain;
        } else if (retry != null) {
          message = _retryStopped;
        } else {
          if (outboxStale) {
            reason = 'Lock and reopen the wallet to check pending payments.';
          } else if (error == _PaymentStop.expired) {
            reason =
                'The payment review expired. Review the amount and fee again.';
          } else if (error == _PaymentStop.approvalInterrupted) {
            reason = 'Device approval was cancelled or interrupted.';
          } else if (error == ProbeFailure.limited) {
            reason = 'The Bitcoin service is busy. Wait a moment, then refresh the wallet.';
          } else if (error == ProbeFailure.disagreement) {
            reason = 'The Bitcoin services disagreed. Wait for a fresh balance check.';
          }
          message = 'Nothing sent. $reason';
        }
        feedback(SnugCue.warning);
      }
    } finally {
      bytes?.fillRange(0, bytes.length, 0);
      client.close();
      if (valid(id))
        setState(() {
          busy = false;
          approving = null;
          _sending = null;
          if (!acknowledged) outcomeVisit++;
          _showPage(View.home);
          retryId = null;
          if (!acknowledged || outboxStale) history = null;
          amount.clear();
          rate.clear();
          to.clear();
          touch();
        });
    }
    if (valid(id) && owner != null && page == View.home)
      unawaited(sync(keepNotice: true));
  }

  static const scanner = MethodChannel('com.coinsnug.bitcoin/scan');
  int options = 0;
  bool writingOptions = false, refreshing = false, askingCamera = false;
  ui.Image? preview;
  int turns = 0;
  bool get useSats => (options & 2) != 0;

  FolioStore? folio;
  final sheets = <FolioPage>[];
  bool returningToSheet = false;
  _RecoveryReview? _review;

  void _cancelApproval() {
    final id = auth;
    auth = null;
    if (id != null) {
      unawaited(
        vault.invokeMethod<void>('cancel1120', id).catchError((Object _) {}),
      );
    }
  }

  void _clearRecovery() {
    final visit = _review;
    if (visit == null) return;
    _review = null;
    visit.expiry?.cancel();
    final indices = visit.indices;
    visit.indices = null;
    indices?.fillRange(0, indices.length, 0);
    if (visit.request != null && auth == visit.request) _cancelApproval();
  }

  Future<void> _revealBackup(_RecoveryReview visit) async {
    final id = epoch, address = owner, store = folio;
    bool active() =>
        valid(id) &&
        _review == visit &&
        owner == address &&
        store == folio &&
        page == View.settings &&
        sheets.isNotEmpty &&
        sheets.last == FolioPage.reveal;
    if (!active() ||
        address == null ||
        store == null ||
        auth != null ||
        busy ||
        visit.pending ||
        visit.indices != null ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)
      return;
    setState(() {
      visit.pending = true;
      visit.error = null;
    });
    List<int>? candidate;
    try {
      final approval = unlock('revealBackup', id);
      visit.request = auth;
      final bytes = await approval;
      try {
        if (!active()) return;
        candidate = await recoveryForOwner(bytes, address);
      } finally {
        bytes.fillRange(0, bytes.length, 0);
      }
      if (!active()) return;
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        closeFolio();
        return;
      }
      setState(() {
        visit.indices = candidate;
        candidate = null;
        // Scrolling and other interactions must not extend this deadline.
        visit.expiry = Timer(const Duration(seconds: 60), () {
          if (active()) closeFolio();
        });
      });
    } catch (_) {
      if (active()) {
        visit.error =
            'Your words stayed hidden. Check your phone and try again.';
      }
    } finally {
      final discard = candidate;
      discard?.fillRange(0, discard.length, 0);
      visit.request = null;
      if (active()) setState(() => visit.pending = false);
    }
  }

  void openFolio(FolioPage pane) {
    if (page != View.settings || busy || owner == null || sheets.contains(pane))
      return;
    if (_review != null) return;
    if (pane == FolioPage.reveal &&
        (sheets.isEmpty ||
            sheets.last != FolioPage.backup ||
            auth != null ||
            folio == null))
      return;
    touch();
    feedback();
    setState(() {
      returningToSheet = false;
      if (pane == FolioPage.reveal) _review = _RecoveryReview();
      sheets.add(pane);
    });
  }

  void closeFolio() {
    if (page != View.settings || sheets.isEmpty) return;
    setState(() {
      _clearRecovery();
      sheets.removeLast();
      returningToSheet = sheets.isNotEmpty;
    });
  }

  Future<bool> changeSetting(int mask, int bits) async {
    final session = folio;
    if (writingOptions ||
        session == null ||
        owner == null ||
        page != View.settings)
      return false;
    final next = (options & ~mask) | bits;
    if (next == options) return true;
    setState(() {
      writingOptions = true;
      message = '';
    });
    try {
      if (await local
              .invokeMethod<bool>('setPreferences', next)
              .timeout(const Duration(seconds: 5)) !=
          true) {
        throw StateError('settings');
      }
      if (!mounted || session != folio) return false;
      setState(() {
        options = next;
        if (mask == 1) hidden = bits != 0;
        if (mask == 48) touch();
      });
      if (mask == 1) _updateFiatVisibility();
      if (page == View.settings && mask != 4 && mask != 48) feedback();
      return true;
    } catch (_) {
      if (mounted &&
          session == folio &&
          page == View.settings &&
          mask != 48 &&
          mask != FiatCurrency.mask) {
        setState(() => message = 'Couldn’t save this setting. Try again.');
      }
      return false;
    } finally {
      if (mounted && session == folio) setState(() => writingOptions = false);
    }
  }

  void stopCamera() {
    askingCamera = false;
    preview?.dispose();
    preview = null;
    unawaited(scanner.invokeMethod<void>('stop').catchError((Object _) {}));
  }

  void leaveCamera({String? address, String notice = ''}) {
    if (page != View.scan) return;
    stopCamera();
    go(View.send);
    if (address != null) {
      feedback();
      to.text = address;
      captureFeedback++;
    }
    if (selected == Asset.btc) {
      resolveMaximum();
    } else if (address != null) {
      _nativeRecipientChanged();
    }
    message = notice;
  }

  Future<void> scan() async {
    if (page != View.send || busy || owner == null) return;
    FocusScope.of(context).unfocus();
    go(View.scan);
    final token = edit;
    bool active() =>
        mounted && token == edit && page == View.scan && owner != null;
    try {
      askingCamera = true;
      final allowed = await scanner
          .invokeMethod<bool>('permit')
          .timeout(const Duration(seconds: 40));
      if (!active()) return;
      // A permission dialog may return before the Android activity resumes.
      for (
        var n = 0;
        n < 30 &&
            WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;
        n++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (!active()) return;
      }
      askingCamera = false;
      if (allowed != true) {
        leaveCamera(
          notice: 'Allow camera access in Android settings to scan, or paste an address.',
        );
        return;
      }
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)
        throw StateError('inactive');
      final result = await scanner
          .invokeMethod<String>('start')
          .timeout(const Duration(seconds: 4));
      if (!active()) return;
      if (result != 'ok') throw StateError('Camera');
      final timer = Stopwatch()..start();
      while (active()) {
        await Future<void>.delayed(const Duration(milliseconds: 95));
        if (!active()) return;
        if (timer.elapsed.inSeconds >= (preview == null ? 9 : 45)) {
          leaveCamera(
            notice: 'Scan timed out. Try again or paste the address.',
          );
          return;
        }
        final data = await scanner
            .invokeMethod<Object>('frame')
            .timeout(const Duration(seconds: 3));
        if (!active()) return;
        if (data == null) continue;
        if (data is String) {
          if (selected != Asset.btc) {
            try {
              final target = nativeDestination(selected, data);
              destinationTag.clear();
              leaveCamera(
                address: target,
                notice:
                    'Check the address and ${selected.networkLabel} network before sending.',
              );
            } on FormatException {
              leaveCamera(
                notice:
                    'Scan a plain ${selected.network} address without a payment request.',
              );
            }
            return;
          }
          final raw = data.toLowerCase().startsWith('bitcoin:')
              ? data.substring(8)
              : data;
          final address = raw == raw.trim() ? BitcoinAddress.parse(raw) : null;
          if (address == null) {
            leaveCamera(
              notice: 'Scan one Bitcoin address without an amount or payment request.',
            );
          } else {
            leaveCamera(
              address: address.text,
              notice: 'Address scanned. Check it before sending.',
            );
          }
          return;
        }
        if (data is! Uint8List || data.length < 5)
          throw const FormatException();
        final w = data[0] * 256 + data[1], h = data[2] * 256 + data[3];
        if (w < 32 ||
            h < 32 ||
            w > 1280 ||
            h > 1280 ||
            w * h > 921600 ||
            data.length != w * h + 5)
          throw const FormatException();
        final rgba = Uint32List(w * h);
        for (int i = 0; i < rgba.length; i++) {
          rgba[i] = 0xff000000 + data[i + 5] * 0x10101;
        }
        final ready = Completer<ui.Image>();
        ui.decodeImageFromPixels(
          rgba.buffer.asUint8List(),
          w,
          h,
          ui.PixelFormat.rgba8888,
          ready.complete,
        );
        final image = await ready.future;
        if (!active()) {
          image.dispose();
          return;
        }
        setState(() {
          turns = data[4] % 4;
          preview?.dispose();
          preview = image;
        });
      }
    } catch (_) {
      if (active())
        leaveCamera(
          notice: 'Camera unavailable. Try again or paste the address.',
        );
    }
  }

  List<Widget> cameraView() => [
    title('Scan ${selected.title} address'),
    const Text(
      'Centre one address QR code in the frame.',
      style: TextStyle(color: Color(0xff465572)),
    ),
    const SizedBox(height: 20),
    RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: AspectRatio(
          aspectRatio: 1,
          child: ColoredBox(
            color: Snug.ink,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (preview == null)
                  Center(
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: SnugLoader.send(SendMotion.camera),
                      ),
                    ),
                  )
                else
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: reduced ? 1.0 : 0.0, end: 1.0),
                    duration: reduced ? Duration.zero : Snug.normal,
                    builder: (_, t, child) => Opacity(opacity: t, child: child),
                    child: RotatedBox(
                      quarterTurns: turns,
                      child: RawImage(image: preview, fit: BoxFit.contain),
                    ),
                  ),
                const Center(
                  child: FractionallySizedBox(
                    widthFactor: .71,
                    heightFactor: .71,
                    child: CustomPaint(painter: ScanGuides(camera: true)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    button('Cancel', () => leaveCamera(), plain: true),
  ];

  Widget motionSize({
    required Duration duration,
    required Alignment alignment,
    required Curve curve,
    required Widget child,
  }) => duration == Duration.zero
      ? child
      : AnimatedSize(
          alignment: alignment,
          duration: duration,
          curve: curve,
          child: child,
        );

  Widget button(String label, VoidCallback? tap, {bool plain = false}) {
    final action = busy ? null : tap;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: PressScale(
        enabled: action != null,
        raised: !plain,
        child: plain
            ? OutlinedButton(
                onPressed: action,
                child: Text(label, textAlign: TextAlign.center),
              )
            : FilledButton(
                onPressed: action,
                child: Text(label, textAlign: TextAlign.center),
              ),
      ),
    );
  }

  Widget title(String s) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 16),
      child: Text(s, style: Snug.title),
    ),
  );
  Widget card(List<Widget> children) => SnugSurface(
    padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 360 ? 16 : 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
  // Keep the chooser inside the private page. No overlay route should
  // retain the keyboard, a word suggestion, or the last word after lock.
  Widget _restoreHeading() {
    const heading = HaloHeading('Restore wallet', 2, 2);
    final visit = _viewVisit;
    final selector = TextButton.icon(
      key: const Key('restore-word-count'),
      onPressed: () {
        if (!mounted || busy || page != View.restore || visit != _viewVisit)
          return;
        feedback();
        setState(() => _choosingCount = !_choosingCount);
      },
      iconAlignment: IconAlignment.end,
      icon: Icon(
        _choosingCount ? Icons.expand_less : Icons.expand_more,
        size: 19,
      ),
      label: Text('$_restoreCount words'),
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 11),
        foregroundColor: Snug.blue,
        backgroundColor: const Color(0xffe9efff),
        textStyle: Snug.action.copyWith(fontSize: 14),
        shape: const StadiumBorder(),
      ),
    );
    final directions = Text(
      _choosingCount ? 'Backup length' : 'Enter each word in order.',
      style: SetupType.guidance,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading,
        if (MediaQuery.textScalerOf(context).scale(14) > 19) ...[
          directions,
          const SizedBox(height: 6),
          selector,
        ] else
          Row(
            children: [
              Expanded(child: directions),
              const SizedBox(width: 6),
              selector,
            ],
          ),
      ],
    );
  }

  List<Widget> _lengthChoices() {
    final visit = _viewVisit;
    return [
      const SizedBox(height: 16),
      const Text('How many words are in your backup?', style: Snug.action),
      const SizedBox(height: 6),
      Text(
        words.isEmpty && prefix.isEmpty
            ? 'Choose the full length of your English BIP39 phrase.'
            : 'Changing the length clears the words entered so far.',
        style: SetupType.guidance,
      ),
      const SizedBox(height: 16),
      for (final n in recoveryWordCounts) ...[
        Semantics(
          selected: n == _restoreCount,
          child: OutlinedButton(
            key: Key('restore-count-$n'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
              minimumSize: const Size(48, 54),
              backgroundColor: n == _restoreCount
                  ? const Color(0xffedf2ff)
                  : Colors.white,
              foregroundColor: n == _restoreCount ? Snug.blue : Snug.ink,
              textStyle: Snug.action,
              side: BorderSide(
                color: n == _restoreCount ? Snug.blue : Snug.rule,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: () {
              if (!mounted ||
                  busy ||
                  page != View.restore ||
                  visit != _viewVisit ||
                  !_choosingCount)
                return;
              feedback();
              setState(() {
                if (_restoreCount != n) {
                  // Never reinterpret a shorter prefix of a longer phrase.
                  forget();
                  _restoreCount = n;
                  message = '';
                }
                _choosingCount = false;
              });
            },
            child: Row(
              children: [
                Expanded(child: Text('$n words')),
                if (n == _restoreCount)
                  const Icon(Icons.check_circle_rounded, size: 21),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
      ],
    ];
  }

  List<Widget> editor() {
    final checking = page == View.verify;
    final comparing = page == View.checkBackup;
    final entered = checking ? answers : words;
    final count = checking
        ? 3
        : comparing
        ? folio!.wordCount
        : _restoreCount;
    if (page == View.restore && _choosingCount) {
      return [_restoreHeading(), ..._lengthChoices()];
    }
    final matches = prefix.isEmpty
        ? <String>[]
        : backupEnglish.where((w) => w.startsWith(prefix)).toList();
    final motion = reduced ? Duration.zero : Snug.normal;
    const accent = Snug.blue;
    final scale = MediaQuery.textScalerOf(context);
    final keyHeight = (scale.scale(16) * 1.5 + 12).clamp(48.0, double.infinity);
    final complete = entered.length == count;
    final validWords = complete && !checking && backupValid(words);
    final undoBelow = scale.scale(16) > 22;
    final canUndo = prefix.isNotEmpty || entered.isNotEmpty;
    const figures = [ui.FontFeature.tabularFigures()];
    final helper = comparing
        ? const TextStyle(fontSize: 14, height: 1.4, color: Snug.muted)
        : SetupType.guidance;

    Widget letter(String ch, bool compact) {
      final enabled =
          prefix.length < 4 &&
          backupEnglish.any((word) => word.startsWith(prefix + ch));
      return PressScale(
        enabled: enabled,
        child: TextButton(
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            animationDuration: reduced ? Duration.zero : Snug.quick,
            foregroundColor: Snug.ink,
            disabledForegroundColor: const Color(0xff7783a0),
            disabledBackgroundColor: const Color(0xffedf0f8),
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(13),
            ),
            side: compact
                ? const BorderSide(width: 2, color: Snug.paper)
                : BorderSide(
                    color: enabled
                        ? const Color(0xffd3dbef)
                        : Colors.transparent,
                  ),
            textStyle: Snug.action,
          ),
          onPressed: enabled ? () => setState(() => prefix += ch) : null,
          child: Text(ch.toUpperCase()),
        ),
      );
    }

    // Keep the words themselves out of animation widgets and their old frames.
    Widget challenge(int i, bool stack) {
      final active = i == entered.length;
      final done = i < entered.length;
      final rank = positions[i] + 1;
      final label = Text(
        'Word $rank',
        style: TextStyle(
          fontSize: 14,
          height: 1.3,
          color: active ? Snug.blue : Snug.muted,
          fontWeight: FontWeight.bold,
          fontFeatures: figures,
        ),
      );
      final value = Text(
        done
            ? backupEnglish[answers[i]]
            : active && prefix.isNotEmpty
            ? prefix
            : '—',
        textAlign: stack ? TextAlign.end : TextAlign.start,
        style: Snug.action.copyWith(
          fontSize: stack ? 16 : 14,
          color: active ? Snug.blue : Snug.ink,
        ),
      );
      return Semantics(
        container: true,
        selected: active,
        child: AnimatedContainer(
          duration: motion,
          curve: Snug.ease,
          decoration: BoxDecoration(
            color: active ? const Color(0xffedf2ff) : Colors.white,
            border: Border.all(
              color: active ? Snug.blue : Snug.rule,
              width: 1.4,
            ),
            borderRadius: BorderRadius.circular(14),
          ),
          padding: EdgeInsets.symmetric(
            vertical: 9,
            horizontal: stack ? 10 : 7,
          ),
          child: stack
              ? Row(
                  children: [
                    Expanded(child: label),
                    Expanded(child: value),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label,
                    const SizedBox(height: 4),
                    FittedBox(fit: BoxFit.scaleDown, child: value),
                  ],
                ),
        ),
      );
    }

    final undo = TextButton.icon(
      icon: const Icon(Icons.backspace_outlined, size: 18),
      label: const Text('Undo'),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10),
      ),
      onPressed: !canUndo
          ? null
          : () => setState(() {
              if (prefix.isNotEmpty) {
                prefix = prefix.substring(0, prefix.length - 1);
              } else {
                entered.removeLast();
              }
            }),
    );

    return [
      if (comparing)
        title('Verify backup')
      else if (checking)
        const HaloHeading('Confirm your backup', 3, 3)
      else
        _restoreHeading(),
      if (checking || comparing)
        Text(
          comparing
              ? 'One backup covers all your networks. Enter your $count words in order. This check stays on your phone and won’t change your wallet.'
              : 'Check the backup for all your networks. Find these three words on paper, starting with the highlighted number.',
          style: helper,
        ),
      const SizedBox(height: 6),
      Row(
        children: [
          Expanded(
            child: !comparing
                ? HaloCount(entered.length, count)
                : TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: entered.length / count),
                    duration: motion,
                    curve: Snug.ease,
                    builder: (context, v, _) => LinearProgressIndicator(
                      value: v,
                      color: accent,
                      semanticsLabel:
                          'Words entered, ${entered.length} of $count',
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(6),
                      backgroundColor: const Color(0xffdbe1f2),
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          ExcludeSemantics(
            child: Text(
              '${entered.length} / $count',
              style: Snug.action.copyWith(
                fontSize: 14,
                color: accent,
                fontFeatures: figures,
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (!undoBelow) undo,
        ],
      ),
      const SizedBox(height: 4),
      if (checking)
        LayoutBuilder(
          builder: (context, c) {
            final stack = c.maxWidth < scale.scale(14) * 16 + 64;
            if (stack) {
              return Column(
                children: [
                  for (int i = 0; i < 3; i++) ...[
                    if (i != 0) const SizedBox(height: 6),
                    challenge(i, true),
                  ],
                ],
              );
            }
            return Row(
              children: [
                for (int i = 0; i < 3; i++) ...[
                  if (i != 0) const SizedBox(width: 8),
                  Expanded(child: challenge(i, false)),
                ],
              ],
            );
          },
        )
      else if (!complete)
        SnugSurface(
          radius: 16,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Text(
                'Word ${words.length + 1}',
                style: Snug.action.copyWith(
                  color: accent,
                  fontFeatures: figures,
                ),
              ),
              const SizedBox(width: 12),
              Container(height: 22, width: 1, color: Snug.rule),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  prefix.isEmpty ? '—' : '$prefix▏',
                  style: Snug.action,
                ),
              ),
            ],
          ),
        ),
      if (!complete) ...[
        // A constant track height keeps the keyboard still, even with no matches.
        SizedBox(
          height: (scale.scale(14) * 1.6 + 32).clamp(60.0, double.infinity),
          child:
              matches.isEmpty || (matches.length > 8 && matches.first != prefix)
              ? Center(
                  child: Text(
                    prefix.isEmpty ? 'Tap the first letters' : 'Keep typing',
                    style: helper,
                  ),
                )
              : SingleChildScrollView(
                  key: ValueKey((entered.length, prefix.length)),
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final w in matches.take(8))
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ActionChip(
                            materialTapTargetSize: MaterialTapTargetSize.padded,
                            backgroundColor: const Color(0xffe5ebff),
                            labelStyle: Snug.action.copyWith(
                              fontSize: 14,
                              color: Snug.navy,
                            ),
                            side: BorderSide.none,
                            label: Text(w),
                            onPressed: () {
                              if (busy || entered.length >= count) return;
                              if (!comparing) feedback();
                              setState(() {
                                entered.add(backupEnglish.indexOf(w));
                                prefix = '';
                                message = '';
                              });
                            },
                          ),
                        ),
                    ],
                  ),
                ),
        ),
        LayoutBuilder(
          builder: (context, c) {
            final width = (scale.scale(16) * 1.4 + 8).clamp(
              48.0,
              double.infinity,
            );
            // On a 320 dp phone all six columns still get a full 48 dp.
            // Draw separation inside the keys when no outside gap will fit.
            final columns = (c.maxWidth / width).floor().clamp(1, 6);
            final compact = c.maxWidth < columns * width + (columns - 1) * 5;
            final gap = compact ? 0.0 : 5.0;
            final keyWidth = (c.maxWidth + gap) / columns - gap;
            return Wrap(
              alignment: WrapAlignment.center,
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final ch in 'abcdefghijklmnopqrstuvwxyz'.split(''))
                  SizedBox(
                    width: keyWidth > width + .001 ? keyWidth - .001 : keyWidth,
                    height: keyHeight,
                    child: letter(ch, compact),
                  ),
              ],
            );
          },
        ),
      ] else if (checking)
        HaloNext('Verify', () => open(save: true), finish: true)
      else if (comparing) ...[
        if (!validWords)
          Semantics(
            liveRegion: true,
            child: const Text(
              'These words don’t form a valid backup. Check the words and order.',
              style: TextStyle(color: danger, fontWeight: FontWeight.bold),
            ),
          ),
        button('Verify', validWords ? verifyWrittenBackup : null),
      ] else ...[
        if (!validWords)
          Semantics(
            liveRegion: true,
            child: const Text(
              'These words don’t form a valid backup. Check the words and order.',
              style: TextStyle(color: danger, fontWeight: FontWeight.bold),
            ),
          ),
        HaloNext(
          'Verify',
          validWords ? () => open(save: true) : null,
          finish: true,
        ),
      ],
      if (undoBelow) undo,
      if (checking) _skipLink(),
      if (!checking && words.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text(
            'Last word  ·  ${words.length}. ${backupEnglish[words.last]}',
            textAlign: TextAlign.center,
            style: helper,
          ),
        ),
      if (comparing && entered.isNotEmpty)
        TextButton(
          onPressed: () => setState(forget),
          child: const Text('Start over'),
        ),
    ];
  }

  bool restoring = false, understands = false;
  final typed = TextEditingController();
  static const danger = Color(0xffb42334);
  static const email = 'help@coinsnug.com';
  static const publisher = coinSnugPublisher;
  static const updatePrivacy = _directApk
      ? 'CoinSnug checks for updates at coinsnug.com over HTTPS. The site can see your IP address. The update check sends no wallet data.'
      : 'CoinSnug checks for updates through Google Play. Google Play can see your IP address and the app identifier. Private USB test builds can check the installation locally.';
  static const terms = [
    (
      'Your wallet',
      'CoinSnug is a self-custody wallet for BTC, ETH, SOL, BNB, XRP, USDT and custom tokens. One backup covers all supported networks. You do not need a CoinSnug account. The encrypted wallet stays on this device. Your recovery words and private keys are never sent to CoinSnug or the blockchain services.',
    ),
    (
      'Automatic connections',
      'After setup, restoration or a regular unlock, $updatePrivacy If the version check allows it, the wallet connects automatically. Locking ends this session. Only optional confirmation alerts can check for payments while locked. Choose Unlock offline to skip automatic requests and pause alerts until your next successful online unlock.',
    ),
    (
      'Network services',
      'Blockstream and mempool.space receive your IP address and public Bitcoin address when CoinSnug checks your balance and transaction history. CoinSnug also uses these services to check payments and balances before sending or deleting the wallet. Blockstream provides fee estimates and receives signed transactions for broadcast. If you approve a return to your own wallet, the encrypted wallet records the return ID and fee setting alongside the original reservation until reconciliation.',
    ),
    (
      'Other network services',
      'While unlocked online, CoinSnug checks all five other balances automatically. PublicNode (ETH and Ethereum USDT), BNB Chain (BNB), Solana and Ripple (XRP) can see your IP address and the relevant public address even with balances hidden. They may see the recipient, amount and transaction details during payment checks and receive signed transactions for broadcast. ETH, USDT and BNB use the same address, which links these accounts. When you open Send, fee estimates may include the recipient and amount. When balances are visible, Activity starts checking payment history from the dashboard. It also uses Routescan and dRPC for Ethereum and Binplorer for BNB. They receive your public address and IP. Provider history can have gaps. Opening a transaction in a browser shares its ID and your IP with the selected explorer (mempool.space, Etherscan, BscScan, Solana Explorer or XRPScan). The encrypted wallet stores each unresolved transaction ID, amount, fee limit, submission time, projected balances and any account sequence number. Recovery also saves available expiry details and a cancellation ID and gas price if you approve one. Recovery checks can share public transaction IDs, network details and your IP with dRPC, PublicNode, Ripple and XRPL Cluster. Ethereum, BNB and XRP checks can include the public account address.',
    ),
    (
      'Custom tokens',
      'When you check a token or refresh its balance, the selected network service receives your public address and the contract, mint or issuer information. These checks continue while unlocked online, even with balances hidden. The encrypted token list is local to this wallet on this phone. Activity includes priced custom tokens in your portfolio. The chart uses their transfer history and daily market prices. Checking payments and Activity also shares the relevant public identifiers, token account addresses, recipient and transfer details with the network and history providers above. For pending token transactions the encrypted wallet retains the recipient, tag, token identity, units and any account funding for receipt matching. Custom tokens share your fiat currency setting and do not trigger notifications.',
    ),
    (
      'Transaction notifications',
      'Confirmation alerts are off by default. When enabled, Android may check for app updates and ask the relevant blockchain services listed above about your public addresses while the wallet stays locked. These services see your IP address. A separate protected file on this phone holds your public addresses, settings and progress after the first device unlock. It contains no recovery words or spending keys. Alerts can be delayed. Amounts are hidden unless you opt in, and may then appear on the lock screen and paired devices. Turning alerts off clears the watch data and local notifications.',
    ),
    (
      'Fiat prices',
      'Dashboard and Activity use Coinbase rates. The seven-day price line uses hourly market prices from Coinbase or Kraken and the latest available quote. Selecting a saved token or viewing its details requests its hourly price history from DefiLlama using the token’s network and contract, mint or issuer and currency. For visible custom tokens, CoinSnug requests prices by network and contract or mint from DefiLlama and, if needed, DEX Screener. These services can see which tokens you track together. XRP Ledger estimates use public order books from Ripple for the issuer and currency. Activity requests daily prices for the built-in assets from Coinbase and historical prices from DefiLlama using a custom token’s network and contract, mint or issuer and currency code. Kraken provides historical AUD or EUR exchange rates when selected. Price services see your IP and the requested markets. Your balances and wallet addresses stay on this device during pricing. Activity estimates use daily UTC closes. Hiding your balance or choosing Unlock offline pauses price requests.',
    ),
    if (sandboxBuyEnabled)
      (
        'Buying with MoonPay',
        'You can choose a coin and review the address on this device. When you continue, CoinSnug’s checkout service on Cloudflare and MoonPay receive the selected asset, public destination, amount, currency and IP address. Bitcoin uses a testnet address corresponding to your wallet address. Even a sandbox purchase can link you to public wallet activity. Checkout opens in your browser, and CoinSnug locks when it moves into the background. MoonPay handles the details you enter. If you choose Apple or Google, your provider handles sign-in. CoinSnug never receives your password or sign-in codes. Your browser may remember your account after you close checkout. Keep recovery words and private keys out of checkout.',
      ),
    (
      'Payment checks and links',
      'CoinSnug uses HTTPS and retries interrupted balance, history and fee checks while the wallet is open. It never automatically resends a payment. When you choose View on mempool.space, Android opens a link containing the transaction ID in a browser or another app. The site can see your IP address.',
    ),
    (
      'Public transactions',
      'Blockchain transactions, including addresses and amounts, are public and permanent. On Bitcoin, CoinSnug uses the same address for deposits and change. Anyone who knows that address can link your payments. Deleting the wallet cannot erase the blockchain or provider records. Each provider applies its own retention and privacy policies.',
    ),
    (
      'Device data',
      'Android checks your screen lock or biometric approval. CoinSnug never sees your screen lock or biometric data. Removing your screen lock can make the saved wallet inaccessible. Keep your recovery words offline. They restore access to every network in this wallet. Your encrypted wallet stays until you delete it or remove the app. Your last balance, block number, update time, payment history, labels and bookmarks are encrypted on this phone and cleared when you delete the wallet. To prevent reuse of funds, the phone keeps an encrypted record of each new pending payment, including the recipient address, transaction and input IDs, amounts, fees, change, first attempt time and submission status. CoinSnug clears an unsent preparation when interrupted. It removes a pending record when the payment confirms or a confirmed transaction rules it out. Screen contents are cleared when the app locks.',
    ),
    (
      'Camera and display settings',
      'The camera is optional. It runs when you scan an address. Images are processed on your phone and are not saved or uploaded. Display settings are saved on your phone until changed or app data is removed. The last successful backup check date and any reminder schedule stay in this wallet on this phone. Reminders appear only in Settings.',
    ),
    (
      'Your choices',
      'The app has no advertising or analytics SDK. It reads your clipboard when you paste and writes to it when you copy. Clipboard content may remain available outside the app. You can view your recovery words in Settings after fresh device authentication. Viewing and verifying your backup both run locally. The app does not save the words you enter for this check. Deleting a wallet from Settings or the lock screen requires typing DELETE and approving on your phone. We do not ask for your recovery words to delete a wallet. Keep your words private, even when contacting support.',
    ),
    (
      'Support',
      'If you email support, $publisher receives your email address and what you choose to send. We use this information to answer your request. The coinsnug.com link opens in your browser and includes no wallet details. Contact $email for privacy or deletion enquiries. Never include recovery words or private keys.',
    ),
  ];
  Widget note(
    String label,
    String text,
    IconData icon, {
    bool warning = false,
  }) {
    final large = MediaQuery.textScalerOf(context).scale(16) > 22;
    final heading = Text(label, style: Snug.action);
    final detail = Text(
      text,
      style: const TextStyle(fontSize: 14, height: 1.46, color: Snug.muted),
    );
    final mark = Padding(
      padding: const EdgeInsets.only(top: 1),
      child: icon == Icons.shield_outlined
          ? const SnugIcon(SnugGlyph.privacy, size: 21, color: Snug.blue)
          : Icon(icon, size: 21, color: warning ? danger : Snug.blue),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [heading, const SizedBox(height: 6), detail],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                mark,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [heading, const SizedBox(height: 4), detail],
                  ),
                ),
              ],
            ),
    );
  }

  // This is the existing, single public route. Neither a wallet snapshot
  // nor a modal route survives a reset, even during an interrupted animation.
  Widget entryScreen() {
    if (stored == null && !keepLockDuringCheck && departure != HaloExit.setup) {
      return const EntryCheck();
    }
    void setup(bool restore) {
      if (busy || stored != false || page != View.lock) return;
      restoring = restore;
      consent = false;
      go(View.notice);
    }

    final source =
        stored == false || (stored == null && departure == HaloExit.setup)
        ? EntryKind.choice
        : EntryKind.quiet;
    final ready = !busy && stored != null;
    return EntryScreen(
      key: ValueKey('entry-${source.name}'),
      kind: source,
      animation: departure != null ? halo : intro,
      departing: departure,
      message: message.isEmpty ? null : WalletNotice(message),
      onPrivacy: ready ? () => go(View.privacy) : null,
      onOptions: ready && stored == true
          ? () => go(View.privacy, walletOptions: true)
          : null,
      onUnlock: ready && stored == true ? () => open() : null,
      onCreate: ready && stored == false ? () => setup(false) : null,
      onRestore: ready && stored == false ? () => setup(true) : null,
    );
  }

  List<Widget> storageError() => [
    const SizedBox(height: 40),
    title(needsPasscode ? 'Set up a screen lock' : 'Wallet unavailable'),
    Text(
      needsPasscode ? 'Add a screen lock in Android settings, then try again.' : 'Check your Android screen lock and try again. Keep your app data. If you removed your screen lock, use your recovery words on a separate trusted device to restore all your accounts.',
    ),
    button('Try again', status),
  ];

  List<Widget> setupIntro() => [
    HaloIntro(restoring: restoring),
    const SizedBox(height: 14),
    HaloAcknowledgment(
      'I understand that I’m responsible for my backup.',
      consent,
      (value) {
        if (!mounted || busy || page != View.notice) return;
        feedback();
        setState(() => consent = value);
      },
    ),
    HaloNext(
      restoring ? 'Enter recovery words' : 'Show recovery words',
      consent
          ? restoring
                ? () => go(View.restore)
                : create
          : null,
    ),
  ];

  bool get removalScreen =>
      page == View.checkingRemoval ||
      page == View.recheckingRemoval ||
      page == View.remove ||
      page == View.finalDelete;

  // Only the authenticated Settings path can look up an address. This read
  // never writes the balance cache or relaxes a pending-payment reservation.
  Live? removalClient;
  // Retain only the last complete reading for this visit. An unavailable
  // recheck changes the warning, not the previously observed amounts.
  _RemovalFunds? removalFunds;
  _RemovalChange? _removalChange;

  void clearRemovalCheck() {
    removalClient?.close();
    removalClient = null;
    removalFunds = null;
    _removalChange = null;
  }

  Future<_RemovalFunds?> readRemovalFunds() async {
    final address = owner;
    // An unfinished background read cannot establish that a wallet is empty.
    // Avoid a duplicate request and show the unverified warning in that case.
    if (!onlineAllowed || address == null || refreshing) return null;
    Live? client;
    try {
      client = removalClient = widget.connect();
      final h = await client.sync(address).timeout(const Duration(seconds: 8));
      if (h.address.text != address ||
          h.pendingTruncated ||
          h.cursor != null ||
          h.entries.length != h.confirmedCount + h.pendingCount) {
        return null;
      }
      return (
        confirmed: h.balance,
        incoming: h.entries
            .where((e) => e.height == null && e.delta > 0)
            .fold<int>(0, (sum, e) => sum + e.delta),
        pending: h.pendingCount,
      );
    } catch (_) {
      // Never infer zero from a stale cache or an interrupted lookup.
      return null;
    } finally {
      if (identical(removalClient, client)) {
        removalClient = null;
        client?.close();
      }
    }
  }

  String get removalWarning {
    final check = removalFunds;
    if (owner == null) {
      return 'Balance unverified. Choose Keep wallet and unlock to check your funds.';
    }
    if (check == null || _removalChange == _RemovalChange.unverified) {
      final last = [
        if (check != null && check.confirmed > 0)
          'The last check showed Bitcoin in this wallet.',
        if (check != null && (check.incoming > 0 || check.pending > 0))
          'The last check showed a pending Bitcoin payment.',
      ];
      return [
        'Balance unverified.',
        ...last,
        'Choose Keep wallet and check your funds before deleting.',
      ].join(' ');
    }
    final messages = <String>[
      if (check.confirmed > 0)
        hidden
            ? 'This wallet still holds Bitcoin.'
            : 'Confirmed balance · ${bitcoinText(check.confirmed)}.',
      if (check.incoming > 0)
        hidden
            ? 'An incoming Bitcoin payment is awaiting confirmation.'
            : 'Incoming · ${bitcoinText(check.incoming)} awaiting confirmation.'
      else if (check.pending > 0)
        'A Bitcoin payment is awaiting confirmation.',
    ];
    if (messages.isEmpty) {
      if (_removalChange != _RemovalChange.payments) return '';
      return hidden
          ? 'Balance hidden. Choose Keep wallet to review your funds.'
          : 'The latest check found no Bitcoin balance or pending Bitcoin payments. Check your other assets before deleting.';
    }
    return '${messages.join(' ')} Choose Keep wallet and check that all funds have moved before deleting.';
  }

  void cancelRemoval() {
    if (!removalScreen || busy) return;
    // The lock screen never has an authenticated session to return to.
    if (owner == null) {
      lock();
      return;
    }
    FocusScope.of(context).unfocus();
    typed.clear();
    clearRemovalCheck();
    understands = false;
    go(View.settings);
  }

  // Both entry points require a readable local journal twice. This is
  // independent of Bitcoin availability, even on a locked, offline device.
  Future<String?> _pendingRemoval() async {
    try {
      return await local
          .invokeMethod<String>('pending')
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      return null;
    }
  }

  static const _pendingUnknown =
      'Could not check pending payments. Keep your wallet and try again.';

  Future<void> beginRemoval() async {
    final settings = page == View.settings && owner != null;
    final locked = page == View.privacy && showWalletOptions && owner == null;
    if ((!settings && !locked) || stored != true || busy) return;
    ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
    go(View.checkingRemoval);
    if (page != View.checkingRemoval) return;
    // Both probes can finish after Back, dismissal, or another visit.
    final request = edit;
    bool active() => mounted && edit == request && page == View.checkingRemoval;
    final pending = await _pendingRemoval();
    if (!active()) return;
    if (pending != '') {
      setState(() {
        reset();
        message = pending == null
            ? _pendingUnknown
            : 'Unlock your wallet and wait for the pending payment to confirm before deleting.';
      });
      return;
    }
    final funds = settings ? await readRemovalFunds() : null;
    if (!active()) return;
    removalFunds = funds;
    _removalChange = null;
    go(View.remove);
  }

  _RemovalChange? _changedWarning(_RemovalFunds? latest) {
    final previous = removalFunds;
    if (latest == null) {
      // Warn once on loss of verification. After explicit re-acknowledgement
      // the same unknown state or the return of the same figures is safe to
      // pass to the local journal check. Never interpret an outage as zero.
      return previous != null && _removalChange != _RemovalChange.unverified
          ? _RemovalChange.unverified
          : null;
    }
    // A complete empty result adds no exposure to an unverified warning.
    // Any newly visible funds or actual change still needs fresh consent.
    if (previous == null &&
        latest.confirmed == 0 &&
        latest.incoming == 0 &&
        latest.pending == 0) {
      return null;
    }
    return latest == previous ? null : _RemovalChange.payments;
  }

  void finalWarning() {
    if (page != View.remove || stored != true || busy || !understands) return;
    typed.clear();
    go(View.finalDelete);
  }

  Future<void> erase() async {
    final confirmation = typed.text;
    if (page != View.finalDelete ||
        !understands ||
        confirmation != 'DELETE' ||
        busy ||
        stored != true)
      return;
    FocusScope.of(context).unfocus();
    typed.clear();
    understands = false;
    if (owner != null) {
      go(View.recheckingRemoval);
      if (page != View.recheckingRemoval) return;
      final request = edit;
      final latest = await readRemovalFunds();
      if (!mounted || edit != request || page != View.recheckingRemoval) return;
      final changed = _changedWarning(latest);
      if (changed != null) {
        if (latest != null) removalFunds = latest;
        _removalChange = changed;
        go(View.remove);
        return;
      }
      // Native deletion requires a closed session and a fresh Android approval.
      reset();
      page = View.finalDelete;
    }
    final id = ++epoch;
    setState(() {
      busy = true;
      message = '';
    });
    final tx = await _pendingRemoval();
    if (!valid(id)) return;
    String? response;
    if (tx == '') {
      try {
        final token = challenge();
        auth = token;
        response = await vault
            .invokeMethod<String>('deleteBTC', [token, confirmation])
            .timeout(const Duration(seconds: 65));
        if (!valid(id)) return;
        auth = null;
      } catch (_) {
        // An interrupted approval can race a committed deletion. Cancel
        // outstanding work and resolve the actual state before reporting it.
        if (!valid(id)) return;
      }
    }
    reset();
    final next = epoch + 1;
    await status();
    if (!valid(next) || stored == null || page != View.lock) return;
    setState(() {
      if (stored == false) {
        message = 'Wallet removed from this phone.';
      } else if (tx == null) {
        message = _pendingUnknown;
      } else if (tx.isNotEmpty || response == 'pending') {
        message = 'Check the pending payment before removing your wallet.';
      } else {
        message = switch (response) {
          'cancelled' => 'Deletion cancelled. Your wallet is still saved.',
          'passcode' =>
            'Android approval is unavailable. Check your screen lock and try again.',
          'busy' || 'blocked' =>
            'Android approval could not start. Your wallet is still saved. Try again.',
          _ => 'Your wallet is still saved. Please try again.',
        };
      }
    });
  }

  String otherRemovalWarning() {
    final held = <String>[];
    for (final a in Asset.values.skip(1)) {
      final n = networks?.balance(a);
      if (n != null && n > BigInt.zero)
        held.add(hidden ? a.symbol : a.format(n));
    }
    final hint = held.isEmpty ? '' : 'Last seen here · ${held.join(', ')}. ';
    final watch = networks?.watch;
    final tracked = watch != null && !hidden && watch.ready
        ? watch.tokens.length
        : 0;
    final tokens = tracked == 0
        ? ''
        : 'You track $tracked custom ${tracked == 1 ? 'token' : 'tokens'} on this phone. ';
    return '${hint}${tokens}Check all balances and incoming payments. Deleting removes the token list. Keep your token identifiers to add them again.';
  }

  List<Widget> removePage() => [
    if (_removalChange case final change?)
      WalletNotice(switch (change) {
        _RemovalChange.unverified =>
          'CoinSnug couldn’t recheck Bitcoin. Nothing was deleted. Review the warning again before continuing.',
        _RemovalChange.payments =>
          'Bitcoin payment details need another review. Nothing was deleted. Check the updated warning before continuing.',
      }),
    WalletRemovalReview(
      wordCount: folio?.wordCount,
      reduced: reduced,
      warning: removalWarning,
      otherAssets: otherRemovalWarning(),
      understands: understands,
      acknowledge: (v) => setState(() => understands = v),
      keep: cancelRemoval,
      proceed: understands ? finalWarning : null,
    ),
  ];

  List<Widget> confirmRemoval() => [
    WalletRemovalConfirmation(
      wordCount: folio?.wordCount,
      reduced: reduced,
      warning: removalWarning,
      typed: typed,
      changed: (_) => setState(() {}),
      keep: cancelRemoval,
      remove: understands && typed.text == 'DELETE' ? erase : null,
    ),
  ];

  void feedback([SnugCue cue = SnugCue.selection]) {
    if (!reduced && options & 8 == 0) snugHaptic(cue);
  }

  bool get reduced =>
      (options & 4) != 0 || MediaQuery.disableAnimationsOf(context);

  Widget shortcut(
    GlobalKey key,
    SnugGlyph icon,
    String label,
    VoidCallback? tap,
  ) => WalletShortcut(
    faceKey: key,
    icon: icon,
    label: label,
    onPressed: busy ? null : tap,
  );

  bool canReviewOriginal(String id) {
    if (!_returnsReadable || _bitcoinReturns.containsKey(id)) return false;
    final h = history;
    if (busy ||
        hidden ||
        !onlineAllowed ||
        snapshotStale ||
        h == null ||
        refreshing ||
        indexing.contains(id) ||
        outboxStale ||
        !outbox.items.containsKey(id) ||
        h.entries.any((e) => e.txid == id))
      return false;
    try {
      final coins = outbox.available(h, retry: id);
      return coins.isNotEmpty && _guardChange(coins).length == coins.length;
    } on FormatException {
      return false;
    }
  }

  List<Widget> dashboard({bool leadIn = false}) {
    final visit = _viewVisit;
    final asset = selected;
    final choosing = _choosingAsset;
    final token = choosing ? null : _dashboardToken;
    bool active() => !leadIn && _currentTab(View.home, visit);
    void shortcutTo(View next) {
      if (!active() ||
          _choosingAsset ||
          selected != asset ||
          token != _dashboardToken)
        return;
      if (token != null) {
        _openCustom(token, next == View.send, fromShortcut: true);
      } else {
        go(next, fromShortcut: true);
      }
    }

    final bitcoin = asset == Asset.btc;
    final shown = _shownBitcoin;
    final units = _dashboardUnits(shown);
    final native = units[asset];
    final currency = FiatCurrency.fromOptions(options);
    final holdings = _holdings(
      units,
      currency,
      opening: choosing,
      leadIn: leadIn,
    );
    final custom = token == null
        ? null
        : holdings.firstWhere((h) => h.token == token);
    final spec = token == null ? null : networks?.watch.spec(token);
    final tokenQuote = token == null ? null : _markets?.quote(token);
    final tokenValue = custom?.reading == null
        ? (custom?.waiting == true ? '…' : '—')
        : dashboardTokenAmount(custom!.reading!.amount);
    final block = MaterialLocalizations.of(context).formatDecimal(payments.tip);
    final weekSource = !leadIn && page == View.home && _showPrices
        ? widget.weeks
        : null;

    final cached =
        snapshotStale &&
        (lastUpdate != null || payments.tip > 0 || payments.entries.isNotEmpty);
    final connecting = _connectingWallet;
    // Include durable, unresolved IDs while a provider catches up. A
    // payment seen in both the outbox and the feed is counted only once.
    final count = <String>{
      ...outbox.items.keys,
      for (final p in payments.entries)
        if (p.height == null &&
            p.delta < 0 &&
            !p.missing &&
            (!cached || p.acknowledged))
          p.txid,
    }.length;
    final hasBlock = payments.tip > 0;
    final prefix = hasBlock ? 'Block $block · ' : '';
    final status = hidden
        ? 'Balance hidden'
        : cached && count > 0
        ? (count > 1
              ? '$count sends pending · Last known balance'
              : 'Send pending · Last known balance')
        : cached && checked == null && readFailures == 0 && lastUpdate != null
        ? 'Last known balance'
        : cached
        ? 'Balance unverified'
        : count > 0
        ? (count > 1 ? '$prefix$count sends pending' : '${prefix}Send pending')
        : hasBlock
        ? '${prefix}Confirmed'
        : '';
    // The brief lead-in uses the same live, visibility-aware display parts.
    // It has no interactive shortcuts, notices, transaction IDs or old state.
    final big = MediaQuery.textScalerOf(context).scale(16) > 21;
    final send = leadIn
        ? const SizedBox.shrink()
        : shortcut(
            _sendShortcut,
            SnugGlyph.send,
            'Send',
            !choosing &&
                    onlineAllowed &&
                    receiveAddress != null &&
                    (bitcoin || networks?.ready == true) &&
                    (token == null || _canSendToken(token))
                ? () => shortcutTo(View.send)
                : null,
          );
    final receive = leadIn
        ? const SizedBox.shrink()
        : shortcut(
            _receiveShortcut,
            SnugGlyph.receive,
            'Receive',
            choosing || receiveAddress == null
                ? null
                : () => shortcutTo(View.receive),
          );
    return [
      KeyedSubtree(
        key: leadIn ? null : const ValueKey('balance panel'),
        child: WeekView(
          open: choosing || (token != null && spec == null) ? null : weekSource,
          asset: asset,
          token: spec,
          currency: currency,
          refresh: _weekRefresh,
          spot: token == null
              ? _fiat?.rates?.unitPrice(asset, currency)
              : spec == null
              ? null
              : tokenQuote?.unitPrice(spec, _fiat?.rates, currency),
          quoteLoading: token == null
              ? _fiat?.loading == true
              : (_markets?.loading == true && tokenQuote == null) ||
                    _fiat?.awaitingRates == true,
          builder: (week, loading) => BitcoinPanel(
            enableWeek: widget.weeks != null,
            week: leadIn ? _traceVisit?.week : week,
            loadingWeek: leadIn
                ? _traceVisit!.loadingWeek
                : loading ||
                      (choosing && widget.weeks != null) ||
                      (weekSource != null &&
                          custom?.waiting == true &&
                          spec == null),
            key: leadIn ? null : _dashboardPanel,
            ribbonKey: _skyKey,
            plotKey: _plotKey,
            handoff: leadIn,
            asset: choosing ? null : asset,
            token: token,
            sentVisit: leadIn || justSubmitted == null ? null : outcomeVisit,
            value: choosing
                ? null
                : token != null
                ? '$tokenValue ${token.symbol}'
                : bitcoin
                ? (shown == null ? null : displayAmount(shown, useSats))
                : (native == null
                      ? '— ${asset.symbol}'
                      : asset.format(native, places: 8)),
            fiatValue: choosing
                ? null
                : custom != null
                ? (hidden || !onlineAllowed ? null : custom.estimate ?? '—')
                : bitcoin
                ? _fiatValue(shown, currency)
                : hidden || !onlineAllowed
                ? null
                : native == null
                ? '—'
                : _fiat?.rates?.nativeValue(asset, native, currency) ?? '—',
            fiatCode: currency.code,
            concealed: hidden,
            status: choosing
                ? 'Checking balances…'
                : custom != null
                ? hidden
                      ? 'Balance hidden'
                      : [
                          custom.identity,
                          if (custom.note != null)
                            custom.note!
                          else if (custom.waiting)
                            'Checking balance…',
                        ].join(' · ')
                : bitcoin
                ? status
                : nativeStatusLabel(),
            pending: choosing
                ? false
                : custom != null
                ? custom.pending || custom.waiting
                : bitcoin
                ? cached || count > 0
                : networks?.held(asset) == true ||
                      networks?.loading(asset) == true,
            onToggle: () {
              if (!active()) return;
              feedback();
              setState(() {
                hidden = !hidden;
                justSubmitted = null;
                _nativeUncertain = null;
                _updateFiatVisibility();
              });
            },
          ),
        ),
      ),
      if (!leadIn)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: big
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    GoldReveal(GoldPart.actions, child: send),
                    const SizedBox(height: 10),
                    GoldReveal(GoldPart.receive, child: receive),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: GoldReveal(GoldPart.actions, child: send)),
                    const SizedBox(width: 13),
                    Expanded(
                      child: GoldReveal(GoldPart.receive, child: receive),
                    ),
                  ],
                ),
        ),
      GoldReveal(
        GoldPart.content,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (bitcoin && cached && !hidden && !connecting)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  lastCheckText(lastUpdate, payments.tip),
                  textAlign: TextAlign.center,
                  style: walletMessageDetail,
                ),
              ),
            if (updateState == 'offline') ...[
              const SizedBox(height: 14),
              const Text(
                'Offline for this session',
                textAlign: TextAlign.center,
                style: walletMessageDetail,
              ),
            ] else if (!onlineAllowed && !connecting && !leadIn) ...[
              const SizedBox(height: 14),
              connectionCard(),
            ],
            AssetRows(
              progressLabel: leadIn
                  ? null
                  : busy
                  ? SendMotion.process.label
                  : connecting
                  ? 'Connecting wallet'
                  : null,
              selected: choosing || token != null ? null : asset,
              selectedToken: token,
              holdings: holdings,
              onSelectToken: leadIn || busy
                  ? null
                  : (t) {
                      if (active()) selectAsset(t.network, token: t);
                    },
              onTokenDetails: leadIn || busy
                  ? null
                  : (t) {
                      if (active()) tokenKey.currentState?.showDetails(t);
                    },
              balances: {
                Asset.btc: shown == null ? '—' : displayAmount(shown, useSats),
                for (final a in Asset.values.skip(1))
                  a: units[a] == null
                      ? (networks?.loading(a) == true ? '…' : '—')
                      : a.format(units[a]!, places: 8),
              },
              concealed: hidden,
              onSelect: leadIn || busy
                  ? null
                  : (next) {
                      if (active()) selectAsset(next);
                    },
            ),
            if (networks != null)
              TokenDashboard(
                key: leadIn ? null : tokenKey,
                session: networks!.watch,
                currency: currency,
                prices: _markets,
                weeks: weekSource,
                rates: _fiat?.rates,
                openToken: (token, send) {
                  if (active()) _openCustom(token, send);
                },
                concealed: hidden,
                enabled: !leadIn && !busy,
                onInteraction: () {
                  if (active()) touch();
                },
              ),
            if (!choosing && bitcoin && !hidden && payments.incomplete)
              const Text('History incomplete. Spending paused.'),
          ],
        ),
      ),
    ];
  }

  Widget _wordGrid(List<int> words) => SnugSurface(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: LayoutBuilder(
      builder: (context, c) {
        // Reading and TalkBack order stay the same when type is enlarged.
        final pairs =
            c.maxWidth >= MediaQuery.textScalerOf(context).scale(16) * 16 + 16;
        final columns = pairs ? 2 : 1;
        return Column(
          children: [
            for (int first = 0; first < words.length; first += columns) ...[
              if (first != 0) const Divider(height: 1),
              Row(
                children: [
                  for (
                    int i = first;
                    i < first + columns && i < words.length;
                    i++
                  ) ...[
                    if (i != first) const SizedBox(width: 16),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        child: Text(
                          '${i + 1}. ${backupEnglish[words[i]]}',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Snug.ink,
                            height: 1.3,
                            fontFeatures: [ui.FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    ),
  );

  // Read-only check against the address established at authenticated unlock.
  // A valid checksum alone cannot establish that a backup is for this wallet.
  Future<void> verifyWrittenBackup() async {
    final address = owner;
    if (page != View.checkBackup ||
        address == null ||
        busy ||
        words.length != folio?.wordCount ||
        !backupValid(words))
      return;
    // Consume the entry pad immediately. No separate caller copy survives
    // while the worker runs or if the user leaves during verification.
    final check = rebuild(words);
    go(View.checkingBackup);
    final session = epoch, operation = edit;
    View outcome;
    try {
      final candidate = await check;
      outcome = candidate == address ? View.backupMatched : View.backupMismatch;
    } catch (_) {
      outcome = View.backupError;
    }
    if (!valid(session) ||
        operation != edit ||
        owner != address ||
        page != View.checkingBackup)
      return;
    go(outcome);
    if (outcome == View.backupMatched) {
      feedback(SnugCue.success);
      unawaited(folio?.recordCheck());
    }
    if (outcome == View.backupMismatch) feedback(SnugCue.warning);
  }

  Widget lostBackupNote() => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xfffff7e7),
      border: Border.all(color: const Color(0xfff7dfab)),
      borderRadius: BorderRadius.circular(16),
    ),
    child: DefaultTextStyle(
      style: const TextStyle(
        fontFamily: 'DMSans',
        fontSize: 14,
        height: 1.48,
        color: Color(0xff533f21),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: Color(0xff865105),
                size: 20,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Lost your ${folio!.wordCount} words?',
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.3,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 10),
          Text(
            '${walletRecovery(folio!.wordCount)} Keep this wallet installed. If your paper copy was destroyed and stayed private, open Review backup, tap View recovery words and authenticate to write a new copy.',
          ),
          SizedBox(height: 8),
          Text(
            'If someone else might have your words, every coin and token is at risk. Create a new wallet on another trusted device. Write down and verify its new recovery words.',
          ),
          SizedBox(height: 8),
          Text(
            'Move every coin and token to the new wallet on its own network. Wait for confirmation and check every balance. Stop using the old addresses.',
          ),
        ],
      ),
    ),
  );

  List<Widget> verificationResult() {
    final matched = page == View.backupMatched;
    final mismatch = page == View.backupMismatch;
    return [
      const SizedBox(height: 12),
      card([
        Center(
          child: matched
              ? const PocketArt(PocketScene.success, size: 106)
              : mismatch
              ? const PocketArt(PocketScene.warning, size: 96)
              : const Icon(Icons.refresh_rounded, size: 48, color: Snug.blue),
        ),
        const SizedBox(height: 12),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            matched
                ? 'Backup verified'
                : mismatch
                ? 'Backup doesn’t match'
                : 'Couldn’t check backup',
            textAlign: TextAlign.center,
            style: Snug.title,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          matched
              ? '${walletRecovery(folio!.wordCount)} Keep your written backup safe and private.'
              : mismatch
              ? 'These words belong to a different wallet. Check your written backup and the order of the words. Your wallet is unchanged.'
              : 'The check could not finish. Your wallet is unchanged. Please try again.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, color: Snug.muted, height: 1.5),
        ),
        const SizedBox(height: 10),
        if (matched && folio?.checkNotSaved == true)
          const Text(
            'The check date couldn’t be saved on this phone.',
            style: TextStyle(color: Snug.muted),
            textAlign: TextAlign.center,
          ),
        if (!matched) button('Try again', () => go(View.checkBackup)),
        button('Done', () => go(View.settings), plain: !matched),
      ]),
      if (mismatch) ...[const SizedBox(height: 16), lostBackupNote()],
    ];
  }

  List<Widget> preferences() => [
    TickerMode(
      enabled: sheets.isEmpty,
      child: FolioSettings(
        store: folio!,
        options: options,
        open: openFolio,
        version: appVersion,
        onToggle: writingOptions
            ? null
            : (mask, value) => changeSetting(mask, value ? mask : 0),
        onPrivacy: () => go(View.privacy),
        lock: () => lock(manual: true),
        remove: beginRemoval,
      ),
    ),
  ];

  Widget withFolio(Widget scaffold) {
    final visit = _review;
    final indices = visit?.indices;
    final choosing =
        pickingFee &&
        page == View.send &&
        !busy &&
        owner != null &&
        !retryingOriginal;
    final visible =
        page == View.settings &&
        sheets.isNotEmpty &&
        folio != null &&
        owner != null;
    final covered = visible || choosing;
    return SnugFeedback(
      enabled: options & 8 == 0,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeFocus(
            excluding: covered,
            child: ExcludeSemantics(
              excluding: covered,
              child: IgnorePointer(ignoring: covered, child: scaffold),
            ),
          ),
          if (choosing)
            FeePicker(
              selected: speed,
              quotes: {
                for (final option in FeeSpeed.values)
                  option: feePreview(option),
              },
              isMax: usingMax || amount.text.isEmpty,
              pending: feeTable == null,
              adjusted: feeTable?.hasAdjustedRates ?? false,
              interact: touch,
              choose: finishPicking,
            ),
          if (visible)
            FolioSheet(
              key: visit == null ? ValueKey(sheets.last) : ObjectKey(visit),
              pane: sheets.last,
              notificationsOnline: onlineAllowed,
              onNotificationPrompt: _beginNotificationPrompt,
              nested: sheets.length > 1,
              returning: returningToSheet,
              store: folio!,
              open: openFolio,
              close: closeFolio,
              options: options,
              saveTimer: (code) => changeSetting(48, code << 4),
              saveCurrency: (code) =>
                  changeSetting(FiatCurrency.mask, code << 6),
              verify: () => go(View.checkBackup),
              reveal: visit == null ? null : () => _revealBackup(visit),
              revealing: visit?.pending ?? false,
              revealError: visit?.error,
              recoveryGrid: indices == null ? null : _wordGrid(indices),
              privacy: () => go(View.privacy),
              interact: touch,
              cue: () => feedback(),
              address: owner!,
              accounts: networks?.addresses ?? const {},
              watch: networks?.watch,
              email: email,
              active: (pane, store) =>
                  mounted &&
                  page == View.settings &&
                  folio == store &&
                  sheets.isNotEmpty &&
                  sheets.last == pane,
              version: appVersion,
              guide: _RecoveryGuide(
                folio!.wordCount,
                key: const ValueKey('recovery-guide'),
              ),
              lost: lostBackupNote(),
            ),
        ],
      ),
    );
  }

  void offlineFromEntry() {
    if (owner != null || stored != true || busy || page != View.privacy) return;
    go(View.lock);
    if (page == View.lock) unawaited(open(offline: true));
  }

  List<Widget> walletOptionsPage() => [
    WalletOptions(
      version: appVersion,
      reduced: reduced,
      offline: offlineFromEntry,
      privacy: () => setState(() => showWalletOptions = false),
      remove: beginRemoval,
    ),
  ];

  List<Widget> privacy() => [
    title('Privacy and support'),
    if (owner == null && stored == true) ...[
      card([
        const Text(
          'View this wallet without checking for updates or sharing your public addresses. Sending stays off until you lock and unlock normally.',
        ),
        button('Unlock offline', offlineFromEntry),
      ]),
      const SizedBox(height: 16),
    ],
    card([
      const Text(publisher, style: Snug.action),
      const Text('Version $appVersion'),
      if (email.isNotEmpty) ...[
        const SizedBox(height: 4),
        SelectableText(
          email,
          style: const TextStyle(
            color: Snug.blue,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
      const SizedBox(height: 12),
      const Text(
        'Never share your recovery words or private keys, even with support.',
        style: TextStyle(fontSize: 14, height: 1.45, color: Snug.muted),
      ),
    ]),
    const SizedBox(height: 16),
    card([
      Semantics(
        header: true,
        child: const Text(
          'CoinSnug · Privacy policy',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 19,
            letterSpacing: -.4,
          ),
        ),
      ),
      for (final line in terms) ...[
        const Divider(height: 32),
        Semantics(header: true, child: Text(line.$1, style: Snug.action)),
        const SizedBox(height: 8),
        Text(
          line.$2,
          style: const TextStyle(
            fontSize: 16,
            height: 1.55,
            color: Color(0xff394462),
          ),
        ),
      ],
    ]),
    const SizedBox(height: 16),
    SnugSurface(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        children: [
          note(
            'Wallet limits',
            'CoinSnug checks your full payment history before sending. A payment can use up to 64 inputs. Fees are shown before approval.',
            Icons.info_outline_rounded,
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Open-source licences', style: Snug.action),
            trailing: const SnugIcon(SnugGlyph.chevron, size: 21),
            onTap: () =>
                showLicensePage(context: context, applicationName: 'CoinSnug'),
          ),
        ],
      ),
    ),
  ];

  Widget _paymentReview() {
    final btc = selected == Asset.btc ? plan! : null;
    final notice = message.isEmpty ? null : WalletNotice(message);
    return SilkReview(
      key: _silkReviewKey,
      clock: reviewClock!,
      notice: notice,
      details: btc == null
          ? ReviewDetails.native(nativePlan!)
          : ReviewDetails.bitcoin(
              recipient: btc.recipient,
              satoshis: btc.amount,
              feeSats: btc.fee,
            ),
      confirm: btc == null ? submitNative : send,
      edit: () => go(View.send),
      retry: btc != null && retryingOriginal,
      warnings: btc == null ? const [] : _bitcoinWarnings(btc),
    );
  }

  List<Widget> _bitcoinWarnings(Plan p) => [
    if (maximumWarning(p) case final warning?)
      Padding(padding: const EdgeInsets.only(top: 12), child: warning),
    if (retryingOriginal) Text('Same transaction ID · ${p.txid}'),
    if (!retryingOriginal &&
        outbox.items.values.any(
          (r) => r.recipient == p.recipient && r.total - r.fee == p.amount,
        ))
      note(
        'Possible duplicate payment',
        'An unresolved payment has this same address and amount. Approving sends a separate payment. Check Activity first.',
        Icons.warning_amber_rounded,
        warning: true,
      ),
    if (p.coins.any((c) => outbox.items.containsKey(c.txid)))
      const Padding(
        padding: EdgeInsets.only(top: 12),
        child: Text(
          'This payment uses change from a pending send. It depends on that payment confirming.',
        ),
      ),
  ];

  List<Widget> content(BoxConstraints viewport) {
    if (page == View.lock) return storageError();
    if (busy && page == View.home) return dashboard();
    if (busy) {
      final payment = switch (page) {
        View.review => SendMotion.check,
        View.send => SendMotion.prepare,
        _ => null,
      };
      final label =
          payment?.label ??
          switch (page) {
            View.notice => 'Preparing wallet…',
            View.verify || View.skipVerification => 'Saving wallet…',
            View.restore => 'Restoring wallet…',
            View.finalDelete => 'Confirming deletion…',
            _ => 'Checking…',
          };
      return [
        RippleWait(
          label,
          payment: payment,
          viewport: viewport.biggest,
          warn: page == View.review,
          approval: page == View.review && owner != null && approving != null
              ? bitcoinText(approving!)
              : null,
        ),
      ];
    }
    switch (page) {
      case View.lock:
        return storageError();
      case View.notice:
        return setupIntro();
      case View.settings:
        return preferences();
      case View.checkBackup:
        return editor();
      case View.recheckingRemoval:
        return [RippleWait('Rechecking Bitcoin…')];
      case View.checkingRemoval:
      case View.checkingBackup:
        final label = page == View.checkingRemoval
            ? 'Checking payments'
            : 'Checking backup';
        return [RippleWait('$label…')];
      case View.backupMatched:
      case View.backupMismatch:
      case View.backupError:
        return verificationResult();
      case View.privacy:
        return showWalletOptions && owner == null && stored == true
            ? walletOptionsPage()
            : privacy();
      case View.remove:
        return removePage();
      case View.finalDelete:
        return confirmRemoval();
      case View.backup:
        return [
          const HaloHeading('Write down all 24 words', 2, 3),
          const Text(
            'One backup covers all your networks. Write each number and word on paper in order. Keep it private. Avoid photos and cloud copies.',
            style: SetupType.guidance,
          ),
          const SizedBox(height: 16),
          _wordGrid(words),
          const SizedBox(height: 4),
          HaloNext('Confirm my backup', () {
            feedback();
            startChallenge();
          }),
          _skipLink(),
        ];
      case View.skipVerification:
        return [_skipWarning()];
      case View.verify:
      case View.restore:
        return editor();
      case View.home:
        return dashboard();
      case View.receive:
        return [
          if (_custom != null &&
              selected == Asset.xrp &&
              !_canReceiveXrp(_custom!))
            ..._receiveTrust(_custom!, ready: false)
          else ...[
            RippleReceive(
              address: receiveAddress!,
              asset: selected,
              tokenSymbol: _custom?.symbol,
            ),
            KeyedSubtree(
              key: const ValueKey('copy-action'),
              child: TraceReveal(
                TracePart.copy,
                child: Settle(
                  enabled: !reduced && !_traceEntry,
                  travel: 8,
                  duration: Pace.forward,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(2, 12, 2, 0),
                    child: CopyAddressButton(
                      copy: () async {
                        final id = epoch;
                        try {
                          await Clipboard.setData(
                            ClipboardData(text: receiveAddress!),
                          );
                          if (valid(id) && page == View.receive) {
                            if (message == 'Copy unavailable.')
                              setState(() => message = '');
                            return true;
                          }
                        } catch (_) {
                          if (valid(id) && page == View.receive)
                            setState(() => message = 'Copy unavailable.');
                        }
                        return false;
                      },
                    ),
                  ),
                ),
              ),
            ),
            TraceReveal(
              TracePart.footnote,
              child: Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  _custom != null
                      ? _customInstructions(_custom!)
                      : switch (selected) {
                          Asset.btc => 'This address stays the same for deposits and change. Anyone who knows it can link your Bitcoin activity.',
                          Asset.usdt => 'Use Ethereum (ERC-20) only. Avoid TRC-20 and BEP-20. You’ll need ETH to send USDT.',
                          Asset.eth || Asset.bnb =>
                            'ETH, USDT and BNB share this address. For ${selected.symbol}, choose ${selected.network}.',
                          Asset.sol => 'Use this address for SOL. For an SPL transfer, choose the token on the dashboard to verify its mint.',
                          Asset.xrp => 'No tag needed. The first deposit must cover the XRP Ledger account reserve.',
                        },
                  textAlign: TextAlign.center,
                  style: walletMessageDetail,
                ),
              ),
            ),
            if (_custom != null) ...[
              _tokenIdentity(_custom!),
              if (selected == Asset.xrp)
                ..._receiveTrust(_custom!, ready: true),
            ],
          ],
        ];
      case View.scan:
        return cameraView();
      case View.send:
        if (selected != Asset.btc) return nativeForm();
        final live = !snapshotStale;
        final balance = _maskSend
            ? null
            : live
            ? availableSats
            : displayedBalance;
        final ready = canPrepare;
        return [
          if (retryingOriginal) title('Retry original transaction'),
          if (retryingOriginal)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                outbox.items[retryId]?.recipient == null
                    ? 'Enter the original address and BTC amount. Only the same transaction can be submitted.'
                    : 'Check the saved address and amount. Only the same transaction can be submitted.',
              ),
            ),

          ...paymentFields(
            Text.rich(
              TextSpan(
                text: !live && balance != null
                    ? 'Last known · '
                    : live && retryingOriginal
                    ? 'Original inputs · '
                    : 'Available · ',
                children: [
                  TextSpan(
                    text: balance == null ? '—' : bitcoinText(balance),
                    style: TextStyle(
                      color: const Color(0xff3b4c72),
                      fontFamily: 'SnugFigures',
                      fontFamilyFallback: const ['DMSans'],
                      fontWeight: FontWeight.bold,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Snug.muted,
                fontSize: 14,
                height: 1.4,
              ),
            ),
            [
              if (ready &&
                  !retryingOriginal &&
                  outbox.items.values.any((p) => !p.accepted))
                const Padding(
                  padding: EdgeInsets.only(bottom: 13),
                  child: Text(
                    'An earlier payment is still being checked. Only continue for a new payment.',
                    style: TextStyle(color: Color(0xff795218), height: 1.4),
                  ),
                )
              else if (ready && waitingForChange)
                const Padding(
                  padding: EdgeInsets.only(bottom: 13),
                  child: Text(
                    'Change from your last payment will be available once the network sees it.',
                    style: TextStyle(color: Color(0xff485877), height: 1.4),
                  ),
                ),

              if (!_maskSend &&
                  ready &&
                  live &&
                  !retryingOriginal &&
                  displayedBalance != balance &&
                  !waitingForChange &&
                  !outbox.items.values.any((p) => !p.accepted) &&
                  !refreshing)
                Padding(
                  padding: const EdgeInsets.only(bottom: 13),
                  child: Text(
                    history!.entries.any(
                          (tx) =>
                              tx.coinbase &&
                              tx.height != null &&
                              history!.tip.height - tx.height! + 1 < 100,
                        )
                        ? 'A mining reward needs more confirmations before you can spend it.'
                        : 'Available excludes Bitcoin tied up in pending payments.',
                    style: const TextStyle(color: Snug.muted),
                  ),
                ),
            ],
          ),
        ];
      case View.review:
        // Payment reviews have their own scroll view and address panel.
        // A trust limit is an issuer operation, never a transfer.
        return _trustReview(nativePlan!);
      case View.buy:
        if (!sandboxBuyEnabled || owner == null) return const [];
        final visit = epoch;
        final navigation = edit;
        final buyer = owner;
        bool activePurchase() =>
            valid(visit) &&
            navigation == edit &&
            page == View.buy &&
            !busy &&
            owner == buyer &&
            onlineAllowed &&
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
        return [
          BuySandbox(
            addressFor: (asset) =>
                valid(visit) && buyer == owner ? _buyAddress(asset) : null,
            key: buyKey,
            // The scroll view below provides the outer insets.
            availableHeight: (viewport.maxHeight - 18).clamp(0.0, 1000.0),
            onSheetTouch: touch,
            initialCurrency: FiatCurrency.fromOptions(options),
            online: onlineAllowed,
            checkoutFactory: kDebugMode ? widget.checkoutFactory : null,
            active: activePurchase,
            onCheckoutReturn: (notice) {
              // An old browser dismissal must never unlock the wallet or
              // redirect a newer tab. Closing checkout is not a receipt.
              if (!activePurchase()) return;
              go(View.home);
              if (page != View.home) return;
              setState(() {
                outcomeVisit++;
                message = notice ?? '';
              });
            },
          ),
        ];
      case View.activity:
        if (hidden)
          return [
            title('Activity'),
            const ActivityGraphPreview(concealed: true),
            const SizedBox(height: 14),
            card([
              note(
                'Amounts hidden',
                'Show your balance to see payment details.',
                Icons.visibility_off_outlined,
              ),
              button('Show balance', () {
                setState(() => hidden = false);
                _updateFiatVisibility();
                _refreshActivityBitcoin();
              }),
            ]),
          ];
        // The unlocked timeline has its own lazy sliver body in build().
        return const [];
    }
  }

  Widget pageColumn(BoxConstraints viewport) {
    final widgets = content(viewport);
    final visit = _viewVisit;
    final notice = message;
    final outcome = outcomeVisit;
    final footer =
        widgets.isNotEmpty &&
            (widgets.last.key == const ValueKey('review-action') ||
                widgets.last.key == const ValueKey('copy-action'))
        ? widgets.last
        : null;
    final landingPage = page == View.lock;
    return Column(
      mainAxisAlignment: footer != null || landingPage
          ? MainAxisAlignment.spaceBetween
          : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (notice.isNotEmpty && page == View.home)
              WalletNotice(
                notice,
                key: const ValueKey('wallet-payment-result'),
                onDismiss: () {
                  if (!_currentTab(View.home, visit) ||
                      notice != message ||
                      outcome != outcomeVisit) {
                    return;
                  }
                  setState(() {
                    message = '';
                    outcomeId = null;
                  });
                },
              )
            else if (message.isNotEmpty)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: landingPage ? 20 : 0),
                child: GoldReveal(
                  GoldPart.content,
                  child: WalletNotice(message),
                ),
              ),
            ...widgets.take(widgets.length - (footer == null ? 0 : 1)),
          ],
        ),
        ?footer,
        if (landingPage)
          Padding(
            padding: EdgeInsets.fromLTRB(
              viewport.maxWidth < 360 ? 16 : 20,
              18,
              viewport.maxWidth < 360 ? 16 : 20,
              0,
            ),
            child: FadeTransition(
              opacity: intro.drive(CurveTween(curve: Pace.version)),
              child: const Text(
                'Version $appVersion',
                key: ValueKey('landing-version'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'DMSans',
                  fontSize: 12.5,
                  height: 1.28,
                  fontWeight: FontWeight.w400,
                  letterSpacing: .12,
                  color: Color(0xff626e87),
                ),
              ),
            ),
          ),
      ],
    );
  }

  // This wallet has one secure route. Translate only the current view while
  // previewing Back. Never retain a second tree with a balance or backup in it.
  final backOffset = ValueNotifier<double>(0);
  View? backFrom;
  @override
  bool handleStartBackGesture(PredictiveBackEvent event) {
    if (!mounted ||
        busy ||
        page == View.lock ||
        ModalRoute.of(context)?.isCurrent != true)
      return false;
    backFrom = page;
    handleUpdateBackGestureProgress(event);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent event) {
    if (!mounted || backFrom != page || reduced || privateEntry) return;
    backOffset.value =
        (event.swipeEdge == SwipeEdge.left ? 1 : -1) * event.progress;
  }

  @override
  void handleCommitBackGesture() {
    if (!mounted) return;
    final previous = backFrom;
    handleCancelBackGesture();
    if (previous == page && !busy) back();
  }

  @override
  void handleCancelBackGesture() {
    if (!mounted) return;
    backFrom = null;
    backOffset.value = 0;
  }

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
    child: PopScope(
      canPop: page == View.lock && !busy && departure == null,
      onPopInvokedWithResult: (pop, _) {
        if (!pop) back();
      },
      child: LaunchFrame(
        clock: intro,
        silkWave: page == View.lock && stored == true && departure == null,
        checking:
            page == View.lock &&
            stored == null &&
            busy &&
            !keepLockDuringCheck &&
            departure == null &&
            !returningFromBackground &&
            launchArtworkReady,
        unlocking: openingWallet && page == View.lock,
        unlockLoaderKey: _loaderKey,
        child: IgnorePointer(
          key: departure == null
              ? null
              : ValueKey(
                  departure == HaloExit.seal ? 'halo-lock' : 'halo-return',
                ),
          ignoring: departure != null,
          child: ExcludeFocus(
            excluding: departure != null,
            child: ExcludeSemantics(
              excluding: departure != null,
              child: withFolio(buildScaffold()),
            ),
          ),
        ),
      ),
    ),
  );

  Widget buildScaffold() => page == View.lock && !statusFailed
      ? entryScreen()
      : GoldThread(
          clock: _threadEntry ? _thread.view : kAlwaysCompleteAnimation,
          ripple: _rippleEntry,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GoldTrace(
                visit: _traceEntry ? _traceVisit : null,
                child: walletScaffold(),
              ),
              if (_traceEntry)
                GoldTraceOverlay(visit: _traceVisit!, leadIn: _traceLead),
              if (page == View.home && _threadEntry)
                GoldThreadMark(
                  loaderKey: _rippleEntry ? null : _loaderKey,
                  setup: _rippleEntry
                      ? HaloWait(
                          key: _setupHalo,
                          approved: true,
                          stage: _homeEntrance == _HomeEntrance.restore
                              ? HaloStage.restoring
                              : HaloStage.saving,
                        )
                      : null,
                ),
            ],
          ),
        );

  Widget _navigation(View activeTab) {
    final visit = _viewVisit;
    return GoldReveal(
      GoldPart.navigation,
      child: Settle(
        enabled: _homeEntrance == _HomeEntrance.regular && activeTab == page,
        duration: Pace.back,
        travel: 15,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(
              top: BorderSide(color: Color(0xffe2e7f4), width: .8),
            ),
            boxShadow: [
              BoxShadow(
                color: Color(0x0817317a),
                blurRadius: 24,
                offset: Offset(0, -4),
              ),
            ],
          ),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                child: NavigationBar(
                  backgroundColor: Colors.transparent,
                  labelPadding: const EdgeInsets.only(bottom: 12),
                  animationDuration: reduced ? Duration.zero : Pace.tab,
                  selectedIndex: _tabs.indexOf(activeTab),
                  onDestinationSelected: (i) {
                    if (!_currentTab(activeTab, visit) || busy) return;
                    if (i < 0 || i >= _tabs.length) return;
                    final target = _tabs[i];
                    if (target != page) go(target);
                  },
                  destinations: const [
                    NavigationDestination(
                      icon: SnugIcon(SnugGlyph.wallet, size: 22.6),
                      label: 'Wallet',
                    ),
                    if (sandboxBuyEnabled)
                      NavigationDestination(
                        icon: Icon(Icons.add_circle_outline_rounded, size: 23),
                        label: 'Buy',
                      ),
                    NavigationDestination(
                      icon: SnugIcon(SnugGlyph.activity, size: 22.6),
                      label: 'Activity',
                    ),
                    NavigationDestination(
                      icon: SnugIcon(SnugGlyph.settings, size: 22.6),
                      label: 'Settings',
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 0,
                left: 9,
                right: 9,
                child: IgnorePointer(
                  child: AnimatedAlign(
                    alignment: Alignment(
                      2.0 * _tabs.indexOf(activeTab) / (_tabs.length - 1) - 1,
                      0,
                    ),
                    duration: reduced ? Duration.zero : Pace.tab,
                    curve: Pace.settle,
                    child: FractionallySizedBox(
                      widthFactor: 1 / _tabs.length,
                      child: const Center(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Snug.blue,
                            borderRadius: BorderRadius.all(Radius.circular(2)),
                          ),
                          child: SizedBox(width: 38, height: 2.7),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _traceLead(BuildContext context) {
    if (!_traceEntry || owner == null) return const SizedBox.shrink();
    final visit = _traceVisit!;
    final parts = dashboard(leadIn: true);
    return TraceLeadIn(
      visit: visit,
      balance: GoldThread(
        clock: visit.opening == 1
            ? kAlwaysCompleteAnimation
            : AlwaysStoppedAnimation(visit.opening),
        ripple: visit.ripple,
        child: parts.first,
      ),
      payments: parts.last,
      rail: _navigation(View.home),
    );
  }

  bool get _paymentWait => busy && (page == View.send || page == View.review);

  WalletStage? get _walletStage => busy
      ? null
      : switch (page) {
          View.privacy
              when showWalletOptions && owner == null && stored == true =>
            WalletStage.options,
          View.remove => WalletStage.review,
          View.finalDelete => WalletStage.confirm,
          _ => null,
        };

  bool get _whiteSurface =>
      _showSilkReview ||
      _walletStage != null ||
      _paymentWait ||
      page == View.buy ||
      page == View.settings ||
      page == View.home ||
      page == View.send ||
      page == View.receive;

  Widget walletScaffold() => Scaffold(
    backgroundColor: _whiteSurface ? Colors.white : null,
    bottomNavigationBar: tab ? _navigation(page) : null,
    appBar: AppBar(
      backgroundColor: _whiteSurface ? Colors.white : null,
      centerTitle:
          page == View.send || page == View.receive || page == View.review,
      leadingWidth:
          page == View.send || page == View.receive || page == View.review
          ? 64
          : null,
      automaticallyImplyLeading: false,
      leading: page != View.home && page != View.lock
          ? _traceEntry
                ? TraceReveal(
                    TracePart.heading,
                    child: BackButton(onPressed: back),
                  )
                : TweenAnimationBuilder<double>(
                    tween: Tween(
                      begin: reduced || privateEntry ? 1 : 0,
                      end: 1,
                    ),
                    duration: reduced || privateEntry
                        ? Duration.zero
                        : Pace.detail,
                    curve: const Interval(.22, 1, curve: Curves.easeOut),
                    child: BackButton(onPressed: back),
                    builder: (_, t, button) =>
                        Opacity(opacity: t, child: button),
                  )
          : null,
      titleSpacing: page != View.home && page != View.lock ? 0 : 20,
      title: page == View.lock
          ? null
          : const {View.send, View.review, View.receive}.contains(page)
          ? Settle(
              key: ValueKey(page),
              enabled: !_traceEntry,
              travel: 6,
              duration: Pace.back,
              child: TraceReveal(
                TracePart.heading,
                child: Semantics(
                  header: true,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      switch (page) {
                        View.send =>
                          retryingOriginal
                              ? 'Bitcoin'
                              : _settingLimit
                              ? 'Set trust limit'
                              : 'Send ${_custom?.symbol ?? selected.title}',
                        View.review =>
                          _settingLimit
                              ? 'Review trust line'
                              : busy
                              ? 'Payment'
                              : 'Review payment',
                        _ => 'Receive ${_custom?.symbol ?? selected.title}',
                      },
                      style: Snug.title.copyWith(
                        fontSize: 20.5,
                        letterSpacing: -.62,
                      ),
                    ),
                  ),
                ),
              ),
            )
          : TweenAnimationBuilder<double>(
              tween: Tween(end: page == View.home ? 0 : 36),
              duration: reduced || privateEntry ? Duration.zero : Pace.tab,
              curve: Pace.settle,
              builder: (_, x, child) => Transform.translate(
                offset: Offset(x - (page == View.home ? 0 : 36), 0),
                child: child,
              ),
              child: const GoldReveal(
                GoldPart.toolbar,
                child: Image(
                  image: wordmark,
                  width: 136,
                  height: 136 * (395 / 1800),
                  semanticLabel: 'CoinSnug',
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
      actions: [
        if (_walletStage case final stage?) WalletStageBadge(stage),
        if (page == View.lock && !busy && statusFailed)
          FadeTransition(
            opacity: intro.drive(CurveTween(curve: Pace.shield)),
            child: IconButton(
              tooltip: 'Privacy and support',
              onPressed: () => go(View.privacy),
              icon: const SnugIcon(SnugGlyph.privacy, size: 23),
            ),
          ),
        if (page == View.home &&
            walletPull != null &&
            !busy &&
            !_connectingWallet)
          pullFeedback(walletPull!),
        if (owner != null && !removalScreen)
          GoldReveal(
            GoldPart.lock,
            child: IconButton(
              onPressed: () => lock(manual: true),
              tooltip: 'Lock',
              icon: const SnugIcon(SnugGlyph.lock, size: 23),
            ),
          ),
        const SizedBox(width: 8),
      ],
    ),
    body: PageStorage(
      bucket: sessionScroll,
      child: SafeArea(
        child: Listener(
          onPointerDown: (_) => touch(),
          child: ValueListenableBuilder<double>(
            valueListenable: backOffset,
            builder: (_, d, child) => AnimatedSlide(
              offset: Offset(page == backFrom ? d * .075 : 0, 0),
              duration: reduced || privateEntry || d != 0 || page == View.lock
                  ? Duration.zero
                  : Snug.normal,
              curve: Snug.ease,
              child: child,
            ),
            child: EdgeBack(
              stationary: page == View.receive,
              key: ValueKey(page),
              onBack: canSwipeBack
                  ? () {
                      if (canSwipeBack) back();
                    }
                  : null,
              child: ScreenEntrance(
                kind: arrival,
                direction: direction,
                child:
                    busy &&
                        const {
                          View.notice,
                          View.restore,
                          View.verify,
                          View.skipVerification,
                        }.contains(page)
                    ? HaloWait(
                        key: _setupHalo,
                        approved: _setupApproved,
                        stage: switch (page) {
                          View.notice => HaloStage.creating,
                          View.restore => HaloStage.restoring,
                          _ => HaloStage.saving,
                        },
                      )
                    : _showSilkReview
                    ? _paymentReview()
                    : page == View.activity && (!busy || _cancelling) && !hidden
                    ? _activity()
                    : LayoutBuilder(
                        builder: (context, space) {
                          final landingPage = page == View.lock;
                          final topPadding = page == View.buy
                              ? 6.0
                              : landingPage ||
                                    page == View.settings ||
                                    _walletStage != null
                              ? 0.0
                              : page == View.home
                              ? 13.0
                              // The Buy header includes a padded 48 dp target.
                              : page == View.buy
                              ? 10.0
                              : 12.0;
                          final sidePadding = landingPage
                              ? 0.0
                              : space.maxWidth < 360
                              ? 16.0
                              : 20.0;
                          final bottomPadding =
                              page == View.buy ||
                                  page == View.lock ||
                                  page == View.remove
                              ? 12.0
                              : page == View.send || page == View.receive
                              ? 19.0
                              : 24.0;
                          // Each Buy visit starts at the top of a new amount
                          // form. Do not restore a scrolled review's offset.
                          final scrollKey = tab && page != View.buy
                              ? PageStorageKey((
                                  page,
                                  page == View.home ? outcomeVisit : 0,
                                ))
                              : ValueKey((page, busy));
                          final insets = EdgeInsets.fromLTRB(
                            sidePadding,
                            topPadding,
                            sidePadding,
                            bottomPadding,
                          );
                          final content = Center(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: landingPage ? space.maxWidth : 480,
                                minHeight:
                                    (page == View.lock ||
                                            ((page == View.send ||
                                                    page == View.receive) &&
                                                !busy)) &&
                                        space.hasBoundedHeight
                                    ? (space.maxHeight -
                                              topPadding -
                                              bottomPadding)
                                          .clamp(0.0, double.infinity)
                                    : 0,
                              ),
                              child: pageColumn(space),
                            ),
                          );
                          if (page != View.home) {
                            final scroll = SingleChildScrollView(
                              key: scrollKey,
                              physics: const BouncingScrollPhysics(),
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              padding: insets,
                              child: content,
                            );
                            return page == View.buy
                                ? DecoratedBox(
                                    decoration: BuySandbox.background,
                                    child: scroll,
                                  )
                                : scroll;
                          }
                          // Keep the scroll spring intact when the header changes
                          // mid-drag. SingleChildScrollView clamps overscroll
                          // on relayout and can land at the far end of a list.
                          final visit = _viewVisit;
                          return RefreshIndicator.noSpinner(
                            onRefresh: () async {
                              if (_currentTab(View.home, visit)) {
                                await pullWallet();
                              }
                            },
                            onStatusChange: (status) {
                              if (_currentTab(View.home, visit)) {
                                showWalletPull(status);
                              }
                            },
                            semanticsLabel: 'Refresh balance and payments',
                            // Use the wallet spring without Android's
                            // additional stretch over the chart and artwork.
                            child: ScrollConfiguration(
                              behavior: ScrollConfiguration.of(context)
                                  .copyWith(overscroll: false),
                              child: CustomScrollView(
                                key: scrollKey,
                                physics: _DashboardPhysics(
                                  () => _assetExtentAfter,
                                  parent: const BouncingScrollPhysics(),
                                ),
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                slivers: [
                                  SliverToBoxAdapter(
                                    child: Padding(
                                      padding: insets,
                                      child: content,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Only the word count is needed here, never the recovery words.
class _RecoveryGuide extends StatelessWidget {
  const _RecoveryGuide(this.wordCount, {super.key});
  final int wordCount;

  @override
  Widget build(BuildContext context) {
    final steps = [
      'On a trusted device, install a BIP39 wallet from its official source. Check that it supports the networks and paths in Wallet format.',
      'Choose Restore or Import. Enter your $wordCount words in order and leave the optional BIP39 passphrase blank.',
      'Select each network and match its path in Wallet format. For Bitcoin, choose Native SegWit (BIP84). Compare each receiving address.',
      'Add custom tokens on the correct network. Verify the contract for Ethereum or BNB Smart Chain, the mint for Solana, or the issuer and currency code for XRP Ledger.',
      'Let the wallet sync, then check your balance and past payments on each network.',
    ];
    final scaler = MediaQuery.textScalerOf(context);
    final large = scaler.scale(14) > 21;
    final badgeSize = scaler.scale(12) * 1.5 + 3;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xfff3f6ff),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Snug.mist),
      ),
      padding: EdgeInsets.all(large ? 12 : 16),
      child: DefaultTextStyle(
        style: const TextStyle(
          fontFamily: 'DMSans',
          fontSize: 14,
          height: 1.45,
          color: Color(0xff293959),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'If CoinSnug stops operating',
                style: Snug.action.copyWith(color: Snug.navy),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${walletRecovery(wordCount)} You can regain access to your coins and tokens, including USDT, without CoinSnug or your original phone.',
            ),
            for (var i = 0; i < steps.length; i++) ...[
              const SizedBox(height: 12),
              MergeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DecoratedBox(
                      decoration: const BoxDecoration(
                        color: Snug.blue,
                        shape: BoxShape.circle,
                      ),
                      child: SizedBox.square(
                        dimension: badgeSize,
                        child: Center(
                          child: Text(
                            '${i + 1}',
                            semanticsLabel: 'Step ${i + 1}.',
                            style: const TextStyle(
                              fontSize: 12,
                              height: 1.25,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(steps[i])),
                  ],
                ),
              ),
            ],
            const Divider(height: 26, color: Snug.mist),
            const Text(
              'Never share your words or enter them on a website. Anyone with them can spend your coins and tokens.',
              style: TextStyle(color: Snug.navy, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }
}

/// The action is pinned to the trailing edge of the payment list. At large
/// text sizes the link has a separate line rather than splitting either label.
class PaymentsHeading extends StatelessWidget {
  const PaymentsHeading({super.key, required this.onViewAll});
  final VoidCallback onViewAll;

  @override
  Widget build(BuildContext context) {
    final heading = Semantics(
      header: true,
      child: const Text(
        'Payments',
        style: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.bold,
          letterSpacing: -.5,
        ),
      ),
    );
    final link = PressScale(
      child: TextButton(
        onPressed: onViewAll,
        style: TextButton.styleFrom(
          padding: const EdgeInsetsDirectional.only(start: 12),
          minimumSize: const Size(48, 48),
          alignment: AlignmentDirectional.centerEnd,
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'View all',
              style: TextStyle(fontSize: 14.6, letterSpacing: -.35),
            ),
            SizedBox(width: 4),
            SnugIcon(SnugGlyph.chevron, size: 16),
          ],
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context);
        if (box.maxWidth < scale.scale(20) * 5.2 + scale.scale(15) * 3.8 + 46) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading,
              Align(alignment: AlignmentDirectional.centerEnd, child: link),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: heading),
            link,
          ],
        );
      },
    );
  }
}
