import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'wallet.dart' show nativeDestination, signCancellation;
import 'package:flutter/services.dart';
import 'assets.dart';
import 'portfolio.dart' show Movement, NetworkLog;
import 'activity_session.dart';
import 'native_rpc.dart'
    show
        TokenReader,
        WatchedToken,
        NativeRpc,
        EtherActivity,
        EvmRecovery,
        ExpiryProof,
        NativeNotSubmitted;
import 'token_session.dart';
import 'token_ledger.dart';

part 'native_queue.dart';
part 'hold_recovery.dart';

/// Public state for one authenticated wallet. No signing material is retained.
/// Each network refreshes independently. Failed reads never manufacture zero.
final class NativeSession {
  NativeSession(this.owner, this.addresses, this.local, this.open, this.changed)
    : watch = TokenSession(owner, addresses, local) {
    watch.pending = () => pending;
    tokenLog.addListener(_rememberTokens);
    watch.addListener(_discardRemoved);
  }
  final TokenSession watch;
  final tokenLog = TokenLedger();
  // A single live history per network survives tab changes. A session
  // never reuses cursors, addresses or quotes from another unlock.
  final _history = <Asset, NetworkLog>{};
  NetworkLog logFor(Asset a) => _history.putIfAbsent(
    a.feeAsset,
    () => NetworkLog(a.feeAsset, retain: true, remember: _remember),
  );
  NetworkLog get ethLog => logFor(Asset.eth);
  NetworkLog get solLog => logFor(Asset.sol);
  final activity = ActivitySession();
  double activityOffset = 0;
  int activityDays = 30;
  Asset? activityFilter;

  // Finalized public rows only. A snapshot is never a spendable amount,
  // approval, cursor, proof of settlement, or input to chart reconstruction.
  final _saved = <String, Movement>{};
  Future<void>? _hydrating;
  bool _dirty = false, _savingActivity = false, _retryActivityWrite = false;
  Iterable<Movement> get savedActivity => connected
      ? _saved.values.where((m) => m.token == null || _tracked(m.token!))
      : const [];

  bool _tracked(TokenSpec spec) =>
      watch.ready &&
      watch.tokens.any(
        (t) =>
            t.id == spec.id &&
            t.symbol == spec.symbol &&
            (watch.spec(t)?.decimals ?? spec.decimals) == spec.decimals,
      );

  Map<String, String> get _owners => {
    for (final a in historyNetworks)
      if (addresses[a] != null) a.name: addresses[a]!,
  };

  Future<void> loadActivity() =>
      _closed ? Future.value() : _hydrating ??= _loadActivity();

  Future<void> _loadActivity() async {
    try {
      final text = await local
          .invokeMethod<String>('readActivity', owner)
          .timeout(const Duration(seconds: 3));
      if (_closed ||
          text == null ||
          text.isEmpty ||
          text.length > 2000000 ||
          utf8.encode(text).length > 2000000)
        return;
      final root = jsonDecode(text);
      if (root is! Map ||
          root['version'] != 1 ||
          root['owner'] != owner ||
          root['accounts'] is! Map ||
          root['accounts'].length != _owners.length ||
          _owners.entries.any((e) => root['accounts'][e.key] != e.value) ||
          root['rows'] is! List ||
          root['rows'].length > 4096)
        return;
      final restored = <String, Movement>{};
      final specs = <String, TokenSpec>{};
      for (final raw in root['rows'] as List) {
        if (raw is! Map || raw['asset'] == 'BTC') throw const FormatException();
        final a = Asset.values.singleWhere((a) => a.symbol == raw['asset']);
        if (!addresses.containsKey(a.feeAsset)) throw const FormatException();
        TokenSpec? token;
        if (raw.containsKey('contract')) {
          final digits = raw['decimals'];
          if (digits is! int ||
              (a == Asset.xrp ? digits != 96 : digits < 0 || digits > 255))
            throw const FormatException();
          final spec = TokenSpec(
            network: a,
            address: raw['contract'] as String,
            symbol: raw['symbol'] as String,
            currency: raw['currency'] as String,
            decimals: digits,
          );
          token = specs.putIfAbsent(spec.id, () {
            final w = WatchedToken.parse(
              network: a,
              address: spec.address,
              symbol: spec.symbol,
              currency: spec.currency,
            );
            if (w.id != spec.id ||
                w.symbol != spec.symbol ||
                specs.length >= 32)
              throw const FormatException();
            return spec;
          });
          if (spec.symbol != token.symbol ||
              spec.decimals != token.decimals ||
              raw['failed'] != false)
            throw const FormatException();
        }
        final row = Movement.decode(a.feeAsset, raw, saved: true, token: token);
        if (restored.containsKey(row.key)) throw const FormatException();
        restored[row.key] = row;
      }
      if (_closed) return;
      // A slow disk read can finish after a fresh page. Live facts win.
      for (final entry in restored.entries) {
        _saved.putIfAbsent(entry.key, () => entry.value);
      }
      _discardRemoved();
      if (connected && restored.isNotEmpty) changed();
    } catch (_) {
      // A missing, old or damaged display file cannot block wallet access.
    }
  }

