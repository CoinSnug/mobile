import 'dart:convert';

import 'bitcoin_address.dart';
import 'bitcoin_probe.dart';

const _maxMoney = 2100000000000000;
const _pageSize = 25;
const _pendingSize = 50;
final _hex = RegExp(r'^[a-f0-9]+$');
final _zero = '0' * 64;

/// Satoshis moving into and out of one script. The fee is for the entire
/// transaction. The signed change already includes any fee paid by this script.
final class BitcoinActivity {
  final String txid;
  final int received, spent, fee;
  final int? height, timestamp;
  final String? blockHash;
  final bool coinbase;
  final Map<String, int> _incoming, _outgoing;
  Map<String, int> get incoming => Map.unmodifiable(_incoming);
  Map<String, int> get outgoing => Map.unmodifiable(_outgoing);
  int get delta => received - spent;

  const BitcoinActivity._(
    this.txid,
    this.received,
    this.spent,
    this.fee,
    this.height,
    this.timestamp,
    this.blockHash,
    this.coinbase,
    this._incoming,
    this._outgoing,
  );
}

typedef _Stats = ({int count, int funded, int spent, int credit, int debit});

/// A single immutable observation. Pages from different tips or summaries
/// cannot be joined. A fresh lookup replaces the observation in its entirety.
final class AddressHistory {
  final BitcoinAddress address;
  final BlockMatch tip;
  final _Stats _chain, _pending;
  final List<BitcoinActivity> entries;
  final String? cursor;
  int get balance => _chain.credit - _chain.debit;
  int get pendingDelta => _pending.credit - _pending.debit;
  int get confirmedCount => _chain.count;
  int get pendingCount => _pending.count;
  bool get pendingTruncated => pendingCount > _pendingSize;

  const AddressHistory._(
    this.address,
    this.tip,
    this._chain,
    this._pending,
    this.entries,
    this.cursor,
  );

  /// Stop before requesting history when the summaries already disagree.
  static void validateStats({
    required BitcoinAddress address,
    required Object? firstStats,
    required Object? secondStats,
    AddressHistory? previous,
  }) {
    _checkedStats(address, firstStats, secondStats, previous);
  }

  static (_Stats, _Stats) _checkedStats(
    BitcoinAddress address,
    Object? first,
    Object? second,
    AddressHistory? previous,
  ) {
    final pair = _summary(first, address);
    _agree(pair == _summary(second, address));
    if (previous != null) {
      _agree(
        previous.address.text == address.text &&
            previous._chain == pair.$1 &&
            previous._pending == pair.$2 &&
            previous.cursor != null,
      );
    }
    return pair;
  }

  factory AddressHistory.reconcile({
    required BitcoinAddress address,
    required BlockMatch tip,
    required Object? firstStats,
    required Object? secondStats,
    required Object? firstPage,
    required Object? secondPage,
    AddressHistory? previous,
  }) {
    final scan = _Scan(address, tip, firstStats, secondStats, previous);
    scan.add(firstPage, secondPage);
    return scan.finish();
  }

  /// The live wallet needs all confirmed pages on the same snapshot. Accumulate
  /// only validated wallet facts, without copying and sorting the full prefix
  /// after each request. No partial result escapes if a later page fails.
  static Future<AddressHistory> collect({
    required BitcoinAddress address,
    required BlockMatch tip,
    required Object? firstStats,
    required Object? secondStats,
    required Future<List<Object?>> Function(String? first, String? second)
    request,
  }) async {
    final scan = _Scan(address, tip, firstStats, secondStats, null);
    Future<(_Page, _Page)> next(_Scan batch) async {
      final pages = await request(batch.cursor, batch.otherCursor);
      _valid(pages.length == 2);
      return batch.add(pages.first, pages.last, fullScan: true);
    }

    final head = await next(scan);
    final recheckPending = scan.cursor != null && scan.pending.count > 0;
    while (scan.cursor != null) {
      await next(scan);
    }
    _agree(scan.remaining.count == 0);
    if (recheckPending) {
      // A replacement can preserve all aggregate statistics. Recheck the
      // pending IDs and facts, and ensure that each explorer still shows
      // its own verified portion of any block split at the first cursor.
      final fresh = await next(
        _Scan(address, tip, firstStats, secondStats, null),
      );
      for (final (before, after) in [
        (head.$1, fresh.$1),
        (head.$2, fresh.$2),
      ]) {
        for (final pair in before.items.entries) {
          _agree(after.items[pair.key]?.facts == pair.value.facts);
        }
      }
    }
    return scan.finish();
  }

