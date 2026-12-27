import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'assets.dart';
import 'native_rpc.dart' show TokenReader, TokenReading, WatchedToken;

const _locked = NativeError('Unlock your wallet and try again.');
const _notReady = NativeError(
  'Reload your saved tokens before editing the list.',
);
const _offline = NativeError('Connect to the network to check this token.');
const _unavailable = NativeError('Could not check this token. Try again.');

/// Metadata belongs to one unlocked wallet. Amounts live only in this session.
/// The reader and its lifetime belong to NativeSession.
final class TokenSession extends ChangeNotifier {
  TokenSession(this.owner, this.addresses, this.local);
  final String owner;
  final Map<Asset, String> addresses;
  final MethodChannel local;

  static const _limit = 32;
  TokenReader? _reader;
  bool _closed = false, _ready = false, _saving = false;
  Future<void>? _loading;
  List<WatchedToken> _tokens = const [];
  final _amounts = <String, TokenReading>{};
  final _failed = <String>{};

  bool get ready => _ready;
  bool get loading => _loading != null;
  bool get saving => _saving;
  bool get connected => _reader != null;
  List<WatchedToken> get tokens => _tokens;

  List<NativeReservation> Function() pending = () => const [];
  int pendingCount(WatchedToken token) =>
      pending().where((p) => p.token?.id == token.id && !p.trustSet).length;
  bool settingLimit(WatchedToken token) =>
      pending().any((p) => p.token?.id == token.id && p.trustSet);
  TokenSpec? spec(WatchedToken token) {
    final scale = token.network == Asset.xrp
        ? 96
        : _amounts[token.id]?.decimals;
    if (!_contains(token.id) || scale == null) return null;
    return TokenSpec(
      network: token.network,
      address: token.address,
      currency: token.currency,
      symbol: token.symbol,
      decimals: scale,
    );
  }

  /// Mined history is reconstructed from the observed balance. The dashboard
  /// and current portfolio point separately honour outstanding spend caps.
  BigInt? observedUnits(WatchedToken token) {
    if (!connected || !ready || failed(token)) return null;
    final type = spec(token);
    final raw = _amounts[token.id]?.amount;
    if (type == null || raw == null) return null;
    if (raw == '0') return BigInt.zero;
    try {
      if (raw.startsWith('-')) {
        return token.network == Asset.xrp
            ? -type.parseAmount(raw.substring(1))
            : null;
      }
      return type.parseAmount(raw);
    } on FormatException {
      return null;
    }
  }

  TokenReading? reading(WatchedToken token) {
    final raw = _amounts[token.id];
    if (raw == null || raw.amount == '0' || raw.amount.startsWith('-'))
      return raw;
    final holds = pending().where(
      (r) => r.token?.id == token.id && !r.trustSet,
    );
    if (holds.isEmpty) return raw;
    final type = spec(token);
    if (type == null) return null;
    try {
      var units = type.parseAmount(raw.amount);
      for (final h in holds) {
        if (h.token!.decimals != type.decimals || h.cap == null) return null;
        if (units > h.cap!) units = h.cap!;
      }
      return TokenReading(
        amount: type.format(units, unit: false),
        decimals: raw.decimals,
        trustLimit: raw.trustLimit,
        canReceive: raw.canReceive,
        receiveIssue: raw.receiveIssue,
      );
    } on FormatException {
      return null;
    }
  }

  void queueChanged({String? settled}) {
    if (_closed) return;
    if (settled != null) {
      _forget(settled);
      final token = _tokens.where((t) => t.id == settled).firstOrNull;
      if (token != null) unawaited(refreshOne(token));
    }
    notifyListeners();
  }

  bool failed(WatchedToken token) => _failed.contains(token.id);
  bool checking(WatchedToken token) => _reads.containsKey(token.id);
  bool _contains(String id) => _tokens.any((token) => token.id == id);