  void _discardRemoved() {
    if (_closed || !watch.ready) return;
    final count = _saved.length;
    _saved.removeWhere((_, m) => m.token != null && !_tracked(m.token!));
    if (_saved.length != count) _scheduleActivity();
  }

  void _rememberTokens() {
    if (!connected || !watch.ready) return;
    final finalized = <Movement>[];
    for (final token in watch.tokens) {
      final spec = watch.spec(token);
      if (spec == null) continue;
      final prefix = tokenLog.coverage(spec);
      if (prefix == null) continue;
      final tip = tokenLog.tip(spec);
      finalized.addAll(prefix.rows.where((m) => !m.failed && m.height <= tip));
    }
    _remember(finalized);
  }

  // A canonical by-ID receipt can arrive before an address index catches
  // up. Keep it in the display cache only. It cannot establish pagination
  // coverage, confirm a hold, or replace a richer indexed trace.
  void rememberFinalizedEther(Movement m, {required int finalizedTip}) {
    final hold = _recent[(Asset.eth, m.id)];
    final record = hold?.info;
    if (!connected ||
        m.asset != Asset.eth ||
        m.token != null ||
        m.id != m.id.toLowerCase() ||
        m.height <= 0 ||
        m.height > finalizedTip ||
        finalizedTip > 0x1fffffffffffff ||
        // A reverted native send only spent gas. Successful gas-only
        // rows can belong to token activity and stay with the index.
        m.failed != m.feeOnly ||
        _recent.containsKey((Asset.usdt, m.id)) ||
        _saved.containsKey(m.key)) {
      return;
    }
    if (record != null &&
        (record.token != null ||
            !m.outgoing ||
            hold?.status == NativeStatus.released ||
            record.nonce != null && record.nonce != m.nonce ||
            record.to != null && record.to!.toLowerCase() != m.peer ||
            !m.failed &&
                record.amount != null &&
                record.amount != m.displayAmount)) {
      return;
    }
    _remember([m]);
  }

  Future<void> _rememberSettlement(_Hold hold, NativeStatus status) async {
    final rpc = _service;
    final account = addresses[Asset.eth];
    if (rpc is! NativeRpc ||
        account == null ||
        _saved.containsKey('ETH:${hold.id}')) {
      return;
    }
    try {
      final receipt = await rpc.finalizedEther(account, hold.id);
      if (receipt == null ||
          !connected ||
          !identical(_service, rpc) ||
          account != addresses[Asset.eth] ||
          receipt.movement.id != hold.id ||
          !receipt.movement.outgoing ||
          receipt.movement.failed != (status == NativeStatus.failed)) {
        return;
      }
      rememberFinalizedEther(
        receipt.movement,
        finalizedTip: receipt.finalizedTip,
      );
    } catch (_) {
      // Display lookup failure cannot affect settlement or a later index read.
    }
  }

