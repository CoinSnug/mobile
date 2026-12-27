import 'dart:convert';
import 'dart:math' show Random;

import 'bitcoin_activity.dart';
import 'bitcoin_address.dart';
import 'wallet.dart';

// Inside the encrypted wallet record, new rows also keep the canonical
// recipient until reconciliation. No signed bytes or signing keys are saved.
// Seven- and eight-field rows from earlier builds stay byte-for-byte readable.
final class PendingSend {
  final String id;
  final int? rate;
  final String? recipient;
  // Device-clock time of the first local attempt. This is presentation data,
  // never evidence of a broadcast, a confirmation or permission to spend.
  final int? _firstAttemptMs;
  DateTime? get firstAttemptAt {
    final ms = _firstAttemptMs;
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  final Map<String, int> inputs;
  final int total, fee, change;
  final bool accepted;
  bool get legacy => inputs.isEmpty;
  PendingSend._(
    this.id,
    this.rate,
    Map<String, int> points,
    this.total,
    this.fee,
    this.change,
    this.accepted, [
    this.recipient,
    this._firstAttemptMs,
  ]) : inputs = Map.unmodifiable(points);

  factory PendingSend.plan(Plan p, {DateTime? firstAttemptAt}) => PendingSend._(
    p.txid,
    p.rate,
    {for (final c in p.coins) '${c.txid}:${c.vout}': c.sats},
    p.amount + p.fee,
    p.fee,
    p.change,
    false,
    p.recipient,
    firstAttemptAt?.millisecondsSinceEpoch,
  );

  PendingSend acknowledge() => accepted
      ? this
      : PendingSend._(
          id,
          rate,
          inputs,
          total,
          fee,
          change,
          true,
          recipient,
          _firstAttemptMs,
        );

  List<Object?> data() => [
    id,
    rate,
    inputs,
    total,
    fee,
    change,
    accepted,
    if (recipient != null) recipient,
    if (_firstAttemptMs != null) _firstAttemptMs,
  ];
  static final _id = RegExp(r'^[0-9a-f]{64}$');
  static final _key = RegExp(r'^[0-9a-f]{64}:(0|[1-9][0-9]{0,5})$');
  static const _limit = 2100000000000000;
  void check() {
    if (!_id.hasMatch(id) ||
        id == '0' * 64 ||
        (rate != null && (rate! < 1 || rate! > 1000)))
      throw const FormatException();
    final to = recipient;
    final ms = _firstAttemptMs;
    if (ms != null &&
        (to == null || ms < 1231006505000 || ms > 253402300799999)) {
      throw const FormatException();
    }
    if (to != null &&
        (legacy ||
            rate == null ||
            to == BitcoinAddress.publicExample ||
            BitcoinAddress.parse(to)?.text != to)) {
      throw const FormatException();
    }
    if (legacy) {
      if (total != 0 || fee != 0 || change != 0 || accepted)
        throw const FormatException();
      return;
    }
    if (inputs.length > 64 ||
        total > _limit ||
        fee < 1 ||
        fee > 100000 ||
        total - fee < 546 ||
        fee > total - fee ||
        change < 0 ||
        change > _limit ||
        total + change > _limit ||
        (change != 0 && change < 330))
      throw const FormatException();
    var sum = 0;
    for (final e in inputs.entries) {
      if (!_key.hasMatch(e.key) ||
          e.key.startsWith('$id:') ||
          e.key.startsWith('${'0' * 64}:') ||
          int.parse(e.key.substring(65)) >= 112000 ||
          e.value <= 0 ||
          e.value > _limit)
        throw const FormatException();
      sum += e.value;
    }
    if (sum != total + change) throw const FormatException();
  }

  PendingSend observed(BitcoinActivity t) {
    final seen = PendingSend._(
      id,
      rate,
      t.outgoing,
      -t.delta,
      t.fee,
      t.received,
      true,
    );
    seen.check();
    if (t.txid != id ||
        t.coinbase ||
        seen.legacy ||
        (seen.change == 0
            ? t.incoming.isNotEmpty
            : t.incoming.length != 1 || t.incoming['$id:1'] != seen.change) ||
        (!legacy &&
            (total != seen.total ||
                change != seen.change ||
                fee != seen.fee ||
                inputs.length != seen.inputs.length ||
                inputs.entries.any((e) => seen.inputs[e.key] != e.value)))) {
      throw const FormatException('The pending payment could not be verified.');
    }
    return legacy ? seen : acknowledge();
  }
}

final class Outbox {
  static const empty = Outbox._('', {});
  // One complete address-history lookup can observe at most 50 pending rows.
  static const capacity = 50;
  final String raw;
  final Map<String, PendingSend> items;
  // Only a new, unsubmitted preparation has a recoverable previous state.
  // Old v2 journals, retries and dispatch records are always treated as
  // possibly broadcast, even when neither service has seen the transaction.
  final Outbox? beforeDispatch;
  const Outbox._(this.raw, this.items, [this.beforeDispatch]);