  /// Recheck the initial observation after a multi-page download. Even
  /// agreeing providers may now both be serving a different snapshot.
  void verifySnapshot(BlockMatch anchor, Object? first, Object? second) {
    _agree(anchor.height == tip.height && anchor.hash == tip.hash);
    _agree(_checkedStats(address, first, second, null) == (_chain, _pending));
  }
}

class _Scan {
  final BitcoinAddress address;
  final BlockMatch tip;
  late final _Stats chain, pending;
  late _Stats remaining, waiting;
  final rows = <BitcoinActivity>[];
  final ids = <String>{};
  String? cursor;
  late int ceiling = tip.height;

  _Scan(
    this.address,
    this.tip,
    Object? first,
    Object? second,
    AddressHistory? previous,
  ) {
    _valid(tip.height >= 840000 && tip.height <= 9999999);
    _hash(tip.hash, block: true);
    final stats = AddressHistory._checkedStats(
      address,
      first,
      second,
      previous,
    );
    chain = remaining = stats.$1;
    pending = waiting = stats.$2;
    if (previous != null) {
      _agree(
        previous.tip.height == tip.height && previous.tip.hash == tip.hash,
      );
      for (final row in previous.entries) {
        _record(row);
      }
    }
  }

  void _record(BitcoinActivity row) {
    _valid(ids.add(row.txid));
    rows.add(row);
    if (row.height == null) {
      waiting = _consume(waiting, row);
    } else {
      remaining = _consume(remaining, row);
      ceiling = row.height!;
    }
  }

  // Only a full scan can follow independent cursors. Each explorer must
  // return a transaction exactly once in its own order. Keep unmatched
  // facts only while both services are still reporting the same block.
  final _otherIds = <String>{};
  final _unmatched = <String, String>{};
  String? otherCursor;

  void _compare(_Read item) {
    final id = item.row.txid;
    final other = _unmatched.remove(id);
    if (other == null) {
      _unmatched[id] = item.facts;
    } else {
      _agree(other == item.facts);
    }
  }

  (_Page, _Page) add(
    Object? firstPage,
    Object? secondPage, {
    bool fullScan = false,
  }) {
    final expected = rows.isEmpty ? pending.count.clamp(0, _pendingSize) : 0;
    _Page parse(Object? raw, Set<String> loaded) =>
        _page(raw, address, tip, remaining.count, expected, ceiling, loaded);
    final left = parse(firstPage, ids);
    final right = parse(secondPage, fullScan ? _otherIds : ids);
    _agree(left.items.length == right.items.length);
    if (fullScan) _otherIds.addAll(right.items.keys);
    final confirmed = right.items.values
        .where((v) => v.row.height != null)
        .iterator;
    for (final item in left.items.values) {
      final row = item.row;
      if (fullScan && row.height != null) {
        // Compare in block order, including blocks that span several pages.
        // Neither explorer may advance while a transaction is unaccounted for.
        _agree(confirmed.moveNext());
        final other = confirmed.current;
        _agree(
          row.height == other.row.height &&
              row.blockHash == other.row.blockHash &&
              row.timestamp == other.row.timestamp,
        );
        if (row.height != ceiling) _agree(_unmatched.isEmpty);
        _compare(item);
        _compare(other);
      } else {
        // Pending transactions must agree immediately, regardless of order.
        _agree(right.items[row.txid]?.facts == item.facts);
      }
      _record(row);
    }
    if (remaining.count == 0) _agree(_unmatched.isEmpty);
    // A single-page lookup only exposes a shared, unambiguous cursor.
    cursor = remaining.count > 0 && (fullScan || left.last == right.last)
        ? left.last
        : null;
    otherCursor = cursor == null ? null : right.last;
    return (left, right);
  }

  AddressHistory finish() {
    _checkLinks(rows, ids, pending, remaining.count == 0);
    rows.sort((a, b) {
      final time = (b.height ?? 0x7fffffff).compareTo(a.height ?? 0x7fffffff);
      return time != 0 ? time : a.txid.compareTo(b.txid);
    });
    return AddressHistory._(
      address,
      tip,
      chain,
      pending,
      List<BitcoinActivity>.unmodifiable(rows),
      cursor,
    );
  }
}

// Subtract from the advertised totals so that even very high lifetime
// turnover cannot overflow the running sum. At zero rows every field must
// reach zero. Each nonempty remainder must still be possible.
_Stats _consume(_Stats left, BitcoinActivity row) {
  final rest = (
    count: left.count - 1,
    funded: left.funded - row._incoming.length,
    spent: left.spent - row._outgoing.length,
    credit: left.credit - row.received,
    debit: left.debit - row.spent,
  );
  _agree(
    rest.count >= 0 &&
        rest.funded >= 0 &&
        rest.spent >= 0 &&
        rest.credit >= 0 &&
        rest.debit >= 0 &&
        _possible(rest.count, rest.funded, rest.spent, rest.credit, rest.debit),
  );
  return rest;
}