  void _remember(Iterable<Movement> rows) {
    if (!connected) return;
    var updated = false;
    for (final m in rows) {
      if (m.saved ||
          m.local ||
          m.missing ||
          m.trustSet ||
          m.height <= 0 ||
          m.delta == null ||
          _saved[m.key]?.sameFacts(m) == true)
        continue;
      try {
        _saved[m.key] = Movement.decode(
          m.asset.feeAsset,
          m.snapshot(),
          saved: true,
          token: m.token,
        );
        updated = true;
      } on FormatException {
        // An unsupported snapshot must never interrupt a live reader.
      }
    }
    if (updated || _retryActivityWrite) _scheduleActivity();
  }

  // Coalesce concurrent network replies. A newer snapshot is written only
  // after the older write completes. Changes to block tips alone are free.
  void _scheduleActivity() {
    _dirty = true;
    if (!_savingActivity && !_closed) unawaited(_flushActivity());
  }

  Future<void> _flushActivity() async {
    _savingActivity = true;
    try {
      await loadActivity();
      while (_dirty && !_closed) {
        _dirty = false;
        final sorted = _saved.values.toList()
          ..sort((a, b) {
            final time = b.time.compareTo(a.time);
            return time == 0 ? a.key.compareTo(b.key) : time;
          });
        // A busy network cannot crowd out the other assets. Leave room for
        // 32 tracked tokens and for full precision XRP issued values.
        final counts = <String, int>{};
        final keep = <String>{};
        final rows = <Map<String, Object?>>[];
        int bytes = 2048;
        for (final m in sorted) {
          final group = m.token?.id ?? m.asset.symbol;
          if ((counts[group] ?? 0) >= (m.token == null ? 384 : 48)) continue;
          final row = m.snapshot();
          final size = utf8.encode(jsonEncode(row)).length + 1;
          if (bytes + size > 2000000) continue;
          bytes += size;
          rows.add(row);
          keep.add(m.key);
          counts[group] = (counts[group] ?? 0) + 1;
        }
        _saved.removeWhere((key, _) => !keep.contains(key));
        final data = jsonEncode({
          'version': 1,
          'owner': owner,
          'accounts': _owners,
          'rows': rows,
        });
        _retryActivityWrite =
            await local
                .invokeMethod<bool>('writeActivity', {
                  'owner': owner,
                  'data': data,
                })
                .timeout(const Duration(seconds: 4)) !=
            true;
      }
    } catch (_) {
      // Retry on the next observation, never in a tight write loop.
      _retryActivityWrite = true;
    } finally {
      _savingActivity = false;
      if (_dirty && !_closed) _scheduleActivity();
    }
  }

  bool get connected => !_closed && _service != null;

  final String owner;
  final Map<Asset, String> addresses;
  final MethodChannel local;
  final NativeService Function() open;
  final void Function() changed;
  final _balances = <Asset, BigInt>{};
  final _pending = <(Asset, String), _Hold>{};
  final _recent = <(Asset, String), _Hold>{};
  final _reading = <Asset, Object>{};
  final _dispatching = <Asset, (Asset, String)>{};
  Future<void> _writes = Future.value();

  List<NativeReservation> get pending => _service == null
      ? const []
      : List.unmodifiable(_pending.values.map((h) => h.info));
  List<NativeReservation> get recent => _service == null
      ? const []
      : List.unmodifiable(_recent.values.map((h) => h.info));
  NativeStatus? statusFor(Asset a, String id) =>
      _service == null ? null : _recent[(a, id)]?.status;
  bool statusUnavailable(Asset a, String id) =>
      _service != null && _recent[(a, id)]?.unavailable == true;
  int pendingCount(Asset a) =>
      _pending.values.where((h) => h.asset == a && h.info.token == null).length;
  void finishAttempt(Asset a) => _dispatching.remove(a.feeAsset);
  final _failed = <Asset>{};
  final _expires = <Asset, Timer>{};
  NativeService? _service;
  Timer? _timer;
  bool _closed = false, _ready = false;
  bool get ready => !_closed && _ready;
  NativeService get service {
    if (_closed || _service == null) throw const NativeError('Wallet offline.');
    return _service!;
  }

