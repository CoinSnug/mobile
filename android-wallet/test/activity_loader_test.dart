import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/portfolio.dart';
import 'package:coinsnug_btc/portfolio_prices.dart';
import 'package:flutter_test/flutter_test.dart';

String _id(int i) => '${'x' * 75}${i.toRadixString(9).replaceAll('0', 'a')}';
String _key(int i) => 'SOL:${_id(i)}';

Map<String, Object?> _item(
  int i, {
  int? time,
  String delta = '1',
  String fee = '0',
}) => {
  'asset': 'SOL',
  'id': _id(i),
  'time': time ?? 1700000000 + i,
  'height': i,
  'delta': delta,
  'fee': fee,
  'failed': false,
};

Map<String, Object?> _page(
  Iterable<int> heights, {
  int? next,
  int? older,
  bool ok = true,
  int tip = 500,
}) => {
  'tip': tip,
  'rows': heights.map((i) => _item(i)).toList(),
  'next': next == null ? null : _id(next),
  'complete': ok,
  if (older != null) 'older': _id(older),
};

class _Reader {
  final log = NetworkLog(Asset.sol);
  final requests = <String?>[];
  final queue = <Object>[];
  bool active = true;
  int changes = 0;
  Future<void> fetch({
    bool auto = false,
    bool older = false,
    bool skipGap = false,
  }) => log.load(
    read: (cursor) async {
      requests.add(cursor);
      final next = queue.removeAt(0);
      if (next is Exception) throw next;
      return next;
    },
    active: () => active,
    changed: () {
      changes++;
    },
    // Every fixture predates the selected date range.
    cutoff: 1800000000,
    auto: auto,
    older: older,
    skipGap: skipGap,
  );
}

