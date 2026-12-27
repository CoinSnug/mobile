part of 'native_session.dart';

const _noProof = NativeError(
  'Couldn’t verify recovery. The funds stay reserved. Check again later.',
);
const _staleReview = NativeError(
  'The transaction or fee changed. Check recovery again.',
);

extension Recovery on NativeSession {
  HoldRelease? releaseFor(Asset a, String id) =>
      _service == null ? null : _recent[(a, id)]?.release;

  // Only verified expiry or a finalized, consumed nonce can reach this
  // path. A failed check, clock, missing hash or user tap cannot clear it.
  Future<bool> _release(_Hold h, NativeReservation info, HoldRelease proof) =>
      _commit(() async {
        final network = h.asset.feeAsset;
        if (!_active(h) ||
            !identical(info, h.info) ||
            _dispatching.containsKey(network))
          return false;
        await _remove(h, settled: NativeStatus.released);
        if (_closed) return false;
        h.status = NativeStatus.released;
        h.release = proof;
        h.unavailable = false;
        for (final coin in _assetsOn(network)) {
          _reading.remove(coin);
          _expires.remove(coin)?.cancel();
          _balances.remove(coin);
        }
        changed();
        return true;
      });

  /// Read-only with respect to the network. A quote never signs anything.
  Future<CancellationQuote?> reviewRecovery(NativeReservation info) async {
    final rpc = service;
    final h = _pending[(info.asset, info.id)];
    final network = info.asset.feeAsset;
    if (rpc is! NativeRpc ||
        h == null ||
        !_active(h) ||
        !identical(h.info, info) ||
        _dispatching.containsKey(network))
      throw _noProof;
    if (h.legacy ||
        info.asset == Asset.sol && info.lastValidHeight == null ||
        info.asset == Asset.xrp && info.lastLedger == null) {
      throw const NativeError(
        'This older record lacks the network details needed to release it safely. Keep checking its status.',
      );
    }
    final sender = addresses[info.asset]!;
    bool valid() =>
        _active(h) &&
        identical(info, h.info) &&
        !_dispatching.containsKey(network);
    final status = await checkStatus(info.asset, id: info.id);
    if (!valid()) {
      if (_recent[h.key] == h && !_pending.containsKey(h.key)) return null;
      throw _staleReview;
    }
    if (status == null) throw _noProof;
    if (network.evm) {
      final proof = await rpc.checkConsumed(info, sender);
      if (!valid()) throw _staleReview;
      if (proof == null) {
        final quote = await rpc.cancellationQuote(info, sender);
        if (!valid()) throw _staleReview;
        return quote;
      }
      if (!await _release(h, info, proof)) throw _staleReview;
    } else {
      if (status != NativeStatus.unknown ||
          !await rpc.verifyExpiry(info, sender))
        throw _noProof;
      if (!valid() || !await _release(h, info, HoldRelease.expired))
        throw _staleReview;
    }
    await _refreshBalances(network);
    return null;
  }

  /// A single nonce and its exact replacement stay attached to one durable
  /// record. There is never a window where both reservations are absent.
  Future<void> requestCancellation(
    CancellationQuote quote,
    Future<Uint8List> Function() approve,
    bool Function() active,
  ) async {
    final rpc = service;
    final info = quote.hold, network = quote.network;
    final h = _pending[(info.asset, info.id)];
    if (rpc is! NativeRpc ||
        h == null ||
        !network.evm ||
        addresses[info.asset] != quote.from ||
        !identical(h.info, info) ||
        _dispatching.containsKey(network) ||
        !_active(h) ||
        !active() ||
        quote.expired)
      throw _staleReview;
    _dispatching[network] = h.key;
    Uint8List? entropy;
    NativeReservation current = info;
    final initial = h.record;
    var durable = false, handedOff = false;
    void guard() {
      if (!_active(h) ||
          !identical(h.info, current) ||
          _dispatching[network] != h.key ||
          !active() ||
          quote.expired)
        throw _staleReview;
    }

    try {
      guard();
      entropy = await approve();
      guard();
      final wire = await signCancellation(entropy, quote);
      guard();
      final fresh = await rpc.cancellationQuote(info, quote.from);
      guard();
      if (wire.asset != network ||
          fresh.gasPrice > quote.gasPrice ||
          fresh.seen != quote.seen ||
          wire.id == info.id ||
          quote.gasPrice <= (info.replacementPrice ?? BigInt.zero))
        throw _staleReview;
      await _commit(() async {
        guard();
        final rows = _rows(info.asset);
        final old = rows.map((r) => r.record).join('|');
        final value =
            '${h.record.split('~').first}~R:${wire.id}:${quote.gasPrice}';
        final revised = _Hold(info.asset, value, to: info.to, tag: info.tag);
        final next = rows.map((r) => r == h ? value : r.record).join('|');
        await _write(info.asset, old, next);
        if (_closed) throw _staleReview;
        h.record = value;
        current = h.info = revised.info;
        durable = true;
        changed();
      });
      guard();
      try {
        handedOff = true;
        await rpc.broadcast(network, wire);
      } on NativeNotSubmitted {
        handedOff = false;
        throw const NativeError(
          'Cancellation did not start. Check recovery again. The original is still reserved.',
        );
      } catch (_) {
        throw const NativeError(
          'Cancellation status is uncertain. Check the original and cancellation IDs before taking any further action.',
        );
      }
    } finally {
      entropy?.fillRange(0, entropy.length, 0);
      try {
        if (durable && !handedOff && !_closed) {
          // Only a proven pre-body failure can restore the prior tracking
          // fields. The original reservation is never removed by this call.
          await _commit(() async {
            if (!_active(h) ||
                !identical(current, h.info) ||
                _dispatching[network] != h.key)
              return;
            final rows = _rows(info.asset);
            final old = rows.map((r) => r.record).join('|');
            final next = rows.map((r) => r == h ? initial : r.record).join('|');
            await _write(info.asset, old, next, undoPreflight: true);
            if (_closed) return;
            h.record = initial;
            h.info = info;
            changed();
          });
        }
      } finally {
        if (_dispatching[network] == h.key) _dispatching.remove(network);
        if (!_closed) unawaited(_refreshNetwork(network));
      }
    }
  }
}
