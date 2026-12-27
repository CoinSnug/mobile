import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'dart:typed_data';

import 'bitcoin_activity.dart';
import 'explorer_json.dart';
import 'bitcoin_address.dart';
import 'bitcoin_probe.dart';
import 'service_limits.dart';

/// One read-only lookup at a time. Nothing is cached.
/// A closed reader must be replaced before another lookup can be made.
class BitcoinReader {
  _Lookup? _active;
  bool _closed = false;

  Future<AddressHistory> read(
    BitcoinAddress address, {
    AddressHistory? previous,
  }) => _read(address, previous, all: false);

  // A display hint only. A changed head must go through readAll before it
  // affects any state, and an unchanged one cannot renew a spending check.
  Future<bool> activityChanged(AddressHistory previous) async {
    final head = await read(previous.address);
    if (previous.cursor != null ||
        previous.pendingTruncated ||
        head.confirmedCount != previous.confirmedCount ||
        head.pendingCount != previous.pendingCount ||
        head.balance != previous.balance ||
        head.pendingDelta != previous.pendingDelta ||
        head.tip.height < previous.tip.height ||
        head.tip.height == previous.tip.height &&
            head.tip.hash != previous.tip.hash)
      return true;
    final known = {for (final row in previous.entries) row.txid: row};
    for (final m in head.entries) {
      final old = known[m.txid];
      if (old == null ||
          old.height != m.height ||
          old.blockHash != m.blockHash ||
          old.timestamp != m.timestamp ||
          old.fee != m.fee ||
          old.received != m.received ||
          old.spent != m.spent ||
          old.coinbase != m.coinbase)
        return true;
    }
    return false;
  }

  /// One pair of persistent connections across confirmed pages. Never use
  /// display history or another lookup's pages to authorize a payment.
  Future<AddressHistory> readAll(BitcoinAddress address) =>
      _read(address, null, all: true);

  Future<AddressHistory> _read(
    BitcoinAddress address,
    AddressHistory? previous, {
    required bool all,
  }) async {
    if (_closed || _active != null) throw ProbeFailure.offline;
    final lookup = _active = _Lookup();
    try {
      final result = await lookup.run(address, previous, all);
      if (_closed) throw ProbeFailure.offline;
      return result;
    } finally {
      _active = null;
    }
  }

  void close() {
    _closed = true;
    _active?.cancel();
  }
}

class _Lookup {
  static const _hosts = ['blockstream.info', 'mempool.space'];
  static final _hex = RegExp(r'^[0-9a-f]{64}$');
  final _chain = BitcoinProbe();
  final _cancel = Completer<AddressHistory>();
  HttpClient? _client;
  // Bound cumulative traffic for this observation in addition to the
  // existing per-provider, per-response and JSON complexity bounds.
  int _remainingBytes = 64 * 1024 * 1024;
  bool _stopped = false;

  void _check() {
    if (_stopped) throw ProbeFailure.offline;
  }

  void _stop() {
    if (_stopped) return;
    _stopped = true;
    _chain.close();
    _client?.close(force: true);
  }

  void cancel() {
    if (_stopped) return;
    _stop();
    _cancel.completeError(ProbeFailure.offline);
  }

  Future<AddressHistory> run(
    BitcoinAddress address,
    AddressHistory? previous,
    bool all,
  ) async {
    try {
      return await Future.any([
        _load(address, previous, all),
        _cancel.future,
      ]).timeout(Duration(seconds: all ? 75 : 50));
    } on ProbeFailure {
      rethrow;
    } on TimeoutException {
      throw ProbeFailure.timeout;
    } catch (_) {
      // URL, response and platform exception text must never enter the UI.
      throw ProbeFailure.offline;
    } finally {
      _stop();
    }
  }