  // Caps are cumulative in submission order. A latest balance may
  // already include one or several pending sends, so never subtract twice.
  BigInt? _limited(Asset a, BigInt? raw) {
    if (raw == null) return null;
    var value = raw;
    for (final h in _pending.values) {
      final cap = h.asset == a && h.info.token == null
          ? h.info.cap
          : a == h.asset.feeAsset
          ? h.info.gasCap
          : null;
      if (cap != null && cap < value) value = cap;
      if (a == h.asset.feeAsset &&
          h.info.replacementPrice != null &&
          cap != null) {
        final reserved =
            h.info.fee! +
            (h.info.token == null && h.asset == a
                ? h.info.amount!
                : BigInt.zero);
        final replacementCap =
            cap + reserved - h.info.replacementPrice! * BigInt.from(21000);
        if (replacementCap < value)
          value = replacementCap.isNegative ? BigInt.zero : replacementCap;
      }
    }
    return value;
  }

  BigInt? balance(Asset a) =>
      _service == null ? null : _limited(a, _balances[a]);
  bool get readingBalances => _reading.isNotEmpty;
  bool loading(Asset a) => _reading.containsKey(a) && balance(a) == null;
  bool unavailable(Asset a) => _failed.contains(a);
  bool held(Asset a) => pendingCount(a) > 0;
  Iterable<_Hold> _network(Asset a) =>
      _pending.values.where((h) => h.asset.feeAsset == a.feeAsset);
  // Missing legacy sequence metadata precludes another safe approval on
  // this network until reconciled. It never prevents opening the form.
  bool legacy(Asset a) => _network(a).any((h) => h.legacy);
  ({String id, NativeStatus status})? result(Asset a) {
    final h = _recent.values.where((h) => h.asset == a).lastOrNull;
    return _service == null || h == null ? null : (id: h.id, status: h.status);
  }

  Future<void> restore() async {
    final records = await local
        .invokeMapMethod<String, String>('readNativeHolds', owner)
        .timeout(const Duration(seconds: 5));
    if (_closed) return;
    if (_ready ||
        records == null ||
        addresses[Asset.eth] != addresses[Asset.usdt])
      throw const FormatException();
    final entries = <_Hold>[];
    for (final e in records.entries) {
      final a = addresses.keys.singleWhere(
        (a) => a.symbol == e.key,
        orElse: () => throw const FormatException(),
      );
      if (e.value.length > 64 * 901) throw const FormatException();
      final records = e.value.split('|');
      if (records.length > 64) throw const FormatException();
      for (final raw in records) {
        final h = _Hold(a, raw);
        if (entries.any(
          (old) =>
              old.asset.feeAsset == a.feeAsset &&
              (old.legacy ||
                  h.legacy ||
                  h.id == old.id ||
                  h.info.replacementId == old.id ||
                  h.id == old.info.replacementId ||
                  h.info.replacementId != null &&
                      h.info.replacementId == old.info.replacementId ||
                  h.info.nonce != null && h.info.nonce == old.info.nonce),
        )) {
          throw const FormatException();
        }
        entries.add(h);
      }
    }
    for (final h in entries) {
      _pending[h.key] = h;
      _recent[h.key] = h;
    }
    _ready = true;
  }

  // Activity data is read-only, authenticated and scoped to this unlock.
  // One address serves both ETH and ERC-20 USDT. BNB has a separate ledger.
  static const observation = MethodChannel('com.coinsnug.bitcoin/observations');
  static const historyNetworks = [Asset.eth, Asset.sol, Asset.bnb, Asset.xrp];
  Future<bool>? _binding;
  bool _polling = false;
  BigInt? observed(Asset a) => _service == null ? null : _balances[a];

  // End every timeout when the unlock ends, including a platform call
  // interrupted before the native handler had a chance to reply.
  final _waiting = <Completer<void>>{};
  Future<T?> _observe<T>(String method, Object? args, int seconds) async {
    if (_closed) return null;
    final end = Completer<void>();
    _waiting.add(end);
    try {
      return await Future.any<T?>([
        observation.invokeMethod<T>(method, args),
        end.future.then<T?>((_) => null),
      ]).timeout(Duration(seconds: seconds));
    } finally {
      _waiting.remove(end);
    }
  }