  // There is at most one metadata operation. Release its timeout on lock,
  // even when the channel has not returned a response.
  Completer<Object?>? _waiting;
  Future<Object?> _invoke(String method, Object arguments) async {
    if (_closed) throw _locked;
    final cancel = _waiting = Completer<Object?>();
    try {
      return await Future.any([
        local.invokeMethod<Object>(method, arguments),
        cancel.future,
      ]).timeout(const Duration(seconds: 6));
    } finally {
      _waiting = null;
    }
  }

  Future<List<WatchedToken>> _readStored() async {
    final rows = await _invoke('readTokens', owner);
    if (rows is! List || rows.length > _limit) throw const FormatException();
    final tokens = <WatchedToken>[];
    final seen = <String>{};
    for (final row in rows) {
      if (row is! Map || row.length != 4) throw const FormatException();
      final token = WatchedToken.fromMap(row);
      // Do not normalize or discard unknown fields from a CAS predecessor.
      if (!mapEquals<Object?, Object?>(row, token.toMap()) ||
          !seen.add(token.id)) {
        throw const FormatException();
      }
      tokens.add(token);
    }
    return List.unmodifiable(tokens);
  }

  Future<void> load() {
    if (_closed || ready || saving) return Future.value();
    final current = _loading;
    if (current != null) return current;
    final result = _loading = Future<void>.microtask(_restore);
    notifyListeners();
    return result;
  }

  Future<void> _restore() async {
    try {
      final saved = await _readStored();
      if (_closed) return;
      _tokens = saved;
      _ready = true;
    } catch (_) {
      // An unavailable or corrupt list must never be treated as an empty one.
      _ready = false;
    } finally {
      _loading = null;
      if (!_closed) notifyListeners();
    }
    if (ready && connected) unawaited(refresh());
  }

  void online(TokenReader reader) {
    if (_closed || connected) return;
    _reader = reader;
    notifyListeners();
    if (ready) unawaited(refresh());
  }

  Future<void> refresh() async {
    if (!connected) return;
    if (!ready) {
      await load();
      // A successful load has already started a refresh.
      await Future.wait(_reads.values.map((r) => r.done.future));
      return;
    }
    await Future.wait(tokens.map(refreshOne));
  }

  Future<void> refreshOne(WatchedToken token) async {
    if (!connected || !ready || !_contains(token.id)) return;
    try {
      await check(token);
    } on NativeError {
      // Each result, including a failed read, updates its own row.
    }
  }

  // Manual previews and background refreshes share both requests and slots.
  // A removed request keeps its slot until the underlying RPC actually ends.
  final _reads = <String, _TokenRead>{};
  final _queue = Queue<_TokenRead>();
  int _active = 0;

  Future<TokenReading> check(WatchedToken token) async {
    if (_closed) throw _locked;
    if (!ready) throw _notReady;
    if (!connected) throw _offline;
    var request = _reads[token.id];
    if (request == null) {
      request = _reads[token.id] = _TokenRead(token);
      // An interactive add should not wait behind the whole dashboard.
      if (_contains(token.id)) {
        _queue.add(request);
      } else {
        _queue.addFirst(request);
      }
      notifyListeners();
      _pump();
    }
    final value = await request.done.future;
    if (_closed) throw _locked;
    if (!ready) throw _notReady;
    if (value == null) throw request.error;
    return value;
  }

  void _pump() {
    while (connected && _active < 3 && _queue.isNotEmpty) {
      final next = _queue.removeFirst();
      _active++;
      unawaited(_read(next));
    }
  }

  String _account(WatchedToken token) {
    final account = addresses[token.network];
    if (account == null || account.isEmpty) {
      throw const NativeError('The account for this network is unavailable.');
    }
    return account;
  }