  Future<AddressHistory> _load(
    BitcoinAddress address,
    AddressHistory? previous,
    bool all,
  ) async {
    final cursor = previous?.cursor;
    if (previous != null &&
        (previous.address.text != address.text ||
            cursor == null ||
            !_hex.hasMatch(cursor) ||
            cursor == '0' * 64 ||
            !previous.entries.any(
              (tx) => tx.height != null && tx.txid == cursor,
            ))) {
      throw ProbeFailure.invalid;
    }

    // Never request an address until BOTH services have identified mainnet
    // and returned the same block. Old pages must use that same snapshot.
    final tip = await _chain.check();
    _check();
    if (previous != null &&
        (tip.height != previous.tip.height || tip.hash != previous.tip.hash)) {
      throw ProbeFailure.disagreement;
    }

    _client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 5)
      ..userAgent = null;
    final base = 'address/${address.text}';
    Future<List<Object?>> summaries() => _both((host) async {
      final data = await explorerJson(await _get(host, base, 8192));
      if (data is! Map || data['address'] != address.text) {
        throw ProbeFailure.invalid;
      }
      return data;
    });

    var multiple = false;
    Future<List<Object?>> pages(String? first, String? second) {
      if (first != null) multiple = true;
      return _both((host) async {
        // The same block may have a different order on each explorer.
        // Return each cursor only to the service that supplied it.
        final after = host == _hosts.first ? first : second;
        final path = after == null ? '$base/txs' : '$base/txs/chain/$after';
        final data = await explorerJson(
          await _get(host, path, 4 * 1024 * 1024),
        );
        if (data is! List || data.length > (after == null ? 100 : 50)) {
          throw ProbeFailure.invalid;
        }
        return data;
      });
    }

    final stats = await summaries();
    final AddressHistory result;
    if (all) {
      // The collector checks both summaries before invoking pages(). A
      // request failure or unmatched transaction discards the entire scan.
      result = await AddressHistory.collect(
        address: address,
        tip: tip,
        firstStats: stats.first,
        secondStats: stats.last,
        request: pages,
      );
      if (multiple) {
        final end = await summaries();
        final anchor = await _chain.check();
        _check();
        result.verifySnapshot(anchor, end.first, end.last);
        return result;
      }
    } else {
      AddressHistory.validateStats(
        address: address,
        firstStats: stats.first,
        secondStats: stats.last,
        previous: previous,
      );
      final pair = await pages(cursor, cursor);
      result = AddressHistory.reconcile(
        address: address,
        tip: tip,
        firstStats: stats.first,
        secondStats: stats.last,
        firstPage: pair.first,
        secondPage: pair.last,
        previous: previous,
      );
    }

    // A reorganisation can occur during the address requests. Neither a
    // partial result nor a result anchored to a replaced block may escape.
    await _both((host) async {
      final bytes = await _get(
        host,
        'block-height/${tip.height}',
        66,
        plain: true,
      );
      if (bytes.any((b) => b > 127)) throw ProbeFailure.invalid;
      final text = ascii.decode(bytes).replaceFirst(RegExp(r'\r?\n$'), '');
      if (!_hex.hasMatch(text)) throw ProbeFailure.invalid;
      if (text != tip.hash) throw ProbeFailure.disagreement;
    });
    return result;
  }

  Future<List<T>> _both<T>(Future<T> Function(String) request) async {
    _check();
    final values = await Future.wait(_hosts.map(request), eagerError: true);
    _check();
    return values;
  }

  Future<Uint8List> _get(
    String host,
    String path,
    int limit, {
    bool plain = false,
  }) async {
    _check();
    if (ServiceLimits.remaining(ServiceGroup.bitcoin) > Duration.zero) {
      throw ProbeFailure.limited;
    }
    final request = await _client!
        .getUrl(Uri.https(host, '/api/$path'))
        .timeout(const Duration(seconds: 5));
    _check();
    request.followRedirects = false;
    request.headers
      ..set(HttpHeaders.acceptHeader, plain ? 'text/plain' : 'application/json')
      ..set(HttpHeaders.acceptEncodingHeader, 'identity')
      ..set(HttpHeaders.cacheControlHeader, 'no-cache');
    final response = await request.close();
    _check();
    final bytes = await explorerBytes(
      response,
      limit.clamp(0, _remainingBytes),
      _check,
      ServiceGroup.bitcoin,
    );
    _remainingBytes -= bytes.length;
    if (_remainingBytes < 0) throw ProbeFailure.invalid;
    return bytes;
  }
}