  static const _staged = 'prepare-v1', _dispatch = 'dispatch-v1';
  static final _token = RegExp(r'^[0-9a-f]{32}$');

  // _tag validates both the phase and the exact final row, including on
  // decode. An ordinary journal has no designated latest submission.
  String? get dispatchedId =>
      raw.startsWith('["$_dispatch",') ? items.keys.last : null;

  Outbox _tag(String phase, String nonce, String id) {
    final last = items.values.last;
    if ((phase != _staged && phase != _dispatch) ||
        !_token.hasMatch(nonce) ||
        last.id != id ||
        last.legacy ||
        last.accepted ||
        items.values.any(
          (r) => r.inputs.keys.any((k) => k.startsWith('$id:')),
        )) {
      throw const FormatException('Invalid payment preparation.');
    }
    final encoded = '["$phase","$nonce","$id",$raw]';
    if (encoded.length > 524288) throw const FormatException();
    return Outbox._(
      encoded,
      items,
      phase == _staged
          ? Outbox._pack(items.values.take(items.length - 1))
          : null,
    );
  }

  // A unique compare-and-replace value prevents late cleanup from touching
  // a newer attempt, even when its inputs and transaction ID are identical.
  ({Outbox staged, Outbox dispatch}) prepare(Plan plan, {DateTime? now}) {
    // Save the same start time in both phases. The pre-write rollback still
    // discards the new row. Retry and acknowledgement preserve its first time.
    final next = _reserve(plan, firstAttemptAt: now ?? DateTime.now());
    final random = Random.secure();
    final nonce = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return (
      staged: next._tag(_staged, nonce, plan.txid),
      dispatch: next._tag(_dispatch, nonce, plan.txid),
    );
  }

  static bool isLegacy(String raw) => PendingSend._id.hasMatch(raw);
  factory Outbox.decode(String raw, {int? legacyRate}) {
    if (raw.isEmpty) return empty;
    if (raw.length > 524288) throw const FormatException();
    try {
      if (isLegacy(raw)) {
        final entry = PendingSend._(raw, legacyRate, {}, 0, 0, 0, false)
          ..check();
        return Outbox._(raw, Map.unmodifiable({raw: entry}));
      }
      final record = jsonDecode(raw) as List;
      final tagged = record.length == 4 && record.first is String;
      final rows = tagged ? (record.last as List) : record;
      if (rows.isEmpty || rows.length > capacity) throw const FormatException();
      final result = Outbox._pack(
        rows.map((v) {
          final row = v as List;
          if (row.length < 7 || row.length > 9) throw const FormatException();
          return PendingSend._(
            row[0],
            row[1],
            Map<String, int>.from(row[2] as Map),
            row[3],
            row[4],
            row[5],
            row[6],
            row.length >= 8 ? row[7] as String : null,
            row.length == 9 ? row[8] as int : null,
          );
        }),
      );
      final checked = tagged
          ? result._tag(record[0], record[1], record[2])
          : result;
      if (checked.raw != raw) throw const FormatException();
      return checked;
    } catch (_) {
      throw const FormatException('Invalid pending payments.');
    }
  }
  factory Outbox._pack(Iterable<PendingSend> rows) {
    final byId = <String, PendingSend>{};
    final locked = <String>{};
    for (final row in rows) {
      row.check();
      if (byId.containsKey(row.id) || !row.inputs.keys.every(locked.add))
        throw const FormatException();
      byId[row.id] = row;
    }
    if (byId.isEmpty) return empty;
    if (byId.length > capacity ||
        (byId.length > 1 && byId.values.any((p) => p.legacy))) {
      throw const FormatException('Wait for an earlier payment to confirm.');
    }
    final raw = jsonEncode(byId.values.map((e) => e.data()).toList());
    if (raw.length > 524288) throw const FormatException();
    return Outbox._(raw, Map.unmodifiable(byId));
  }

  Outbox reserve(Plan p, {String? retry}) => _reserve(p, retry: retry);