  Future<void> _read(_TokenRead request) async {
    final token = request.token;
    final id = token.id;
    TokenReading? value;
    try {
      value = await _reader!.readToken(token, _account(token));
    } on NativeError catch (e) {
      request.error = e;
    } catch (_) {
      request.error = _unavailable;
    } finally {
      _active--;
      // A later addition can have exactly the same contract and symbol.
      if (identical(_reads[id], request)) {
        _reads.remove(id);
        if (_contains(id)) {
          if (value == null) {
            _failed.add(id);
          } else {
            _amounts[id] = value;
            _failed.remove(id);
          }
        }
        request.done.complete(value);
        notifyListeners();
      }
      _pump();
    }
  }

  void _forget(String id) {
    final request = _reads.remove(id);
    if (request != null) {
      _queue.remove(request);
      request.done.complete(null);
    }
    _amounts.remove(id);
    _failed.remove(id);
  }

  void _clear() {
    _ready = false;
    _tokens = const [];
    for (final request in _reads.values) {
      request.done.complete(null);
    }
    _queue.clear();
    _reads.clear();
    _amounts.clear();
    _failed.clear();
  }

  void _editable() {
    if (_closed) throw _locked;
    if (!ready) throw _notReady;
    if (saving) throw const NativeError('Wait for the token update to finish.');
  }

  Future<void> add(WatchedToken token, TokenReading reading) async {
    _editable();
    if (!connected) throw _offline;
    _account(token);
    if (_contains(token.id)) {
      throw const NativeError('This token is already in your list.');
    }
    if (tokens.length >= _limit) {
      throw const NativeError(
        'Remove a token before adding another. The limit is 32.',
      );
    }
    await _save([...tokens, token], added: reading);
  }

  Future<void> remove(WatchedToken token) async {
    _editable();
    if (!_contains(token.id)) {
      throw const NativeError('This token is no longer in your list.');
    }
    if (pending().any((h) => h.token?.id == token.id))
      throw const NativeError(
        'Wait for this token’s pending transaction to settle before removing it.',
      );
    await _save(tokens.where((t) => t.id != token.id).toList());
  }

  Future<void> _save(List<WatchedToken> next, {TokenReading? added}) async {
    _saving = true;
    notifyListeners();
    final proposed = [for (final token in next) token.toMap()];
    try {
      var confirmed = false;
      try {
        confirmed =
            await _invoke('writeTokens', {
              'owner': owner,
              'before': [for (final token in tokens) token.toMap()],
              'tokens': proposed,
            }) ==
            true;
      } catch (_) {
        // A lost reply can still mean the atomic write succeeded.
      }
      if (_closed) throw _locked;
      if (!confirmed) {
        List<WatchedToken> actual;
        try {
          actual = await _readStored();
        } catch (_) {
          if (_closed) throw _locked;
          _clear();
          throw const NativeError(
            'Could not verify the update. Reload your saved tokens.',
          );
        }
        if (_closed) throw _locked;
        if (actual.length != next.length ||
            actual.asMap().entries.any(
              (e) => !mapEquals(e.value.toMap(), proposed[e.key]),
            )) {
          // Never retry a write against a different predecessor.
          _replace(actual);
          if (connected) unawaited(refresh());
          throw const NativeError(
            'The update was not saved. Check your token list and try again.',
          );
        }
      }
      _replace(next);
      if (added != null) _amounts[next.last.id] = added;
    } finally {
      _saving = false;
      if (!_closed) notifyListeners();
    }
  }

  void _replace(List<WatchedToken> next) {
    final before = {for (final t in tokens) t.id};
    final after = {for (final t in next) t.id};
    for (final id in {
      ...before.difference(after),
      ...after.difference(before),
    }) {
      _forget(id);
    }
    _tokens = List.unmodifiable(next);
  }

  @override
  void dispose() {
    if (_closed) return;
    _closed = true;
    _reader = null;
    _loading = null;
    _saving = false;
    _waiting?.complete(null);
    _clear();
    super.dispose();
  }
}

final class _TokenRead {
  _TokenRead(this.token);
  final WatchedToken token;
  final done = Completer<TokenReading?>();
  NativeError error = _unavailable;
}