void _valid(bool ok) {
  if (!ok) throw ProbeFailure.invalid;
}

void _agree(bool ok) {
  if (!ok) throw ProbeFailure.disagreement;
}

Map _map(Object? raw) {
  if (raw is! Map) throw ProbeFailure.invalid;
  return raw;
}

int _integer(Object? raw, [int max = _maxMoney]) {
  if (raw is! int || raw < 0 || raw > max) throw ProbeFailure.invalid;
  return raw;
}

String _hash(Object? raw, {bool block = false, bool zero = false}) {
  if (raw is! String ||
      raw.length != 64 ||
      !_hex.hasMatch(raw) ||
      (!zero && raw == _zero) ||
      (block && !raw.startsWith('00000000'))) {
    throw ProbeFailure.invalid;
  }
  return raw;
}

// This applies both to a complete summary and to the unloaded tail. Avoid
// multiplying turnover totals by the supply cap, which can overflow int64.
bool _possible(int count, int funded, int spent, int credit, int debit) {
  bool covered(int sum, int pieces) =>
      sum == 0 || (sum - 1) ~/ _maxMoney < pieces;
  return count <= funded + spent &&
      funded <= count * 112000 &&
      spent <= count * 25000 &&
      covered(credit, funded) &&
      covered(debit, spent) &&
      covered(credit, count) &&
      covered(debit, count);
}

_Stats _stats(Object? raw) {
  final m = _map(raw);
  final count = _integer(m['tx_count'], 0xffffffff);
  final funded = _integer(m['funded_txo_count'], 0xffffffff);
  final spent = _integer(m['spent_txo_count'], 0xffffffff);
  // Cumulative turnover may exceed the total supply when funds are reused.
  final credit = _integer(m['funded_txo_sum'], 0x7fffffffffffffff);
  final debit = _integer(m['spent_txo_sum'], 0x7fffffffffffffff);
  _valid(_possible(count, funded, spent, credit, debit));
  return (
    count: count,
    funded: funded,
    spent: spent,
    credit: credit,
    debit: debit,
  );
}

(_Stats, _Stats) _summary(Object? raw, BitcoinAddress address) {
  final obj = _map(raw);
  _valid(obj['address'] == address.text);
  final chain = _stats(obj['chain_stats']);
  final pending = _stats(obj['mempool_stats']);
  final net = chain.credit - chain.debit;
  final change = pending.credit - pending.debit;
  final available = chain.funded - chain.spent;
  _valid(
    net >= 0 &&
        net <= _maxMoney &&
        available >= 0 &&
        (available > 0 || net == 0) &&
        change.abs() <= _maxMoney &&
        net + change >= 0 &&
        net + change <= _maxMoney &&
        available + pending.funded >= pending.spent,
  );
  return (chain, pending);
}

typedef _Read = ({BitcoinActivity row, String facts});
typedef _Page = ({Map<String, _Read> items, String? last});
_Page _page(
  Object? raw,
  BitcoinAddress address,
  BlockMatch tip,
  int remaining,
  int waiting,
  int ceiling,
  Set<String> loaded,
) {
  if (raw is! List || raw.length > _pendingSize + 50)
    throw ProbeFailure.invalid;
  final items = <String, _Read>{};
  final seen = <String>{};
  int mined = 0, pending = 0;
  String? last;
  for (final value in raw) {
    final item = _transaction(value, address, tip);
    final row = item.row;
    _valid(!loaded.contains(row.txid) && seen.add(row.txid));
    if (row.height != null) {
      _agree(row.height! <= ceiling);
      ceiling = row.height!;
      mined++;
      // Some mempool.space responses return 50 confirmed rows. Use the
      // first 25 and this explorer’s own cursor. Never sum the tail.
      if (mined > _pageSize) continue;
      last = row.txid;
    } else {
      pending++;
    }
    items[row.txid] = item;
  }
  _agree(
    pending == waiting &&
        (mined == remaining.clamp(0, _pageSize) ||
            mined == remaining.clamp(0, 50)),
  );
  return (items: items, last: last);
}