  Future<bool> _bindAccounts() async {
    try {
      final accepted = await _observe<bool>('watchAccounts', {
        for (final a in historyNetworks) a.symbol: addresses[a]!,
      }, 6);
      return accepted == true && !_closed;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _bound() async {
    if (_closed || _service == null) return false;
    final operation = _binding ??= _bindAccounts();
    final ok = await operation;
    if (!ok && identical(_binding, operation)) _binding = null;
    return ok && !_closed;
  }

  Future<void> _alertCheck() async {
    if (_polling || _closed) return;
    _polling = true;
    try {
      if (await _bound() && !_closed) {
        await _observe<bool>('pollAccounts', null, 28);
      }
    } catch (_) {
      // The native observer independently enforces permission and enrollment.
    } finally {
      _polling = false;
    }
  }

  Future<Object?> historyPage(Asset network, String? cursor) async {
    if (!historyNetworks.contains(network) || !await _bound() || _closed) {
      throw const FormatException();
    }
    final data = await _observe<Object>('history', [
      network.symbol,
      addresses[network]!,
      cursor,
    ], 40);
    if (_closed) throw const FormatException();
    return data;
  }

  // A zero delay requests one start slot. A positive delay reports a
  // provider cooldown to the same queue used for ETH and USDT history.
  Future<void> _ethereumIndexSlot(int seconds) async {
    if (!await _bound() || _closed) throw const FormatException();
    final granted = await _observe<bool>('ethereumIndexSlot', [
      addresses[Asset.eth]!,
      seconds,
    ], 7);
    if (_closed || granted != true) throw const FormatException();
  }

  void online() {
    if (_closed || _service != null) return;
    final client = open();
    _service = client;
    if (Platform.isAndroid && client is NativeRpc) {
      client.bindEthereumIndex(_ethereumIndexSlot);
    }
    if (client is TokenReader) watch.online(client as TokenReader);
    if (client is NativeQueueAware) {
      (client as NativeQueueAware).bindPending(() => pending);
    }
    unawaited(_alertCheck());
    unawaited(refresh());
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(_alertCheck());
      unawaited(refresh());
    });
  }

  Future<void> refresh() async {
    if (_closed || _service == null) return;
    // A slow token provider must not hold up the payment queue or pulls.
    if (watch.connected) unawaited(watch.refresh());
    final networks = addresses.keys.map((a) => a.feeAsset).toSet();
    await Future.wait(networks.map(_refreshNetwork));
  }

  Future<void> _refreshNetwork(Asset network) async {
    if (_dispatching.containsKey(network)) return;
    // Independent IDs, bounded RPC concurrency. No lookup signs or broadcasts.
    final queue = _network(network).toList();
    for (
      int i = 0;
      i < queue.length && ready && !_dispatching.containsKey(network);
      i += 3
    ) {
      await Future.wait(queue.skip(i).take(3).where(_active).map(_lookup));
      if (i == 0 && queue.length > 3) unawaited(_refreshBalances(network));
    }
    await _refreshBalances(network);
  }

  bool _active(_Hold h) => ready && _pending[h.key] == h;

  Future<NativeStatus?> checkStatus(Asset a, {String? id}) {
    final hold = id == null
        ? _pending.values.where((h) => h.asset == a).lastOrNull
        : _pending[(a, id)];
    if (hold == null ||
        !ready ||
        _service == null ||
        _dispatching.containsKey(a.feeAsset)) {
      return Future.value(null);
    }
    return hold.manual ??= _check(hold).whenComplete(() => hold.manual = null);
  }

  Future<NativeStatus?> _check(_Hold hold) async {
    final active = hold.lookup;
    if (active != null) {
      final result = await active;
      if (!ready) return null;
      if (!_active(hold)) return _recent[hold.key] == hold ? result : null;
    }
    if (_dispatching.containsKey(hold.asset.feeAsset)) return null;
    final status = await _lookup(hold);
    unawaited(_refreshBalances(hold.asset.feeAsset));
    return status;
  }

