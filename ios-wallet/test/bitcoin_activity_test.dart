import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_probe.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fixtures112.dart';

typedef RecordData = Map<String, dynamic>;
typedef Page = List<RecordData>;

AddressHistory read(
  RecordData stats,
  Page transactions, {
  RecordData? otherStats,
  Page? otherPage,
  BlockMatch? tip,
  AddressHistory? previous,
}) => AddressHistory.reconcile(
  address: sample112,
  tip: tip ?? tip112,
  firstStats: stats,
  secondStats: otherStats ?? stats,
  firstPage: transactions,
  secondPage: otherPage ?? transactions,
  previous: previous,
);

final invalid = throwsA(ProbeFailure.invalid);
final disagree = throwsA(ProbeFailure.disagreement);

void main() {
  test('Two agreeing empty histories give zero and cannot be edited', () {
    final empty = history112(count: 0, pending: 0);
    expect(empty.entries, isEmpty);
    expect(empty.balance, 0);
    expect(empty.pendingDelta, 0);
    expect(empty.cursor, isNull);
    expect(
      () => empty.entries.add(history112().entries.first),
      throwsUnsupportedError,
    );
  });

  test(
    'Repeated payments to one address count separately. Pending never increases confirmed funds.',
    () {
      final h = history112();
      expect(h.balance, 200000);
      expect(h.pendingDelta, 500);
      expect(h.entries.map((e) => e.delta), [500, 100000, 100000]);
      expect(h.entries.first.height, isNull);
      expect(h.entries[1].blockHash, tip112.hash);
      expect(h.entries[1].fee, 100);
      expect(h.entries[1].spent, 0);
      expect(h.entries[1].received, 100000);
    },
  );

  test(
    'Count all returning outputs, excluding others and never subtracting the fee twice',
    () {
      final stats = stats112(pending: 0);
      stats['chain_stats'] = {
        'tx_count': 2,
        'funded_txo_sum': 139900,
        'funded_txo_count': 3,
        'spent_txo_sum': 100000,
        'spent_txo_count': 1,
      };
      final page = page112(pending: 0);
      final tx = page.first;
      final older = page.last;
      tx['vin'][0]['prevout'] = older['vout'][0];
      tx['vin'][0]['txid'] = older['txid'];
      tx['vout'] = [
        {'value': 60000, 'scriptpubkey': '51'},
        {'value': 0, 'scriptpubkey': '6a0100'},
        {'value': 20000, 'scriptpubkey': sample112.scriptHex},
        {'value': 19900, 'scriptpubkey': sample112.scriptHex},
      ];
      final h = read(stats, page);
      expect(h.balance, 39900);
      expect(h.entries.first.delta, -60100);
      expect(h.entries.first.fee, 100);
      expect(h.entries.first.received, 39900);
      expect(h.entries.first.spent, 100000);
    },
  );

  test(
    'A pending spend can decrease projected funds and vanish after a full refresh',
    () {
      final stats = stats112(count: 1);
      stats['mempool_stats'] = {
        'tx_count': 1,
        'funded_txo_sum': 0,
        'funded_txo_count': 0,
        'spent_txo_sum': 100000,
        'spent_txo_count': 1,
      };
      final page = page112(count: 1);
      final tx = page.first;
      tx['vin'][0]['prevout'] = page.last['vout'][0];
      tx['vin'][0]['txid'] = page.last['txid'];
      tx['vout'] = [
        {'value': 99900, 'scriptpubkey': '51'},
      ];
      final h = read(stats, page);
      expect(h.balance, 100000);
      expect(h.pendingDelta, -100000);
      final fresh = history112(count: 1, pending: 0);
      expect(fresh.pendingDelta, 0);
      expect(fresh.entries.single.txid, h.entries.last.txid);
      // The claimed spent output did not exist at this index.
      tx['vin'][0]['vout'] = 1;
      expect(() => read(stats, page), disagree);
    },
  );

  test('A coinbase credit is confirmed and has no input prevout or fee', () {
    final stats = stats112(count: 1, pending: 0);
    final page = page112(count: 1, pending: 0);
    final reward = page.first;
    reward['fee'] = 0;
    reward['vin'] = [
      {
        'is_coinbase': true,
        'txid': '0' * 64,
        'vout': 0xffffffff,
        'prevout': null,
      },
    ];
    final tx = read(stats, page).entries.single;
    expect(tx.coinbase, isTrue);
    expect(tx.delta, 100000);
    reward['fee'] = 1;
    expect(() => read(stats, page), invalid);
    reward['fee'] = 0;
    reward['status'] = {'confirmed': false};
    expect(() => read(stats, page), invalid);
  });

  test('Within-block and pending order may differ across explorers', () {
    final rows = page112(pending: 2);
    rows[3]['status'] = rows[2]['status'];
    final reordered = [rows[1], rows[0], rows[3], rows[2]];
    final a = read(stats112(pending: 2), rows, otherPage: reordered);
    final b = read(stats112(pending: 2), reordered, otherPage: rows);
    expect(a.entries.map((e) => e.txid), b.entries.map((e) => e.txid));
    expect(a.entries.first.height, isNull);
  });

  test(
    'The 25 and 50 row providers agree, with no double counting across pages',
    () {
      final stats = stats112(count: 62);
      final short = page112(count: 62);
      final long = page112(count: 62, pageSize: 50);
      final first = read(stats, short, otherPage: long);
      expect(first.cursor, short.last['txid']);
      expect(first.balance, 6200000);
      expect(first.entries.length, 26);
      final second = history112(count: 62, previous: first);
      final last = history112(count: 62, previous: second);
      expect(first.entries.length, 26);
      expect(second.entries.length, 51);
      expect(last.entries.length, 63);
      expect(last.entries.map((e) => e.txid).toSet().length, 63);
      expect(last.cursor, isNull);
      expect(last.balance, first.balance);
      expect(last.pendingDelta, 500);
      expect(() => history112(count: 62, previous: last), disagree);
    },
  );

  test(
    'Do not paginate across a fork, a changed tip, a changed summary or a repeated row',
    () {
      final first = history112(count: 28);
      final next = page112(count: 28, start: 25);
      final stats = stats112(count: 28);
      expect(
        () => read(
          stats,
          next,
          previous: first,
          tip: BlockMatch(tip112.height, '0' * 20 + 'a' * 44),
        ),
        disagree,
      );
      expect(
        () => read(
          stats,
          next,
          previous: first,
          tip: BlockMatch(tip112.height + 1, tip112.hash),
        ),
        disagree,
      );
      expect(() => history112(count: 29, previous: first), disagree);
      next[0]['txid'] = first.cursor;
      expect(() => read(stats, next, previous: first), invalid);
      expect(first.entries.length, 26);
    },
  );

  test('Pagination stops at an ambiguous page boundary', () {
    final rows = page112(count: 30, pending: 0);
    rows[24]['status'] = rows[23]['status'];
    final reordered = [...rows.take(23), rows[24], rows[23]];
    final h = read(stats112(count: 30, pending: 0), rows, otherPage: reordered);
    expect(h.entries.length, 25);
    expect(h.cursor, isNull);
  });

  test('All confirmed rows beyond 500 load even when pending is truncated', () {
    var page = history112(count: 510, pending: 60);
    while (page.cursor != null) {
      page = history112(count: 510, pending: 60, previous: page);
    }
    expect(page.entries.length, 560);
    expect(page.entries.where((row) => row.height != null).length, 510);
    expect(page.pendingTruncated, isTrue);
    expect(page.pendingDelta, 30000);
    expect(page.balance, 51000000);
    expect(page.confirmedCount, 510);
  });

  test('Reject a different input outpoint even when the net amounts match', () {
    final other = page112();
    other.first['vin'][0]['txid'] = 'a' * 64;
    expect(() => read(stats112(), page112(), otherPage: other), disagree);
  });

  test('Reject summary, history, tip or block metadata disagreement', () {
    expect(
      () => read(stats112(), page112(), otherStats: stats112(count: 3)),
      disagree,
    );
    expect(() => read(stats112(), page112(count: 1)), disagree);
    final wrong = stats112();
    wrong['chain_stats']['funded_txo_sum']++;
    expect(() => read(wrong, page112()), disagree);
    final tail = stats112(count: 26);
    // 25 receipts already account for every sat but one reported receipt
    // remains. A negative residue or turnover above the cap is impossible.
    tail['chain_stats']['funded_txo_sum'] = 2499999;
    expect(() => read(tail, page112(count: 26)), disagree);
    final other = page112();
    other[1]['status']['block_time']++;
    expect(() => read(stats112(), page112(), otherPage: other), disagree);
    final changed = page112();
    changed[1]['status']['block_hash'] = '0' * 20 + 'a' * 44;
    expect(() => read(stats112(), changed), disagree);
    final heights = page112();
    heights[2]['status']['block_height']++;
    heights[2]['status']['block_hash'] = tip112.hash;
    expect(() => read(stats112(), heights), disagree);
  });

  test('Reject bad address stats before requesting history', () {
    final wrong = stats112();
    wrong['address'] = 'other';
    expect(
      () => AddressHistory.validateStats(
        address: sample112,
        firstStats: stats112(),
        secondStats: wrong,
      ),
      invalid,
    );
    for (final value in [null, -1, 1000.25, 2100000000000001, '0']) {
      final data = stats112();
      data['chain_stats']['funded_txo_sum'] = value;
      expect(() => read(data, page112()), invalid);
    }
    final oversized = stats112(count: 1);
    oversized['chain_stats']['funded_txo_sum'] = 0x7fffffffffffffff;
    oversized['chain_stats']['spent_txo_sum'] = 0x7fffffffffffffff;
    oversized['chain_stats']['spent_txo_count'] = 1;
    expect(() => read(oversized, page112(count: 1)), invalid);
    final over = stats112();
    over['mempool_stats']['spent_txo_count'] = 1;
    over['mempool_stats']['spent_txo_sum'] = 200501;
    expect(() => read(over, page112()), invalid);
  });

  test(
    'Incomplete prevouts, negative values, impossible fees and bad addresses fail',
    () {
      for (final update in <void Function(RecordData)>[
        (tx) => tx['vin'][0]['prevout'] = null,
        (tx) => tx['vin'][0]['prevout']['value'] = -1,
        (tx) => tx['vout'][0]['value'] = 100000.0,
        (tx) => tx['vout'][0]['value'] = 2100000000000001,
        (tx) => tx['vout'][0]['scriptpubkey_address'] = 'other',
        (tx) => tx['vout'][0]['scriptpubkey'] = '51',
        (tx) => tx['vout'][0]['scriptpubkey'] = 'xyz',
        (tx) => tx['fee'] = -1,
        (tx) => tx['fee'] = 101,
        (tx) => tx['txid'] = '0' * 64,
        (tx) => tx['status']['confirmed'] = 1,
        (tx) => tx['status'].remove('block_hash'),
        (tx) => tx['vin'] = [tx['vin'][0], tx['vin'][0]],
        (tx) => tx['vout'] = [
          {'scriptpubkey': '51', 'value': 100000},
        ],
      ]) {
        final data = page112();
        update(data[1]);
        expect(() => read(stats112(), data), invalid);
      }
    },
  );

  test('Reject duplicate IDs and extra rows for the same address', () {
    final duplicate = page112();
    duplicate[2]['txid'] = duplicate[1]['txid'];
    expect(() => read(stats112(), duplicate), invalid);
    expect(() => read(stats112(), page112(count: 3)), disagree);
  });
}