_Read _transaction(Object? raw, BitcoinAddress address, BlockMatch tip) {
  final obj = _map(raw);
  final id = _hash(obj['txid']);
  final fee = _integer(obj['fee']);
  final status = _map(obj['status']);
  final confirmed = status['confirmed'];
  _valid(confirmed is bool);
  int? height, time;
  String? hash;
  if (confirmed == true) {
    height = _integer(status['block_height'], 9999999);
    time = _integer(status['block_time'], 0xffffffff);
    hash = _hash(status['block_hash'], block: true);
    _valid(height > 0 && time >= 1231006505);
    _agree(
      height <= tip.height && ((height == tip.height) == (hash == tip.hash)),
    );
  } else {
    _valid(
      status['block_height'] == null &&
          status['block_time'] == null &&
          status['block_hash'] == null,
    );
  }

  final inputs = obj['vin'], outputs = obj['vout'];
  if (inputs is! List ||
      inputs.isEmpty ||
      inputs.length > 25000 ||
      outputs is! List ||
      outputs.isEmpty ||
      outputs.length > 112000) {
    throw ProbeFailure.invalid;
  }
  final incoming = <String, int>{}, outgoing = <String, int>{};
  int credit = 0, debit = 0, outputValue = 0, inputValue = 0;
  final data = <Object?>[
    height,
    time,
    hash,
    fee,
    inputs.length,
    outputs.length,
  ];
  int output(Object? raw, String key, bool prior) {
    final m = _map(raw);
    final amount = _integer(m['value']);
    final script = m['scriptpubkey'];
    if (script is! String ||
        script.length > 2000000 ||
        script.length.isOdd ||
        (script.isNotEmpty && !_hex.hasMatch(script))) {
      throw ProbeFailure.invalid;
    }
    final own = script == address.scriptHex;
    final label = m['scriptpubkey_address'];
    if (label != null) {
      _valid(
        label is String &&
            label.length <= 128 &&
            (label == address.text) == own,
      );
    }
    // Compare value and locking script, including all unrelated outputs.
    // Explorers need not agree on optional decoded address annotations.
    data.addAll([amount, script]);
    if (own) {
      if (prior) {
        outgoing[key] = amount;
        debit += amount;
      } else {
        incoming[key] = amount;
        credit += amount;
      }
    }
    return amount;
  }

  bool coinbase = false;
  final prevouts = <String>{};
  for (final value in inputs) {
    final input = _map(value);
    _valid(input['is_coinbase'] is bool);
    final isReward = input['is_coinbase'] == true;
    final prevId = _hash(input['txid'], zero: isReward);
    final index = _integer(input['vout'], 0xffffffff);
    final key = '$prevId:$index';
    _valid(prevId != id && prevouts.add(key));
    data.add(key);
    if (isReward) {
      _valid(
        inputs.length == 1 &&
            confirmed == true &&
            fee == 0 &&
            input['prevout'] == null &&
            prevId == _zero &&
            index == 0xffffffff,
      );
      coinbase = true;
    } else {
      _valid(index < 112000);
      inputValue += output(input['prevout'], key, true);
      _valid(inputValue <= _maxMoney);
    }
  }
  for (int i = 0; i < outputs.length; i++) {
    outputValue += output(outputs[i], '$id:$i', false);
    _valid(outputValue <= _maxMoney);
  }
  _valid(
    (coinbase || inputValue - outputValue == fee) &&
        (incoming.isNotEmpty || outgoing.isNotEmpty),
  );
  return (
    row: BitcoinActivity._(
      id,
      credit,
      debit,
      fee,
      height,
      time,
      hash,
      coinbase,
      incoming,
      outgoing,
    ),
    facts: jsonEncode(data),
  );
}

void _checkLinks(
  List<BitcoinActivity> rows,
  Set<String> loadedIds,
  _Stats pending,
  bool full,
) {
  final blocks = <int, (String, int)>{};
  final heights = <String, int>{};
  final outputs = <String, (int, int?)>{};
  final used = <String>{};
  for (final row in rows) {
    final h = row.height;
    if (h != null) {
      final block = (row.blockHash!, row.timestamp!);
      _agree(
        blocks.putIfAbsent(h, () => block) == block &&
            heights.putIfAbsent(row.blockHash!, () => h) == h,
      );
    }
    row._incoming.forEach((key, amount) {
      outputs[key] = (amount, h);
    });
  }
  for (final row in rows) {
    final confirmed = row.height != null;
    for (final item in row._outgoing.entries) {
      _valid(used.add(item.key));
      final prev = outputs[item.key];
      if (prev != null) {
        _agree(
          prev.$1 == item.value &&
              (!confirmed || (prev.$2 != null && prev.$2! <= row.height!)),
        );
      } else {
        _agree(
          !loadedIds.contains(item.key.substring(0, 64)) &&
              (!full || (!confirmed && pending.count > _pendingSize)),
        );
      }
    }
  }
}