  Future<NativeStatus?> _lookup(_Hold hold) =>
      hold.lookup ??= _readStatus(hold).whenComplete(() => hold.lookup = null);

  Future<NativeStatus?> _readStatus(_Hold hold) async {
    final a = hold.asset;
    try {
      final status = hold.info.token == null
          ? await service.status(a, hold.id, sender: addresses[a])
          : await (service as TokenPayments).tokenStatus(
              hold.info,
              addresses[a]!,
            );
      if (!_active(hold)) return null;
      hold.unavailable = false;
      if (status == NativeStatus.success || status == NativeStatus.failed) {
        return await _commit<NativeStatus?>(() async {
          if (!_active(hold) || _dispatching.containsKey(a.feeAsset))
            return null;
          await _remove(hold, settled: status);
          if (_closed) return null;
          hold.status = status;
          if (a == Asset.eth && hold.info.token == null) {
            unawaited(_rememberSettlement(hold, status));
          }
          // Never expose an old pre-payment balance as final.
          for (final coin in _assetsOn(a.feeAsset)) {
            _reading.remove(coin);
            _expires.remove(coin)?.cancel();
            _balances.remove(coin);
          }
          return status;
        });
      }
      // If a cancellation was approved, continue watching both possible
      // outcomes after lock/restart. Never rebroadcast a payload here.
      if (hold.info.replacementId != null &&
          status == NativeStatus.unknown &&
          !_dispatching.containsKey(a.feeAsset) &&
          service is NativeRpc) {
        final info = hold.info;
        final proof = await (service as NativeRpc).checkConsumed(
          info,
          addresses[a]!,
        );
        if (proof != null && await _release(hold, info, proof))
          return NativeStatus.released;
        if (!_active(hold)) return null;
      }
      if (status != NativeStatus.unknown || hold.status != NativeStatus.pending)
        hold.status = status;
      return status;
    } catch (_) {
      if (!_closed) hold.unavailable = true;
      return null;
    } finally {
      if (!_closed) changed();
    }
  }

  Iterable<Asset> _assetsOn(Asset network) =>
      addresses.keys.where((a) => a.feeAsset == network);

  // A newly indexed payment can be newer than the last balance poll.
  // Reconcile only the two assets sharing the Ethereum activity page.
  Future<void> refreshEthereumBalances() async {
    if (!connected) return;
    await _refreshBalances(Asset.eth);
  }

  Future<void> _refreshBalances(Asset network) async {
    if (_closed || _dispatching.containsKey(network)) return;
    await Future.wait(_assetsOn(network).map(_readBalance));
  }

  Future<void> _readBalance(Asset a) async {
    if (_reading.containsKey(a)) return;
    final request = Object();
    _reading[a] = request;
    try {
      final fresh = await service.balance(a, addresses[a]!);
      if (_reading[a] != request) return;
      if (fresh.isNegative) throw const FormatException();
      _cache(a, fresh);
    } catch (_) {
      if (_reading[a] != request) return;
      // A lost submission reply and a failed read may happen together. Keep
      // a recent verified amount under its cap until its original expiry.
      if (_network(a).isEmpty || !_balances.containsKey(a)) {
        _balances.remove(a);
        _failed.add(a);
      }
    } finally {
      if (_reading[a] == request) {
        _reading.remove(a);
        changed();
      }
    }
  }

  void _cache(Asset a, BigInt value) {
    _balances[a] = value;
    _failed.remove(a);
    _expires.remove(a)?.cancel();
    _expires[a] = Timer(const Duration(seconds: 90), () {
      if (!_closed) {
        _balances.remove(a);
        _failed.add(a);
        changed();
      }
    });
  }

  Future<void> _write(
    Asset a,
    String old,
    String next, {
    bool undoPreflight = false,
  }) async {
    try {
      final stored = await local
          .invokeMethod<bool>('replaceNativeHold', [
            owner,
            a.symbol,
            old,
            next,
            if (undoPreflight) 'undo-preflight',
          ])
          .timeout(const Duration(seconds: 7));
      if (stored != true || _closed) throw const FormatException();
    } catch (_) {
      _ready = false;
      throw const NativeError(
        'Reopen the wallet to check the saved payment record.',
      );
    }
  }