  Outbox _reserve(Plan p, {String? retry, DateTime? firstAttemptAt}) {
    if (beforeDispatch != null || p.source == p.recipient) {
      throw const FormatException();
    }
    final entry = PendingSend.plan(p, firstAttemptAt: firstAttemptAt);
    if (retry != null) {
      final prior = items[retry];
      if (retry != p.txid ||
          prior == null ||
          (prior.rate != null && prior.rate != p.rate)) {
        throw const FormatException(
          'Only the original payment can be retried.',
        );
      }
      if (!prior.legacy) {
        if (prior.inputs.length != entry.inputs.length ||
            !prior.inputs.entries.every(
              (e) => entry.inputs[e.key] == e.value,
            ) ||
            (prior.recipient != null && prior.recipient != entry.recipient) ||
            prior.total != entry.total ||
            prior.fee != entry.fee ||
            prior.change != entry.change) {
          throw const FormatException();
        }
        // A user-authorised retry supersedes the old attempt token. It
        // remains locked through any pre-broadcast failure of this retry.
        return Outbox._pack(
          items.values.map(
            (r) => r.id != retry || r.recipient != null
                ? r
                : r.accepted
                ? entry.acknowledge()
                : entry,
          ),
        );
      }
      return Outbox._pack([entry]);
    }
    _distinctPayment(p);
    return Outbox._pack([...items.values, entry]);
  }

  // Input reservations alone do not prevent paying an invoice twice from
  // two different sets of coins after a reply is lost. Keep identical-ID
  // review available, including for journals written by older versions.
  Plan _distinctPayment(Plan candidate) {
    if (!items.containsKey(candidate.txid) &&
        items.values.any(
          (row) =>
              !row.accepted &&
              row.recipient == candidate.recipient &&
              row.total - row.fee == candidate.amount,
        )) {
      throw const FormatException(
        'A payment to this address for the same amount is unverified. '
        'Check the original transaction in Activity.',
      );
    }
    return candidate;
  }

  // Only reconstruct an explicitly requested retry, never a new payment.
  // Data from storage cannot add an input, bypass review or change the fee.
  // A pre-upgrade hold has no recipient. Keep its manual entry path.
  Plan? originalPayment(AddressHistory history, String id) {
    final row = items[id];
    if (row == null) throw const FormatException();
    final to = row.recipient;
    if (to == null) return null;
    final plan = Plan.make(
      history.address.text,
      available(history, retry: id),
      to,
      row.total - row.fee,
      row.rate!,
    );
    if (plan.txid != id ||
        plan.change != row.change ||
        plan.fee != row.fee ||
        plan.coins.length != row.inputs.length) {
      throw const FormatException('Check this payment in Activity.');
    }
    return plan;
  }

  // Never turn absence into a balance credit. This proposes a conflicting
  // spend only. The original reservation stays in place until reconcile()
  // can verify which transaction confirmed.
  Plan returnPlan(AddressHistory h, String id, int marketRate) {
    final row = items[id];
    bool usesChange(String key) => key.startsWith('$id:');
    if (beforeDispatch != null ||
        row == null ||
        row.legacy ||
        row.recipient == null ||
        !historyComplete(h) ||
        items.values.any((e) => e.inputs.keys.any(usesChange)) ||
        h.entries.any((e) => e.txid == id || e.outgoing.keys.any(usesChange))) {
      throw const FormatException(
        'This payment is not eligible for a Bitcoin return.',
      );
    }
    final payment = originalPayment(h, id);
    if (payment == null) throw const FormatException();
    // A retry may use trusted unconfirmed change. A return can only use
    // confirmed, mature and unspent outputs, in the exact original order.
    final confirmed = spendable(h).toSet();
    final saved = row.inputs.entries.toList();
    for (var i = 0; i < payment.coins.length; i++) {
      final coin = payment.coins[i];
      if (!confirmed.contains(coin) ||
          saved[i].key != '${coin.txid}:${coin.vout}' ||
          saved[i].value != coin.sats) {
        throw const FormatException('Check the original Bitcoin inputs.');
      }
    }
    final plan = Plan.returnToSelf(payment, marketRate);
    if (items.containsKey(plan.txid) ||
        h.entries.any((e) => e.txid == plan.txid)) {
      throw const FormatException('Check the Bitcoin return in Activity.');
    }
    return plan;
  }

  Outbox acknowledge(String id) {
    if (!items.containsKey(id)) throw const FormatException();
    return Outbox._pack(
      items.values.map((e) => e.id == id ? e.acknowledge() : e),
    );
  }

  static bool historyComplete(AddressHistory h) =>
      h.cursor == null &&
      !h.pendingTruncated &&
      h.entries.length == h.confirmedCount + h.pendingCount;