void main() {
  late _Reader r;
  late NetworkLog log;
  setUp(() {
    r = _Reader();
    log = r.log;
  });

  test(
    'Initial load reaches twenty or more SOL movements despite an older chart cutoff',
    () async {
      r.queue.addAll([
        _page(List.generate(12, (i) => 100 - i), next: 89),
        _page(List.generate(12, (i) => 88 - i), next: 77),
      ]);
      await r.fetch(auto: true);
      expect(r.requests, [null, _id(89)]);
      expect(log.rows, hasLength(24));
      expect(log.next, _id(77));
      expect(log.reliable, isTrue);
      expect(log.busy, isFalse);
      expect(log.canLoadMore, isTrue);
      expect(log.retrying, isFalse);
    },
  );

  test(
    'Sparse signatures advance without spinning or assuming no activity',
    () async {
      r.queue.addAll([
        _page([], next: 100),
        _page([], next: 90),
        _page([85], next: 80),
      ]);
      await r.fetch(auto: true);
      expect(r.requests, [null, _id(100), _id(90)]);
      expect(log.rows.keys, [_key(85)]);
      expect(log.next, _id(80));
      expect(log.canLoadMore, isTrue);
      // The empty first page still identifies a contiguous signature range.
      r.queue.add(_page([], next: 100));
      await r.fetch();
      expect(log.next, _id(80));
      expect(log.complete, isTrue);
    },
  );

  test(
    'A missing first lookup offers a head retry even with no next cursor',
    () async {
      r.queue.add(_page([93, 92], ok: false));
      await r.fetch(auto: true);
      expect(r.requests, [null]);
      expect(log.rows, hasLength(2));
      expect(log.retrying, isTrue);
      expect(log.canLoadMore, isTrue);
      expect(log.reliable, isFalse);
      r.queue.add(_page([95, 94, 93, 92]));
      await r.fetch(older: true);
      expect(r.requests, [null, null]);
      expect(log.rows, hasLength(4));
      expect(log.canLoadMore, isFalse);
      expect(log.reliable, isTrue);
    },
  );

  test(
    'A short retry cannot extend coverage through a distant visible row',
    () async {
      r.queue.add(_page([100, 92], next: 100, ok: false));
      await r.fetch(auto: true);
      r.queue.add(_page([99, 98], next: 98));
      await r.fetch(older: true);
      expect(log.rows.containsKey(_key(92)), isTrue);
      expect(log.reliable, isFalse);
      expect(log.next, _id(98));
      r.queue.add(_page([97, 96, 95, 94, 93, 92], next: 92));
      await r.fetch(older: true);
      expect(log.reliable, isTrue);
      expect(log.rows, hasLength(9));
    },
  );

  test(
    'A gap stops automatic requests. Later verified rows stay visible until retry fills it',
    () async {
      r.queue.addAll([
        _page([100, 99], next: 99),
        _page([98, 96, 95], next: 98, ok: false),
      ]);
      await r.fetch(auto: true);
      expect(r.requests, [null, _id(99)]);
      expect(log.rows, hasLength(5));
      expect(log.next, _id(98));
      expect(log.reliable, isFalse);
      r.queue.add(_page([96, 95], next: 98, ok: false));
      await r.fetch(older: true);
      expect(log.next, _id(98));
      expect(log.unavailable, isFalse);
      r.queue.add(_page([97, 96, 95], next: 95));
      await r.fetch(older: true);
      expect(r.requests, [null, _id(99), _id(98), _id(98)]);
      expect(
        log.rows.keys,
        unorderedEquals([for (var i = 95; i <= 100; i++) _key(i)]),
      );
      expect(log.next, _id(95));
      expect(log.reliable, isTrue);
    },
  );

  test(
    'Load older around a persistent gap without falsely completing the chart',
    () async {
      r.queue.add(_page([100, 98], next: 100, older: 98, ok: false));
      await r.fetch(auto: true);
      expect(log.canSkipGap, isTrue);
      r.queue.add(_page([97, 96], next: 96));
      await r.fetch(older: true, skipGap: true);
      expect(log.rows, hasLength(4));
      expect(log.next, _id(100));
      expect(log.canSkipGap, isTrue);
      r.queue.add(_page([95, 94]));
      await r.fetch(older: true, skipGap: true);
      expect(log.rows, hasLength(6));
      expect(log.canSkipGap, isFalse);
      expect(log.reliable, isFalse);
      int? coverage() => chartStart(
        today: 20000,
        rows: log.rows.values.toList(),
        observed: {
          for (final a in Asset.values)
            a: a == Asset.sol ? BigInt.from(7) : BigInt.zero,
        },
        logs: [log],
        bitcoinReady: true,
      );
      expect(coverage(), isNull);
      r.queue.add(_page([99, 98], next: 98));
      await r.fetch(older: true);
      expect(r.requests, [null, _id(98), _id(96), _id(100)]);
      expect(log.rows, hasLength(7));
      expect(log.next, isNull);
      expect(log.reliable, isTrue);
      expect(coverage(), isNotNull);
    },
  );

  test(
    'Failed older reads retry the interrupted cursor without discarding verified rows',
    () async {
      r.queue.addAll([
        _page([80, 79], next: 79),
        Exception('read failed'),
      ]);
      await r.fetch(auto: true);
      expect(log.unavailable, isTrue);
      expect(log.rows, hasLength(2));
      expect(log.retrying, isTrue);
      r.queue.add(_page([78, 77]));
      await r.fetch(older: true);
      expect(r.requests, [null, _id(79), _id(79)]);
      expect(log.unavailable, isFalse);
      expect(log.rows, hasLength(4));
      expect(log.complete, isTrue);
    },
  );

  test(
    'Disjoint head refresh retains old pages, then reconnects at a finalized signature',
    () async {
      log.accept(_page([90, 89], next: 89));
      log.accept(_page([88, 87], next: 87), cursor: _id(89));
      r.queue.add(_page([94, 93], next: 93));
      await r.fetch();
      expect(log.rows, hasLength(6));
      expect(log.reliable, isFalse);
      expect(log.next, _id(93));
      r.queue.add(_page([92, 91, 90], next: 90));
      await r.fetch(older: true);
      expect(log.rows, hasLength(8));
      expect(log.reliable, isTrue);
      expect(log.next, _id(87));
      r.queue.add(_page([95, 94, 93], next: 93));
      await r.fetch();
      expect(log.rows, hasLength(9));
      expect(log.next, _id(87));
    },
  );

  test(
    'Confirmed rows cannot be promoted by a later tip if they disappeared',
    () {
      log.accept(_page([102, 100, 99], tip: 100, next: 99));
      expect(log.rows[_key(102)]!.depth(log.tip), 0);
      log.accept(_page([103, 100], tip: 104, next: 100));
      expect(log.rows.containsKey(_key(102)), isFalse);
      expect(log.rows.containsKey(_key(99)), isTrue);
      expect(log.rows[_key(103)]!.depth(log.tip), 2);
      expect(log.next, _id(99));
    },
  );

  test('A partial refresh preserves finalized tail and prior nonzero date', () {
    log.accept(_page([100, 99, 98], next: 98));
    log.accept({
      ..._page([], ok: false),
      'rows': [_item(100, time: 0)],
    });
    expect(log.rows, hasLength(3));
    expect(log.rows[_key(100)]!.time, 1700000100);
    expect(log.reliable, isFalse);
    log.accept(_page([101, 100], next: 100));
    expect(log.next, _id(98));
    expect(log.rows, hasLength(4));
    expect(log.reliable, isTrue);
  });

  test('Malformed and looping continuations fail atomically', () {
    log.accept(_page([90], next: 90));
    log.accept(_page([89], next: 89), cursor: _id(90));
    for (final bad in [
      _page([88], next: 90),
      _page([87], next: 89),
      _page([87], next: 88, older: 87),
      {
        ..._page([]),
        'rows': [_item(90, delta: '500')],
      },
      {
        ..._page([]),
        'rows': [_item(88, delta: '18446744073709551616')],
      },
    ]) {
      expect(() => log.accept(bad, cursor: _id(89)), throwsFormatException);
      expect(log.rows, hasLength(2));
      expect(log.next, _id(89));
    }
  });

  test(
    'No overlapping fetches and no updates from a previous unlock',
    () async {
      final eventual = Completer<Object>();
      r.queue.add(eventual.future);
      final loading = r.fetch(auto: true);
      final joined = r.fetch();
      expect(r.requests, [null]);
      expect(log.busy, isTrue);
      r.active = false;
      eventual.complete(_page([90], next: 90));
      await Future.wait([loading, joined]);
      expect(r.changes, 1);
      expect(log.busy, isFalse);
      expect(log.rows, isEmpty);
    },
  );

  test(
    'Lamports stay exact across incoming, outgoing, fee-only and fee-offset receipts',
    () {
      for (final (delta, fee, display, outgoing) in [
        ('1', '0', '1', false),
        ('18446744073709551615', '0', '18446744073709551615', false),
        ('-5001', '5000', '1', true),
        ('-5000', '5000', '5000', true),
        ('-4999', '5000', '1', false),
        ('0', '5000', '5000', false),
        ('1', '5000', '5001', false),
      ]) {
        final m = Movement.decode(Asset.sol, _item(90, delta: delta, fee: fee));
        expect(m.displayAmount, BigInt.parse(display));
        expect(m.delta, BigInt.parse(delta));
        expect(m.outgoing, outgoing);
      }
      expect(Asset.sol.format(BigInt.one, places: 9), '0.000000001 SOL');
    },
  );

  test('SOL local and indexed IDs merge once and use exact wallet changes', () {
    log.accept(_page([90]));
    final record = NativeReservation(
      asset: Asset.sol,
      id: _id(90),
      cap: BigInt.zero,
      gasCap: null,
      nonce: null,
      amount: BigInt.one,
      fee: BigInt.from(5000),
      time: 1700000090,
    );
    final rows = reconcileActivity(
      PaymentLog.empty,
      [log],
      [record],
      (_, __) => NativeStatus.success,
    );
    expect(rows, hasLength(1));
    expect(rows.single.local, isFalse);
    expect(rows.single.delta, BigInt.one);
  });

  test(
    'Destination tag and sequence survive unverified receipt display and reject bad metadata',
    () {
      final data = {
        ..._item(90),
        'asset': 'XRP',
        'id': 'A' * 64,
        'tag': 0,
        'nonce': 12,
      };
      final m = Movement.decode(Asset.xrp, data).unverified();
      expect(m.tag, 0);
      expect(m.nonce, 12);
      expect(m.id, 'A' * 64);
      for (final invalid in [
        {...data, 'tag': -1},
        {...data, 'nonce': 0},
        {...data, 'nonce': 0x100000000},
        {...data, 'tag': '0'},
      ]) {
        expect(
          () => Movement.decode(Asset.xrp, invalid),
          throwsFormatException,
        );
      }
      expect(
        () => Movement.decode(Asset.sol, {..._item(1), 'tag': 0}),
        throwsFormatException,
      );
    },
  );
  test(
    'Joined views receive each page and the final idle state without restarting',
    () async {
      final first = Completer<Object>();
      final second = Completer<Object>();
      r.queue.addAll([first.future, second.future]);
      final owner = r.fetch(auto: true);
      final updates = <(int, bool)>[];
      var done = false;
      final joined = log.load(
        read: (_) async => throw StateError('Unexpected duplicate read'),
        active: () => true,
        changed: () => updates.add((log.rows.length, log.busy)),
        cutoff: 0,
      );
      unawaited(
        joined.then((_) {
          done = true;
        }),
      );
      expect(identical(joined, owner), isTrue);
      first.complete(_page([100], next: 100));
      await Future<void>.delayed(Duration.zero);
      expect(r.requests, [null, _id(100)]);
      expect(done, isFalse);
      expect(updates, [(1, true)]);
      second.complete(_page([99]));
      await Future.wait([owner, joined]);
      expect(updates, [(1, true), (2, true), (2, false)]);
      expect(r.changes, 4);
      expect(done, isTrue);
    },
  );

  test(
    'Closing the original view cannot suppress a replacement view’s receipt',
    () async {
      final page = Completer<Object>();
      r.queue.add(page.future);
      final original = r.fetch();
      r.active = false;
      var paints = 0;
      final replacement = log.load(
        read: (_) async => throw StateError('Unexpected duplicate read'),
        active: () => true,
        changed: () => paints++,
        cutoff: 0,
      );
      page.complete(_page([100]));
      await Future.wait([original, replacement]);
      expect(paints, 2);
      expect(r.changes, 1);
      expect(log.reliable, isTrue);
      expect(log.rows.keys, [_key(100)]);
    },
  );

  test(
    'Same online session keeps the completed result while no view is mounted',
    () async {
      final page = Completer<Object>();
      var mounted = true;
      var visible = 0;
      final loading = log.load(
        read: (_) => page.future,
        active: () => true,
        changed: () {
          if (mounted) visible++;
        },
        cutoff: 0,
      );
      mounted = false;
      page.complete(_page([100]));
      await loading;
      expect(log.rows.keys, [_key(100)]);
      expect(visible, 1);
      expect(log.busy, isFalse);
    },
  );

  testWidgets('A failed SOL head gets one paced retry and no more', (t) async {
    r.queue.addAll([
      Exception('throttle'),
      Exception('still throttled'),
      _page([100]),
    ]);
    final loading = r.fetch(auto: true);
    await t.pump();
    expect(log.unavailable, isTrue);
    await t.pump(const Duration(milliseconds: 999));
    expect(r.requests, [null]);
    await t.pump(const Duration(milliseconds: 1));
    await loading;
    expect(r.requests, [null, null]);
    expect(log.unavailable, isTrue);
    expect(log.canLoadMore, isTrue);
    await r.fetch(older: true);
    expect(log.rows.keys, [_key(100)]);
    expect(log.reliable, isTrue);
  });

  testWidgets(
    'An empty partial SOL page resumes at the verified boundary only',
    (t) async {
      r.queue.addAll([
        _page([], next: 99, older: 91, ok: false),
        _page([97, 96]),
      ]);
      final loading = r.fetch(auto: true);
      await t.pump();
      expect(log.reliable, isFalse);
      await t.pump(const Duration(seconds: 1));
      await loading;
      expect(r.requests, [null, _id(99)]);
      expect(log.reliable, isTrue);
      expect(log.rows.keys, [_key(97), _key(96)]);
    },
  );

  testWidgets('Lock cancels the empty-head retry and late platform replies', (
    t,
  ) async {
    r.queue.addAll([
      _page([], ok: false),
      _page([99]),
    ]);
    final waiting = r.fetch(auto: true);
    await t.pump();
    log.cancelLoad();
    await t.pump();
    await waiting;
    await t.pump(const Duration(seconds: 2));
    expect(r.requests, [null]);
    expect(log.rows, isEmpty);
    final page = Completer<Object>();
    r.queue
      ..clear()
      ..add(page.future);
    final loading = r.fetch(auto: true);
    log.cancelLoad();
    await t.pump();
    await loading;
    page.complete(_page([101]));
    await t.pump();
    expect(log.rows, isEmpty);
    expect(log.busy, isFalse);
  });

  testWidgets(
    'A contradictory empty refresh cannot erase or verify a known finalized history',
    (t) async {
      log.accept(_page([101, 100], next: 100));
      r.queue.addAll([_page([]), _page([])]);
      final loading = r.fetch();
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await loading;
      expect(log.rows.keys, [_key(101), _key(100)]);
      expect(log.next, _id(100));
      expect(log.reliable, isFalse);
      expect(log.unavailable, isTrue);
    },
  );

  test(
    'A partial refresh retains confirmed-only rows without silently finalizing them',
    () {
      log.accept(_page([102, 100], tip: 100));
      log.accept(_page([100], tip: 110, ok: false));
      final last = log.rows[_key(102)]!;
      expect(last.missing, isTrue);
      expect(last.depth(log.tip), 0);
      log.accept(_page([102, 100], tip: 111));
      expect(log.rows[_key(102)]!.depth(log.tip), 10);
      expect(log.reliable, isTrue);
    },
  );

  test('A non-Solana head does not retry or join a busy read', () async {
    final other = NetworkLog(Asset.xrp);
    var calls = 0;
    final page = Completer<Object>();
    Future<void> load() => other.load(
      active: () => true,
      changed: () {},
      cutoff: 0,
      read: (_) async {
        calls++;
        return page.future;
      },
    );
    final loading = load();
    await load();
    page.completeError(Exception('offline'));
    await loading;
    expect(calls, 1);
    expect(other.unavailable, isTrue);
    expect(other.busy, isFalse);
  });
  String hash(int height) => '0x${height.toRadixString(16).padLeft(64, '0')}';
  Map<String, Object?> eth(
    List<int> heights, {
    bool complete = true,
    String? next,
    int tip = 500,
    bool paired = false,
    String amount = '1',
  }) => {
    'tip': tip,
    'complete': complete,
    'next': next,
    'rows': [
      for (final h in heights)
        for (final symbol in ['ETH', if (paired) 'USDT'])
          {
            'asset': symbol,
            'id': hash(h),
            'time': 1610000000 + h,
            'height': h,
            'delta': paired && symbol == 'ETH' ? '-4' : amount,
            'fee': paired && symbol == 'ETH' ? '4' : '0',
            'failed': false,
          },
    ],
  };

  test(
    'ETH pages load beyond the selected chart and count distinct hashes, not paired gas rows',
    () async {
      final log = NetworkLog(Asset.eth);
      final calls = <String?>[];
      final queue = [
        for (int i = 100; i > 76; i -= 6)
          eth(
            List.generate(6, (j) => i - j),
            next: 'ETH.${i - 6}',
            paired: true,
          ),
      ];
      await log.load(
        active: () => true,
        changed: () {},
        cutoff: 1800000000,
        auto: true,
        read: (cursor) async {
          calls.add(cursor);
          return queue.removeAt(0);
        },
      );
      expect(calls, [null, 'ETH.94', 'ETH.88', 'ETH.82']);
      expect(log.next, 'ETH.76');
      expect(log.reliable, isTrue);
      expect(log.rows.length, 48);
      expect(filteredRows(log.rows.values.toList(), null), hasLength(24));
      expect(filteredRows(log.rows.values.toList(), Asset.eth), hasLength(24));
      expect(filteredRows(log.rows.values.toList(), Asset.usdt), hasLength(24));
    },
  );

  testWidgets(
    'ETH retries an interrupted second page using its exact block and hash before loading older receipts',
    (t) async {
      final log = NetworkLog(Asset.eth);
      final calls = <String?>[];
      final after = 'ETH.99.${hash(99)}';
      final queue = [
        eth([100], next: after),
        eth([99, 97], next: 'ETH.96', complete: false),
        eth([99, 98, 97], next: 'ETH.96'),
        eth([96]),
      ];
      final job = log.load(
        active: () => true,
        changed: () {},
        cutoff: 1800000000,
        auto: true,
        read: (cursor) async {
          calls.add(cursor);
          return queue.removeAt(0);
        },
      );
      await t.pump();
      expect(calls, [null, after]);
      expect(log.reliable, isFalse);
      expect(log.next, after);
      await t.pump(const Duration(milliseconds: 999));
      expect(calls, hasLength(2));
      await t.pump(const Duration(milliseconds: 1));
      await job;
      expect(calls, [null, after, after, 'ETH.96']);
      expect(log.rows.length, 5);
      expect(log.reliable, isTrue);
      expect(log.canLoadMore, isFalse);
    },
  );

  test(
    'ETH can keep browsing beyond a gap without extending the chart or losing its retry',
    () {
      final log = NetworkLog(Asset.eth);
      log.accept(eth([100, 98], complete: false, next: 'ETH.97'));
      expect(log.canSkipGap, isTrue);
      log.accept(eth([97, 96], next: 'ETH.95'), cursor: 'ETH.97');
      log.accept(eth([95, 94]), cursor: 'ETH.95');
      expect(log.next, isNull);
      expect(log.retrying, isTrue);
      expect(log.canSkipGap, isFalse);
      expect(log.rows, hasLength(6));
      expect(
        chartStart(
          today: 20000,
          rows: log.rows.values.toList(),
          observed: {
            for (final a in Asset.values)
              a: a == Asset.eth ? BigInt.from(6) : BigInt.zero,
          },
          logs: [log],
          bitcoinReady: true,
        ),
        isNull,
      );
      log.accept(eth([100, 99, 98], next: 'ETH.97'));
      expect(log.reliable, isTrue);
      expect(log.rows, hasLength(7));
      expect(log.next, isNull);
      expect(log.retrying, isFalse);
    },
  );

  test(
    'An ETH refresh cannot regress the tip, erase a finalized tail, or confirm a missing pending transfer',
    () {
      final log = NetworkLog(Asset.eth);
      log.accept(eth([102, 100, 99], tip: 100, next: 'ETH.98'));
      expect(() => log.accept(eth([98], tip: 99)), throwsFormatException);
      expect(() => log.accept(eth([], tip: 103)), throwsFormatException);
      log.accept(eth([105], tip: 104, next: 'ETH.104', complete: false));
      expect(log.rows['ETH:${hash(102)}']!.missing, isTrue);
      expect(log.rows['ETH:${hash(102)}']!.depth(log.tip), 0);
      expect(log.rows, hasLength(4));
      expect(log.reliable, isFalse);
      log.accept(eth([105, 104, 100], tip: 105, next: 'ETH.99'));
      expect(log.rows.containsKey('ETH:${hash(102)}'), isFalse);
      expect(log.rows.containsKey('ETH:${hash(99)}'), isTrue);
      expect(log.next, 'ETH.98');
      expect(log.reliable, isTrue);
    },
  );

  test(
    'A complete trace may refine a provisional ETH amount but conflicting finalized results fail atomically',
    () {
      final log = NetworkLog(Asset.eth);
      log.accept(eth([90], complete: false));
      log.accept(eth([90], amount: '12'));
      final key = 'ETH:${hash(90)}';
      expect(log.rows[key]!.delta, BigInt.from(12));
      log.accept(eth([90], complete: false));
      expect(log.rows[key]!.delta, BigInt.from(12));
      expect(
        () => log.accept(eth([91, 90], amount: '99')),
        throwsFormatException,
      );
      expect(log.rows, hasLength(1));
      expect(log.rows[key]!.delta, BigInt.from(12));
    },
  );

  test(
    'Malformed ETH continuations, duplicate IDs and cursor loops never advance a page',
    () {
      final log = NetworkLog(Asset.eth);
      log.accept(eth([100], next: 'ETH.99'));
      log.accept(eth([99], next: 'ETH.98'), cursor: 'ETH.99');
      for (final bad in [
        eth([98], next: 'ETH.99'),
        eth([98], next: 'ETH.99', complete: false),
        eth([98, 98]),
        {
          ...eth([98]),
          'older': 'unexpected',
        },
      ]) {
        expect(() => log.accept(bad, cursor: 'ETH.98'), throwsFormatException);
        expect(log.rows, hasLength(2));
        expect(log.next, 'ETH.98');
      }
    },
  );

  testWidgets('Lock cancels ETH backoff and blocks late page publication', (
    t,
  ) async {
    final log = NetworkLog(Asset.eth);
    int calls = 0;
    final job = log.load(
      read: (cursor) async {
        calls++;
        return eth([], complete: false);
      },
      active: () => true,
      changed: () {},
      cutoff: 0,
      auto: true,
    );
    await t.pump();
    log.cancelLoad();
    await t.pump(const Duration(seconds: 2));
    await job;
    expect(calls, 1);
    final latePage = Completer<Object>();
    final other = log.load(
      read: (_) => latePage.future,
      active: () => true,
      changed: () {},
      cutoff: 0,
    );
    log.cancelLoad();
    await t.pump();
    await other;
    latePage.complete(eth([100]));
    await t.pump();
    expect(log.rows, isEmpty);
  });

  test(
    'Refreshing ETH must reread pending rows beyond the initial page before confirming them',
    () {
      final log = NetworkLog(Asset.eth);
      log.accept(eth([107, 106], tip: 100, next: 'ETH.105'));
      log.accept(eth([105, 104, 100], tip: 100), cursor: 'ETH.105');
      expect(log.rows['ETH:${hash(105)}']!.depth(log.tip), 0);
      log.accept(eth([107, 106], tip: 109, next: 'ETH.105'));
      final old = log.rows['ETH:${hash(105)}']!;
      expect(old.missing, isTrue);
      expect(old.depth(log.tip), 0);
      expect(log.next, 'ETH.105');
      expect(log.reliable, isFalse);
      log.accept(eth([105, 100], tip: 109), cursor: 'ETH.105');
      expect(log.rows['ETH:${hash(105)}']!.depth(log.tip), 5);
      expect(log.rows.containsKey('ETH:${hash(104)}'), isFalse);
      expect(log.reliable, isTrue);
    },
  );

  test(
    'An unchanged ETH head resumes a deep repair without confirming unseen rows',
    () {
      final log = NetworkLog(Asset.eth);
      log.accept(eth([100, 99], tip: 90, next: 'ETH.98'));
      log.accept(eth([98, 97], tip: 90, next: 'ETH.96'), cursor: 'ETH.98');
      log.accept(eth([96, 89], tip: 90), cursor: 'ETH.96');
      log.accept(eth([100, 99], tip: 100, next: 'ETH.98'));
      log.accept(eth([98, 97], tip: 100, next: 'ETH.96'), cursor: 'ETH.98');
      expect(log.next, 'ETH.96');
      log.accept(eth([100, 99], tip: 101, next: 'ETH.98'));
      expect(log.next, 'ETH.96');
      expect(log.reliable, isFalse);
      expect(log.rows['ETH:${hash(96)}']!.missing, isTrue);
      expect(log.rows['ETH:${hash(96)}']!.depth(log.tip), 0);
      log.accept(eth([89], tip: 101, complete: false), cursor: 'ETH.96');
      log.accept(eth([100, 99], tip: 101, next: 'ETH.98'));
      expect(log.next, 'ETH.96');
      expect(log.reliable, isFalse);
      log.accept(eth([96, 89], tip: 101), cursor: 'ETH.96');
      expect(log.rows['ETH:${hash(96)}']!.depth(log.tip), 6);
      expect(log.reliable, isTrue);
      expect(log.rows, hasLength(6));
    },
  );

  test(
    'Truncated ETH refresh preserves both payments and retries instead of declaring the gap complete',
    () {
      final history = NetworkLog(Asset.eth);
      history.accept(eth([90]));
      history.accept(eth([100]));
      expect(history.rows, hasLength(2));
      expect(history.reliable, isFalse);
      expect(history.retrying, isTrue);
      history.accept(eth([100, 90]));
      expect(history.reliable, isTrue);
      final version = history.revision;
      history.accept(eth([100, 90], tip: 510));
      expect(history.revision, version);
      expect(history.tip, 510);
    },
  );
}