  // Serialize all encrypted changes. In particular, two final receipts
  // arriving together must read the updated bundle for the second removal.
  Future<T> _commit<T>(Future<T> Function() action) {
    final job = _writes.then((_) => action());
    _writes = job.then<void>((_) {}, onError: (Object _) {});
    return job;
  }

  List<_Hold> _rows(Asset a) =>
      _pending.values.where((h) => h.asset == a).toList();

  Future<void> _remove(_Hold h, {NativeStatus? settled}) async {
    final rows = _rows(h.asset);
    final old = rows.map((r) => r.record).join('|');
    final updates = <_Hold, _Hold>{};
    // Solana signatures have no sender sequence. A later transfer can
    // settle first. Carry its debit into all preceding caps atomically.
    if (h.asset == Asset.sol &&
        settled != null &&
        settled != NativeStatus.released &&
        !h.legacy) {
      final success = settled == NativeStatus.success;
      final cost =
          h.info.fee! +
          (!success
              ? BigInt.zero
              : h.info.token == null
              ? h.info.amount!
              : h.info.rent ?? BigInt.zero);
      for (final earlier in rows.takeWhile((r) => r != h)) {
        final fields = earlier.record.split('~').first.split(':');
        final native = earlier.info.token == null;
        final value =
            (native ? earlier.info.cap! : earlier.info.gasCap!) - cost;
        fields[native ? 1 : 2] = value.isNegative ? '0' : value.toString();
        if (success && !native && h.info.token?.id == earlier.info.token!.id) {
          final remaining = earlier.info.cap! - h.info.amount!;
          fields[1] = remaining.isNegative ? '0' : remaining.toString();
        }
        updates[earlier] = _Hold(
          h.asset,
          fields.join(':') +
              (earlier.record.contains('~')
                  ? earlier.record.substring(earlier.record.indexOf('~'))
                  : ''),
          to: earlier.info.to,
        );
      }
    }
    final next = rows
        .where((r) => r != h)
        .map((r) => (updates[r] ?? r).record)
        .join('|');
    await _write(h.asset, old, next);
    if (_closed) return;
    for (final row in updates.entries) {
      row.key.info = row.value.info;
      row.key.record = row.value.record;
    }
    _pending.remove(h.key);
    if (h.info.token != null)
      watch.queueChanged(settled: settled == null ? null : h.info.token!.id);
  }

