part of 'main.dart';

extension _ReturnBitcoin on _Home {
  Future<void> _loadBitcoinReturns(String address, int visit) async {
    try {
      final map = await _Home.local
          .invokeMapMethod<String, String>('readBitcoinReturns', address)
          .timeout(const Duration(seconds: 6));
      guard(visit);
      if (map == null ||
          map.entries.any(
            (e) =>
                !outbox.items.containsKey(e.key) ||
                !RegExp(
                  r'^[a-f0-9]{64}:([1-9][0-9]{0,2}|1000)$',
                ).hasMatch(e.value),
          ))
        throw const FormatException();
      _bitcoinReturns
        ..clear()
        ..addAll(map);
    } catch (_) {
      if (valid(visit)) {
        fundKey = null;
        _returnsReadable = false;
      }
    }
  }

  Future<BitcoinReturnQuote> _reviewBitcoinReturn(
    String original,
    bool Function() visible,
  ) async {
    final address = owner, row = outbox.items[original];
    final session = networks;
    if (busy ||
        refreshing ||
        !onlineAllowed ||
        !visible() ||
        hidden ||
        page != View.activity ||
        address == null ||
        row?.recipient == null ||
        outboxStale ||
        !_returnsReadable ||
        indexing.contains(original)) {
      throw const NativeError(
        'Wait for a fresh wallet check, then review the original again.',
      );
    }
    final previous = _bitcoinReturns[original];
    final journal = outbox;
    final client = widget.connect();
    bool current() =>
        mounted &&
        owner == address &&
        networks == session &&
        onlineAllowed &&
        visible() &&
        !outboxStale &&
        !busy &&
        !hidden &&
        page == View.activity &&
        outbox.raw == journal.raw;
    try {
      final history = await client.sync(address);
      if (!current() || history.address.text != address)
        throw const FormatException();
      final rate = previous == null
          ? (await client.fees()).standard
          : int.parse(previous.split(':').last);
      if (!current()) throw const FormatException();
      final plan = journal.returnPlan(history, original, rate);
      if (previous != null && previous != '${plan.txid}:$rate')
        throw const FormatException();
      return BitcoinReturnQuote(original, rate, plan, journal.raw);
    } on FormatException {
      throw const NativeError(
        'A return requires complete history, all original inputs confirmed and still unspent, and a safe network fee. Keep checking the original.',
      );
    } finally {
      client.close();
    }
  }

  Future<void> _submitBitcoinReturn(
    BitcoinReturnQuote quote,
    bool Function() visible,
  ) async {
    final address = owner, visit = epoch;
    final p = quote.plan, id = quote.original;
    final record = '${p.txid}:${quote.marketRate}';
    void fresh() {
      if (!valid(visit) ||
          !onlineAllowed ||
          !visible() ||
          hidden ||
          page != View.activity ||
          outboxStale ||
          !_returnsReadable ||
          outbox.raw != quote.journal ||
          quote.age.elapsed >= const Duration(seconds: 90) ||
          p.source != address ||
          p.recipient != address ||
          (_bitcoinReturns[id] != null && _bitcoinReturns[id] != record)) {
        throw const NativeError(
          'Return review expired or changed. Check the original again.',
        );
      }
    }

    if (busy || refreshing || auth != null || address == null)
      throw const NativeError('Wait for wallet checks to finish.');
    fresh();
    touch();
    final client = link = widget.connect();
    _mutate(() {
      busy = true;
      _cancelling = true;
    });
    Uint8List? bytes;
    var dispatch = false;
    try {
      bytes = await unlock('returnBTC', visit);
      fresh();
      final wire = await signBitcoinReturn(bytes, p, p.binding);
      fresh();
      final h = await client.sync(address);
      fresh();
      if (h.address.text != address ||
          outbox.returnPlan(h, id, quote.marketRate).binding != p.binding)
        throw const NativeError(
          'The payment changed. Check the original again.',
        );
      final age = Stopwatch()..start();
      await client.broadcast(
        wire,
        p.txid,
        beforeWrite: () async {
          fresh();
          if (dispatch) throw const FormatException();
          try {
            final ok = await _Home.local
                .invokeMethod<bool>('markBitcoinReturn', [
                  address,
                  quote.journal,
                  id,
                  record,
                ])
                .timeout(const Duration(seconds: 6));
            if (ok != true) throw const FormatException();
          } catch (_) {
            if (valid(visit)) {
              fundKey = null;
              _returnsReadable = false;
            }
            throw const NativeError(
              'Return record could not be verified. Reopen the wallet before retrying.',
            );
          }
          if (valid(visit))
            _mutate(() {
              fundKey = null;
              _bitcoinReturns[id] = record;
            });
          fresh();
          if (age.elapsed >= const Duration(seconds: 18))
            throw const NativeError(
              'Input check expired. Review the same return again.',
            );
          dispatch = true;
        },
      );
      if (!dispatch) throw const FormatException();
    } on NativeError {
      rethrow;
    } catch (_) {
      throw NativeError(
        dispatch
            ? 'Return status uncertain. Check both transactions before any retry.'
            : 'Return stopped before submission. The original is still reserved.',
      );
    } finally {
      bytes?.fillRange(0, bytes.length, 0);
      client.close();
      if (valid(visit)) {
        _mutate(() {
          busy = false;
          _cancelling = false;
          link = null;
        });
        touch();
        if (dispatch)
          unawaited(sync(keepNotice: true));
        else
          refreshIfDue();
      }
    }
  }
}
