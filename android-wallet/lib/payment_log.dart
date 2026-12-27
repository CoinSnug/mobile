import 'dart:convert';

import 'bitcoin_activity.dart';
import 'pending_sends.dart';

// Deliberately contains no outputs, scripts, or spendable AddressHistory.
class Payment {
  final String txid;
  final int delta, fee;
  final int? height, timestamp;
  final bool coinbase, missing;
  // In-memory only. The encrypted send journal, never a cached flag, is
  // authoritative for a pending local debit when there is no live read.
  final bool acknowledged;
  const Payment(
    this.txid,
    this.delta,
    this.fee,
    this.height,
    this.timestamp,
    this.coinbase, [
    this.missing = false,
  ]) : acknowledged = false;

  const Payment._submitted(this.txid, int total, this.fee)
    : delta = -total,
      height = null,
      timestamp = null,
      coinbase = false,
      missing = false,
      acknowledged = true;
  List<Object?> data() => [
    txid,
    delta,
    fee,
    height,
    timestamp,
    coinbase,
    missing,
  ];
  Payment archived() =>
      Payment(txid, delta, fee, height, timestamp, coinbase, true);
}

class PaymentLog {
  final int tip;
  final List<Payment> entries;
  final bool incomplete;
  final Set<String> _displaced;
  const PaymentLog(
    this.tip,
    this.entries,
    this.incomplete, [
    this._displaced = const {},
  ]);
  static const empty = PaymentLog(0, [], false);
  // This is display data only. The cache and spendable outputs always use
  // the confirmed snapshot. Each active TXID occurs once in this log. Its
  // negative delta already includes the wallet's fee and accounts for change.
  int afterPendingSends(int confirmed) {
    var remaining = confirmed;
    for (final payment in entries) {
      if (payment.missing || payment.height != null || payment.delta >= 0)
        continue;
      remaining += payment.delta;
      if (remaining <= 0) return 0;
    }
    return remaining;
  }

  PaymentLog submitted(String id, int total, int fee) => PaymentLog(
    tip,
    [Payment._submitted(id, total, fee), ...entries.where((e) => e.txid != id)],
    incomplete,
    _displaced,
  );

  // Cover a crash between committing an acknowledgement and writing the
  // optional display snapshot. Never revive a displaced or confirmed row.
  PaymentLog restorePending(Map<String, PendingSend> journal) {
    if (journal.isEmpty) return this;
    final pending = {
      for (final p in journal.values)
        if (p.accepted) p.id: p,
    };
    if (pending.isEmpty) return this;
    final rows = <Payment>[];
    for (final tx in entries) {
      final local = pending.remove(tx.txid);
      if (local != null &&
          !tx.coinbase &&
          !tx.missing &&
          tx.height == null &&
          tx.timestamp == null &&
          tx.delta == -local.total &&
          tx.fee == local.fee) {
        rows.add(Payment._submitted(local.id, local.total, local.fee));
      } else {
        rows.add(tx);
      }
    }
    return PaymentLog(
      tip,
      [
        for (final p in pending.values.toList().reversed)
          Payment._submitted(p.id, p.total, p.fee),
        ...rows,
      ],
      incomplete,
      _displaced,
    );
  }

  PaymentLog update(
    AddressHistory h,
    Set<String> reserved, {
    Map<String, PendingSend> pending = const {},
  }) {
    final seen = <String>{};
    final rows = <Payment>[];
    for (final t in h.entries) {
      seen.add(t.txid);
      rows.add(
        Payment(t.txid, t.delta, t.fee, t.height, t.timestamp, t.coinbase),
      );
    }
    // A competing mempool transaction may disappear. Count its visible
    // debit once, keeping the original reservation and its change tree
    // intact until a confirmed spend resolves the conflict.
    final missing = pending.values.where(
      (row) => reserved.contains(row.id) && !seen.contains(row.id),
    );
    final displaced = Outbox.conflictingIds(h, missing, confirmedOnly: false);
    for (final row in missing) {
      if (!row.accepted) continue;
      seen.add(row.id);
      rows.add(
        Payment(
          row.id,
          -row.total,
          row.fee,
          null,
          null,
          false,
          displaced.contains(row.id),
        ),
      );
    }
    // A replaced or dropped observation must never be represented as
    // currently confirmed. Keep known rows visible through explorer lag.
    for (final old in entries) {
      if (seen.contains(old.txid)) continue;
      if (reserved.contains(old.txid) &&
          old.height == null &&
          !displaced.contains(old.txid)) {
        rows.add(old);
      } else {
        rows.add(old.archived());
      }
    }
    // Most recent local payments stay at the top across provider reordering.
    final active = {
      for (final e in rows)
        if (!e.missing && e.height == null && reserved.contains(e.txid))
          e.txid: e,
    };
    rows.removeWhere((e) => active.containsKey(e.txid));
    rows.insertAll(
      0,
      reserved
          .toList()
          .reversed
          .where(active.containsKey)
          .map((id) => active[id]!),
    );
    return PaymentLog(
      h.tip.height,
      rows,
      h.pendingTruncated ||
          h.confirmedCount > h.entries.where((e) => e.height != null).length,
      displaced,
    );
  }

  static const _cacheLimit = 2000000; // BalanceCache.kt, ASCII JSON bytes.
  String encode() {
    // Only the optional encrypted display snapshot is bounded. Neither
    // the live history nor the durable pending journal is trimmed here.
    final budget = _cacheLimit - '[$tip,false,[]]'.length;
    final body = StringBuffer();
    bool append(Payment p) {
      final row = jsonEncode(p.data());
      if (body.length + (body.isEmpty ? 0 : 1) + row.length > budget) {
        return false;
      }
      if (body.isNotEmpty) body.write(',');
      body.write(row);
      return true;
    }

    final fits = entries.every(append);
    if (!fits) {
      body.clear();
      // Keep the rows hidden by a mempool conflict too. Otherwise a cold
      // start could reinsert an acknowledged payment as an extra debit.
      bool retain(Payment p) =>
          p.height == null && (!p.missing || _displaced.contains(p.txid));
      // A partial pending set could overstate the last known balance.
      if (!entries.where(retain).every(append)) {
        throw const FormatException('Too many pending payments to cache.');
      }
      for (final p in entries) {
        if (!retain(p) && !append(p)) break;
      }
    }
    return '[$tip,${incomplete || !fits},[$body]]';
  }

  factory PaymentLog.decode(String raw) {
    if (raw.length > _cacheLimit) throw const FormatException();
    final data = jsonDecode(raw) as List;
    final tip = data[0] as int;
    if (data.length != 3 || tip < 840000 || tip > 9999999)
      throw const FormatException();
    final rows = <Payment>[];
    final ids = <String>{};
    for (final r in data[2] as List) {
      final p = Payment(r[0], r[1], r[2], r[3], r[4], r[5], r[6]);
      if (r.length != 7 ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(p.txid) ||
          !ids.add(p.txid) ||
          p.delta < -2100000000000000 ||
          p.delta > 2100000000000000 ||
          p.fee < 0 ||
          p.fee > 2100000000000000 ||
          (p.height == null) != (p.timestamp == null) ||
          p.height != null &&
              (p.height! < 0 ||
                  p.height! > 9999999 ||
                  (!p.missing && p.height! > tip) ||
                  p.timestamp! < 0 ||
                  p.timestamp! > 9999999999))
        throw const FormatException();
      rows.add(p);
    }
    return PaymentLog(tip, rows, data[1] as bool);
  }
}