  // Missing rows may just be waiting to be indexed. Only a different
  // confirmed spend of the same outpoint in a complete, agreed history
  // can release a reservation. Mempool conflicts affect display only.
  static Set<String> conflictingIds(
    AddressHistory h,
    Iterable<PendingSend> missing, {
    required bool confirmedOnly,
  }) {
    if (confirmedOnly && !historyComplete(h)) return const {};
    // _pack enforces one reservation per outpoint. Legacy rows without
    // inputs must wait for their own transaction ID.
    final waiting = <String, PendingSend>{
      for (final row in missing)
        for (final key in row.inputs.keys) key: row,
    };
    if (waiting.isEmpty) return const {};
    final removed = <String>{};
    final queue = <PendingSend>[];
    void invalidate(String key, int value) {
      final row = waiting[key];
      if (row == null) return;
      if (row.inputs[key] != value) {
        throw const FormatException('The pending input could not be verified.');
      }
      if (removed.add(row.id)) queue.add(row);
    }

    for (final tx in h.entries) {
      if ((!confirmedOnly || tx.height != null) && tx.spent > 0) {
        tx.outgoing.forEach(invalidate);
      }
    }
    // A payment using the displaced transaction's change cannot confirm
    // either. Follow those dependencies independently of journal order.
    for (var i = 0; i < queue.length; i++) {
      final parent = queue[i];
      if (parent.change > 0) invalidate('${parent.id}:1', parent.change);
    }
    return removed;
  }

  Outbox reconcile(AddressHistory h) {
    // A partial history cannot retire even an apparently matching hold.
    if (items.isEmpty || !historyComplete(h)) return this;
    final byId = {for (final t in h.entries) t.txid: t};
    final conflicts = conflictingIds(
      h,
      items.values.where((row) => !byId.containsKey(row.id)),
      confirmedOnly: true,
    );
    final next = <PendingSend>[];
    for (final row in items.values) {
      final live = byId[row.id];
      if (live == null) {
        if (!conflicts.contains(row.id)) next.add(row);
      } else if (live.height == null) {
        next.add(row.observed(live));
      } else if (!row.legacy) {
        row.observed(live);
      }
    }
    if (next.length == items.length &&
        next.every((e) => identical(items[e.id], e)))
      return this;
    return Outbox._pack(next);
  }

  // For a new payment, avoid a dependency on pending change when a set
  // of confirmed coins can pay the same amount for the same or a lower fee.
  Plan payment(
    String owner,
    List<Coin> coins,
    String to,
    int amount,
    int rate,
  ) {
    final standard = Plan.make(owner, coins, to, amount, rate);
    if (!standard.coins.any((c) => items.containsKey(c.txid))) {
      return _distinctPayment(standard);
    }
    final independent = coins.where((c) => !items.containsKey(c.txid)).toList();
    var chosen = standard;
    if (independent.isNotEmpty) {
      try {
        final alt = Plan.make(owner, independent, to, amount, rate);
        if (alt.fee <= standard.fee) chosen = alt;
      } on FormatException {
        // These inputs alone cannot cover this payment.
      }
    }
    return _distinctPayment(chosen);
  }

  // Only live provider data can create spendable outputs. Saved state can
  // exclude an input during indexing lag but cannot mint a change output.
  List<Coin> available(AddressHistory h, {String? retry}) {
    final current = retry == null ? null : items[retry];
    if (retry != null &&
        (current == null || h.entries.any((e) => e.txid == retry))) {
      throw const FormatException('Check this payment in Activity.');
    }
    final locked = <String>{};
    final trusted = <String>{};
    final live = {for (final tx in h.entries) tx.txid: tx};
    final observed = <String>{
      ...items.keys,
      for (final tx in h.entries)
        if (tx.height == null) tx.txid,
    };
    if (retry == null && observed.length >= capacity) {
      throw const FormatException('Wait for a pending payment to confirm.');
    }
    for (final entry in items.values) {
      if (entry.id == retry) continue;
      final t = live[entry.id];
      if (t != null) {
        if (t.height == null && entry.observed(t).change > 0)
          trusted.add(t.txid);
      } else if (entry.legacy) {
        throw const FormatException(
          'Checking an earlier payment. Wait for the wallet to update.',
        );
      }
      locked.addAll(entry.inputs.keys);
    }
    final coins = spendable(h, reserved: locked, trustedChange: trusted);
    if (current == null || current.legacy) return coins;
    final original = coins
        .where((c) => current.inputs['${c.txid}:${c.vout}'] == c.sats)
        .toList();
    if (original.length != current.inputs.length) {
      throw const FormatException(
        'The original payment inputs are unavailable.',
      );
    }
    return original;
  }
}