  Future<void> reserve(NativePlan plan, String id) async {
    final a = plan.asset;
    final network = a.feeAsset;
    if (!ready || _service == null || _dispatching.containsKey(network)) {
      throw const NativeError('Reopen the wallet to check payment records.');
    }
    _dispatching[network] = (a, id);
    for (final coin in _assetsOn(network)) {
      _reading.remove(coin);
    }
    try {
      await _commit(() async {
        if (!ready || _service == null)
          throw const NativeError('Wallet offline.');
        if (_network(a).any((h) => h.info.replacementId != null)) {
          throw const NativeError(
            'A cancellation is pending. Check the original payment in Activity.',
          );
        }
        if (legacy(a))
          throw const NativeError(
            'An earlier payment needs a network check in Activity before approval.',
          );
        if (_rows(a).length >= 64)
          throw const NativeError(
            'This account has reached its pending payment limit. Check Activity.',
          );
        if (_recent.values.any(
              (h) => h.asset.feeAsset == network && h.id == id,
            ) ||
            (plan.nonce != null &&
                _network(a).any((h) => h.info.nonce == plan.nonce))) {
          throw const NativeError(
            'This payment overlaps an earlier transfer. Check Activity before reviewing again.',
          );
        }
        final t = plan.token;
        final separate = t != null || a != network;
        final rent = plan.rent ?? BigInt.zero;
        var before = t == null
            ? _limited(a, plan.balanceBefore ?? _balances[a])
            : plan.balanceBefore;
        if (t != null) {
          if (t.network != a ||
              a != network ||
              rent.isNegative ||
              !watch.tokens.any((w) => w.id == t.id && w.symbol == t.symbol) ||
              plan.trustSet && (a != Asset.xrp || plan.to != t.address)) {
            throw const NativeError(
              'Check the selected token and review again.',
            );
          }
          for (final row in _network(
            a,
          ).where((h) => h.info.token?.id == t.id)) {
            if (row.info.token!.decimals != t.decimals ||
                plan.trustSet ||
                row.info.trustSet)
              throw const NativeError(
                'Check the earlier transaction in Activity.',
              );
            final cap = row.info.cap!;
            if (before != null && before > cap) before = cap;
          }
        }
        final gas = _limited(
          network,
          plan.feeBalanceBefore ?? _balances[network],
        );
        final debit = plan.trustSet
            ? BigInt.zero
            : plan.amount + (!separate ? plan.fee : BigInt.zero);
        if (addresses[a] != plan.from ||
            plan.amount <= BigInt.zero ||
            plan.fee <= BigInt.zero ||
            before == null ||
            before < debit ||
            (separate && (gas == null || gas < plan.fee + rent)) ||
            (a == Asset.sol) != (plan.nonce == null)) {
          throw const NativeError('Check the balance and review again.');
        }
        final core = [
          id,
          plan.trustSet ? '-' : before - debit,
          !separate ? '-' : gas! - plan.fee - rent,
          plan.nonce ?? '-',
          plan.amount,
          plan.fee,
          DateTime.now().millisecondsSinceEpoch ~/ 1000,
          if (t != null) ...[
            plan.trustSet ? 'L' : 'T',
            t.address,
            base64Encode(ascii.encode(t.currency)),
            t.symbol,
            t.decimals,
            plan.to,
            plan.tag ?? '-',
            rent,
          ],
        ].join(':');
        final record =
            core +
            switch (a) {
              Asset.sol
                  when plan.lastValidHeight != null && plan.blockhash != null =>
                '~S:${plan.lastValidHeight}:${plan.blockhash}',
              Asset.xrp when plan.lastLedger != null => '~X:${plan.lastLedger}',
              _ => '',
            };
        final hold = _Hold(a, record, to: plan.to, tag: plan.tag);
        final old = _rows(a).map((h) => h.record).join('|');
        await _write(a, old, old.isEmpty ? record : '$old|$record');
        if (_closed) throw const NativeError('Wallet offline.');
        if (t == null && !held(a) && (a != network || _network(a).isEmpty))
          _cache(a, before);
        if (separate && _network(network).isEmpty) _cache(network, gas!);
        _pending[hold.key] = hold;
        _recent[hold.key] = hold;
        if (t != null) watch.queueChanged();
        changed();
      });
    } catch (_) {
      _dispatching.remove(network);
      rethrow;
    }
  }

  /// Remove only this exact, provably unsent attempt. Losing a reply is
  /// never permission to remove the reservation or send a replacement.
  Future<void> abandon(Asset a, String id) => _commit(() async {
    final h = _pending[(a, id)];
    if (!ready ||
        h == null ||
        h.status != NativeStatus.unknown ||
        _dispatching[a.feeAsset] != h.key)
      return;
    await _remove(h);
    if (_closed) return;
    _recent.remove(h.key);
    changed();
  });

  void submitted(Asset a, String id) {
    if (_closed) return;
    _pending[(a, id)]?.status = NativeStatus.pending;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    watch.dispose();
    tokenLog.dispose();
    for (final log in _history.values) {
      log.clear();
    }
    _history.clear();
    _saved.clear();
    _dirty = false;
    activity.dispose();
    activityFilter = null;
    activityOffset = 0;
    activityDays = 30;
    _timer?.cancel();
    for (final timer in _expires.values) {
      timer.cancel();
    }
    _service?.close();
    _service = null;
    _balances.clear();
    _pending.clear();
    _recent.clear();
    _binding = null;
    for (final wait in _waiting) {
      wait.complete();
    }
    _waiting.clear();
    _reading.clear();
    _dispatching.clear();
    _failed.clear();
    _expires.clear();
  }
}
