import 'dart:async';
import 'dart:convert';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/native_session.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/portfolio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('test.coinsnug.native.holds');
const _addresses = {
  Asset.eth: 'ether',
  Asset.usdt: 'ether',
  Asset.bnb: 'ether',
  Asset.sol: 'solana',
  Asset.xrp: 'xrp',
};

String _id(Asset a) => switch (a) {
  Asset.sol => '1' * 88,
  Asset.xrp => 'F' * 64,
  _ => '0x${'ab' * 32}',
};

NativePlan _plan(
  Asset a, {
  int? before,
  int? gas,
  int nonce = 1,
  int amount = 300,
}) => NativePlan(
  asset: a,
  from: _addresses[a]!,
  to: 'recipient',
  amount: BigInt.from(amount),
  nonce: a == Asset.sol ? null : nonce,
  fee: BigInt.from(7),
  balanceBefore: before == null ? null : BigInt.from(before),
  feeBalanceBefore: gas == null ? null : BigInt.from(gas),
);

/// Scripted reads only. A status check must never sign or rebroadcast.
class _Network implements NativeService, TokenPayments {
  @override
  Future<NativeStatus> tokenStatus(NativeReservation hold, String from) =>
      status(hold.asset, hold.id, sender: from);
  final balances = {for (final a in _addresses.keys) a: BigInt.from(1000)};
  final reads = <Asset>[];
  final lookups = <(Asset, String, String?)>[];
  final delayed = <Asset, Completer<BigInt>>{};
  Completer<NativeStatus>? checking;
  final statuses = <String, NativeStatus>{};
  NativeStatus? receipt = NativeStatus.unknown;
  bool offline = false;
  int broadcasts = 0;

  @override
  Future<BigInt> balance(Asset a, String address) async {
    reads.add(a);
    if (offline) throw TimeoutException('unavailable');
    final wait = delayed.remove(a);
    if (wait != null) return wait.future;
    return balances[a]!;
  }

  @override
  Future<NativeStatus> status(Asset a, String id, {String? sender}) async {
    lookups.add((a, id, sender));
    final wait = checking;
    if (wait != null) {
      checking = null;
      return wait.future;
    }
    if (offline || receipt == null) throw TimeoutException('unavailable');
    return statuses[id] ?? receipt!;
  }

  @override
  Future<void> broadcast(Asset asset, NativeWire wire) async {
    broadcasts++;
    throw StateError('Unexpected submission');
  }

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Wallet {
  _Wallet() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      NativeSession.observation,
      (call) async => call.method == 'bindAccounts',
    );
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'readActivity' && call.arguments == 'owner') {
        activityReads++;
        final delayed = readingActivity;
        if (delayed != null) return delayed.future;
        return activity;
      }
      if (call.method == 'writeActivity') {
        final args = call.arguments as Map;
        if (args['owner'] != 'owner' || args['data'] is! String) return false;
        activityWrites++;
        activity = args['data'] as String;
        return true;
      }
      if (call.method == 'readTokens')
        return tokens.map((t) => t.toMap()).toList();
      if (call.method == 'readNativeHolds' && call.arguments == 'owner') {
        return Map.of(holds);
      }
      if (call.method != 'replaceNativeHold') throw StateError(call.method);
      final [owner, asset, old, next] = (call.arguments as List).cast<String>();
      if (owner != 'owner' || (holds[asset] ?? '') != old || reject)
        return false;
      if (next.isEmpty) {
        holds.remove(asset);
      } else {
        holds[asset] = next;
      }
      return true;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(_channel, null);
      messenger.setMockMethodCallHandler(NativeSession.observation, null);
      expect(net.broadcasts, 0);
    });
  }
  final tokens = <WatchedToken>[];
  final net = _Network();
  final holds = <String, String>{};
  String? activity;
  Completer<String?>? readingActivity;
  int activityReads = 0, activityWrites = 0;
  bool reject = false;
  int changes = 0;

  NativeSession create() {
    final session = NativeSession(
      'owner',
      _addresses,
      _channel,
      () => net,
      () => changes++,
    );
    addTearDown(session.close);
    return session;
  }

  Future<NativeSession> open() async {
    final s = create();
    await s.restore();
    s.online();
    await Future<void>.delayed(Duration.zero);
    return s;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final a in [Asset.eth, Asset.bnb, Asset.xrp, Asset.sol]) {
    test(
      '${a.symbol} token reservations survive relock and debit only the network cost in native units',
      () async {
        final w = _Wallet();
        final t = WatchedToken.parse(
          network: a,
          address: switch (a) {
            Asset.xrp => 'rMwjYedjc7qqtKYVLiAccJSmCwih4LnE2q',
            Asset.sol => 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v',
            _ => '0x1111111111111111111111111111111111111111',
          },
          symbol: 'LOCAL',
          currency: a == Asset.xrp ? 'A|B' : '',
        );
        w.tokens.add(t);
        final s = await w.open();
        await s.watch.load();
        s.watch.online(_Reads());
        await s.watch.refresh();
        final type = s.watch.spec(t)!;
        final to = switch (a) {
          Asset.xrp => 'rHb9CJAWyB4rj91VRWn96DkukG4bwdtyTh',
          Asset.sol => '5Pobwp6d9ihN9Nz38f87gVCEBFMgipFiSM2VtUhVit6w',
          _ => '0x2222222222222222222222222222222222222222',
        };
        NativePlan plan(int nonce) => NativePlan(
          asset: a,
          token: type,
          from: _addresses[a]!,
          to: to,
          amount: type.parseAmount('2.375'),
          nonce: a == Asset.sol ? null : nonce,
          tag: a == Asset.xrp ? 0 : null,
          fee: BigInt.from(7),
          balanceBefore: type.parseAmount('10'),
          feeBalanceBefore: BigInt.from(1000),
          rent: a == Asset.sol ? BigInt.from(3) : null,
        );
        await s.reserve(plan(1), _id(a));
        expect(s.watch.reading(t)!.amount, '7.625');
        s.finishAttempt(a);
        expect(s.pendingCount(a), 0);
        expect(s.watch.pendingCount(t), 1);
        expect(s.balance(a), BigInt.from(a == Asset.sol ? 990 : 993));
        if (a != Asset.sol)
          await expectLater(
            s.reserve(plan(1), '0x${'f' * 64}'),
            throwsA(isA<NativeError>()),
          );
        final second = a == Asset.sol
            ? '2' * 86
            : a == Asset.xrp
            ? 'B' * 64
            : '0x${'f' * 64}';
        await s.reserve(plan(2), second);
        s.finishAttempt(a);
        expect(s.watch.pendingCount(t), 2);
        expect(s.watch.reading(t)!.amount, '5.25');
        expect(s.balance(a), BigInt.from(a == Asset.sol ? 980 : 986));
        final rows = ledgerRows(PaymentLog.empty, [], s);
        expect(rows.length, 2);
        expect(rows.first.format(rows.first.displayAmount!), '2.375 LOCAL');
        expect(filteredRows(rows, a), isEmpty);
        expect(filteredRows(rows, null, outgoing: true), hasLength(2));
        s.close();
        final fresh = await w.open();
        await fresh.watch.load();
        fresh.watch.online(_Reads());
        await fresh.watch.refresh();
        expect(fresh.watch.reading(t)!.amount, '5.25');
        expect(fresh.pending.last.token!.id, t.id);
        expect(fresh.pending.last.to, to);
        expect(fresh.pending.last.tag, a == Asset.xrp ? 0 : null);
        expect(fresh.balance(a), BigInt.from(a == Asset.sol ? 980 : 986));
        await expectLater(fresh.watch.remove(t), throwsA(isA<NativeError>()));
        if (a == Asset.sol) {
          w.net.statuses[second] = NativeStatus.success;
          expect(await fresh.checkStatus(a, id: second), NativeStatus.success);
          await fresh.watch.refresh();
          expect(fresh.watch.reading(t)!.amount, '5.25');
          expect(fresh.balance(a), BigInt.from(980));
        }
      },
    );
  }

  for (final a in _addresses.keys) {
    test(
      '${a.symbol} reserves amount and fee once, including after a lost reply and restart',
      () async {
        final w = _Wallet();
        final s = await w.open();
        final token = a == Asset.usdt;
        final cap = BigInt.from(token ? 700 : 693);
        final before = w.changes;
        await s.reserve(_plan(a), _id(a));
        expect(w.changes, greaterThan(before));
        final fields = w.holds[a.symbol]!.split(':');
        expect(fields.take(6), [
          _id(a),
          '$cap',
          token ? '993' : '-',
          a == Asset.sol ? '-' : '1',
          '300',
          '7',
        ]);
        expect(int.parse(fields[6]), greaterThan(0));
        expect(s.balance(a), cap);
        expect(s.result(a), (id: _id(a), status: NativeStatus.unknown));
        if (token) expect(s.balance(Asset.eth), BigInt.from(993));
        expect(await s.checkStatus(a), isNull);
        expect(w.net.lookups, isEmpty);
        // No submitted() call in the timeout path.
        s.finishAttempt(a);
        await s.refresh();
        expect(s.balance(a), cap);
        s.close();
        expect(s.result(a), isNull);
        expect(s.balance(a), isNull);
        final reopened = await w.open();
        expect(reopened.balance(a), cap);
        expect(reopened.result(a)?.id, _id(a));
        expect(w.net.lookups.last, (a, _id(a), _addresses[a]));
        if (token) expect(reopened.balance(Asset.eth), BigInt.from(993));
        // A latest block may already reflect the full debit, or be lower.
        w.net.balances[a] = cap;
        w.net.receipt = NativeStatus.pending;
        await reopened.refresh();
        expect(reopened.balance(a), cap);
        w.net.balances[a] = cap - BigInt.two;
        await reopened.refresh();
        expect(reopened.balance(a), cap - BigInt.two);
        // Incoming funds become visible only after the reservation clears.
        w.net.balances[a] = cap + BigInt.from(12);
        w.net.receipt = NativeStatus.success;
        await reopened.refresh();
        expect(reopened.balance(a), w.net.balances[a]);
        expect(reopened.held(a), isFalse);
        expect(reopened.result(a)?.status, NativeStatus.success);
        expect(w.holds, isEmpty);
      },
    );
  }

  String nextID(Asset a) => switch (a) {
    Asset.xrp => 'A' * 64,
    Asset.sol => '2' * 88,
    _ => '0x${'cd' * 32}',
  };
  Future<void> queue(NativeSession s, Asset a, {bool second = false}) async {
    final id = second ? nextID(a) : _id(a);
    await s.reserve(_plan(a, nonce: second ? 2 : 1), id);
    s.submitted(a, id);
    s.finishAttempt(a);
  }

  for (final a in _addresses.keys) {
    test(
      '${a.symbol} two sends survive unlock, reconcile separately and never debit twice',
      () async {
        final w = _Wallet();
        var s = await w.open();
        await queue(s, a);
        await queue(s, a, second: true);
        expect(s.pendingCount(a), 2);
        final available = BigInt.from(a == Asset.usdt ? 400 : 386);
        expect(s.balance(a), available);
        if (a == Asset.usdt) expect(s.balance(Asset.eth), BigInt.from(986));
        expect(w.holds[a.symbol]!.split('|'), hasLength(2));
        s.close();
        s = await w.open();
        expect(s.pendingCount(a), 2);
        expect(s.balance(a), available);
        w.net.balances[a] = BigInt.from(a == Asset.usdt ? 700 : 693);
        w.net.statuses[_id(a)] = NativeStatus.success;
        await s.refresh();
        expect(s.statusFor(a, _id(a)), NativeStatus.success);
        expect(s.pending.single.id, nextID(a));
        expect(s.balance(a), available);
        w.net.balances[a] = available;
        await s.refresh();
        expect(s.balance(a), available);
        w.net.statuses[nextID(a)] = NativeStatus.success;
        await s.refresh();
        expect(s.pendingCount(a), 0);
        expect(w.holds, isEmpty);
        expect(s.balance(a), available);
      },
    );
  }
  for (final success in [true, false]) {
    test(
      'SOL settles later signature first, persists residual debit (success $success)',
      () async {
        const a = Asset.sol;
        final w = _Wallet();
        final s = await w.open();
        await queue(s, a);
        await queue(s, a, second: true);
        w.net.balances[a] = BigInt.from(success ? 693 : 993);
        w.net.statuses[nextID(a)] = success
            ? NativeStatus.success
            : NativeStatus.failed;
        await s.refresh();
        expect(s.pending.single.id, _id(a));
        expect(s.balance(a), BigInt.from(success ? 386 : 686));
        s.close();
        final restored = await w.open();
        expect(restored.balance(a), BigInt.from(success ? 386 : 686));
        expect(restored.pending.single.id, _id(a));
      },
    );
  }
  test('ETH and USDT share gas and sequence with independent counts', () async {
    final w = _Wallet();
    final s = await w.open();
    await queue(s, Asset.eth);
    await expectLater(
      s.reserve(_plan(Asset.usdt), nextID(Asset.usdt)),
      throwsA(isA<NativeError>()),
    );
    await expectLater(
      s.reserve(_plan(Asset.usdt, nonce: 2), _id(Asset.eth)),
      throwsA(isA<NativeError>()),
    );
    await queue(s, Asset.usdt, second: true);
    expect(s.balance(Asset.eth), BigInt.from(686));
    expect(s.balance(Asset.usdt), BigInt.from(700));
    expect(s.pendingCount(Asset.eth), 1);
    expect(s.pendingCount(Asset.usdt), 1);
    w.net.receipt = NativeStatus.success;
    await s.refresh();
    expect(s.pending, isEmpty);
    expect(w.holds, isEmpty);
  });
  test(
    'Overspending and aborting a second send preserve the first payment',
    () async {
      const a = Asset.bnb;
      final w = _Wallet();
      final s = await w.open();
      await queue(s, a);
      final first = w.holds[a.symbol];
      await expectLater(
        s.reserve(_plan(a, nonce: 2, amount: 687), nextID(a)),
        throwsA(isA<NativeError>()),
      );
      await s.reserve(_plan(a, nonce: 2), nextID(a));
      await s.abandon(a, _id(a));
      expect(s.pendingCount(a), 2);
      await s.abandon(a, nextID(a));
      s.finishAttempt(a);
      expect(w.holds[a.symbol], first);
      expect(s.balance(a), BigInt.from(693));
      expect(s.pending.single.id, _id(a));
    },
  );
  test(
    'Two simultaneous receipts commit without losing either status',
    () async {
      const a = Asset.sol;
      final w = _Wallet();
      final s = await w.open();
      await queue(s, a);
      await queue(s, a, second: true);
      w.net.receipt = NativeStatus.success;
      w.net.balances[a] = BigInt.from(386);
      await Future.wait([
        s.checkStatus(a, id: nextID(a)),
        s.checkStatus(a, id: _id(a)),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(s.balance(a), BigInt.from(386));
      expect(w.holds, isEmpty);
      expect(s.pending, isEmpty);
    },
  );
  test(
    'USDT uses reviewed token and gas balances and restores both if never sent',
    () async {
      final w = _Wallet();
      final s = await w.open();
      await s.reserve(
        _plan(Asset.usdt, before: 300, gas: 1200),
        _id(Asset.usdt),
      );
      expect(s.balance(Asset.usdt), BigInt.zero);
      expect(s.balance(Asset.eth), BigInt.from(1193));
      expect(s.held(Asset.eth), isFalse);
      expect(s.held(Asset.bnb), isFalse);
      await expectLater(
        s.reserve(_plan(Asset.eth), _id(Asset.eth)),
        throwsA(isA<NativeError>()),
      );
      await s.abandon(Asset.usdt, 'wrong');
      expect(w.holds, isNotEmpty);
      await s.abandon(Asset.usdt, _id(Asset.usdt));
      s.finishAttempt(Asset.usdt);
      expect(w.holds, isEmpty);
      expect(s.balance(Asset.usdt), BigInt.from(300));
      expect(s.balance(Asset.eth), BigInt.from(1200));
      expect(s.result(Asset.usdt), isNull);
    },
  );

  test('USDT failure clears both caps and reads the actual ETH fee', () async {
    final w = _Wallet();
    final a = Asset.usdt;
    final s = await w.open();
    await s.reserve(_plan(a), _id(a));
    s.submitted(a, _id(a));
    s.finishAttempt(a);
    w.net.balances[Asset.eth] = BigInt.from(995);
    w.net.reads.clear();
    w.net.receipt = NativeStatus.failed;
    expect(await s.checkStatus(a), NativeStatus.failed);
    await Future<void>.delayed(Duration.zero);
    expect(w.net.reads, unorderedEquals([Asset.usdt, Asset.eth]));
    expect(s.balance(Asset.eth), BigInt.from(995));
    expect(s.balance(a), BigInt.from(1000));
    expect(s.held(Asset.eth), isFalse);
    expect(w.holds, isEmpty);
  });

  test(
    'manual status distinguishes missing, unavailable and pending receipts',
    () async {
      final w = _Wallet();
      final a = Asset.bnb;
      final s = await w.open();
      await s.reserve(_plan(a), _id(a));
      s.submitted(a, _id(a));
      await s.abandon(a, _id(a));
      expect(w.holds, isNotEmpty);
      s.finishAttempt(a);
      expect(await s.checkStatus(a), NativeStatus.unknown);
      expect(s.result(a)?.status, NativeStatus.pending);
      w.net.receipt = null;
      expect(await s.checkStatus(a), isNull);
      expect(s.held(a), isTrue);
      w.net.receipt = NativeStatus.pending;
      expect(await s.checkStatus(a), NativeStatus.pending);
      expect(w.net.lookups, List.filled(3, (a, _id(a), _addresses[a])));
      expect(s.balance(a), BigInt.from(693));
    },
  );

  for (final autoFinal in [false, true]) {
    test(
      'manual checks join repeated taps after an active poll (final: $autoFinal)',
      () async {
        final w = _Wallet();
        final a = Asset.sol;
        final s = await w.open();
        await s.reserve(_plan(a), _id(a));
        s.finishAttempt(a);
        final wait = w.net.checking = Completer<NativeStatus>();
        final poll = s.refresh();
        final one = s.checkStatus(a);
        final two = s.checkStatus(a);
        expect(w.net.lookups, hasLength(1));
        w.net.receipt = NativeStatus.success;
        wait.complete(autoFinal ? NativeStatus.success : NativeStatus.unknown);
        await poll;
        expect(await one, NativeStatus.success);
        expect(await two, NativeStatus.success);
        expect(w.net.lookups, hasLength(autoFinal ? 1 : 2));
        expect(w.holds, isEmpty);
        expect(await s.checkStatus(a), isNull);
      },
    );
  }

  test(
    'stale balance successes and errors cannot replace a newer reservation or final balances',
    () async {
      final w = _Wallet();
      final a = Asset.usdt;
      final s = await w.open();
      final early = w.net.delayed[a] = Completer<BigInt>();
      final gas = w.net.delayed[Asset.eth] = Completer<BigInt>();
      final old = s.refresh();
      await s.reserve(_plan(a), _id(a));
      s.finishAttempt(a);
      early.complete(BigInt.zero);
      gas.completeError(TimeoutException('expired'));
      await old;
      expect(s.balance(a), BigInt.from(700));
      expect(s.balance(Asset.eth), BigInt.from(993));
      final pending = w.net.delayed[Asset.eth] = Completer<BigInt>();
      final refresh = s.refresh();
      await Future<void>.delayed(Duration.zero);
      w.net.balances[Asset.eth] = BigInt.from(997);
      w.net.receipt = NativeStatus.success;
      expect(await s.checkStatus(a), NativeStatus.success);
      pending.complete(BigInt.zero);
      await refresh;
      expect(s.balance(Asset.eth), BigInt.from(997));
      expect(s.held(a), isFalse);
    },
  );

  test(
    'offline restore and lock reveal no caps or IDs and ignore delayed responses',
    () async {
      final w = _Wallet();
      final a = Asset.eth;
      w.holds[a.symbol] = '${_id(a)}:999';
      final s = w.create();
      await s.restore();
      expect(s.balance(a), isNull);
      expect(s.result(a), isNull);
      expect(await s.checkStatus(a), isNull);
      expect(w.net.lookups, isEmpty);
      final wait = w.net.checking = Completer<NativeStatus>();
      s.online();
      final checked = s.checkStatus(a);
      s.close();
      final prior = w.changes;
      wait.complete(NativeStatus.success);
      expect(await checked, isNull);
      expect(s.balance(a), isNull);
      expect(s.result(a), isNull);
      expect(w.holds, isNotEmpty);
      expect(w.changes, prior);
      expect(w.net.lookups, hasLength(1));
    },
  );

  test(
    'storage errors keep uncertain payments held and block new sends',
    () async {
      final w = _Wallet();
      final a = Asset.xrp;
      final s = await w.open();
      await s.reserve(_plan(a), _id(a));
      s.finishAttempt(a);
      w.net.receipt = NativeStatus.success;
      w.reject = true;
      expect(await s.checkStatus(a), isNull);
      expect(s.ready, isFalse);
      expect(s.held(a), isTrue);
      expect(s.balance(a), BigInt.from(693));
      expect(w.holds, isNotEmpty);
      await expectLater(
        s.reserve(_plan(Asset.sol), _id(Asset.sol)),
        throwsA(isA<NativeError>()),
      );
    },
  );

  test(
    'legacy ID-only holds still reconcile using the original value',
    () async {
      final w = _Wallet();
      final a = Asset.bnb;
      w.holds[a.symbol] = _id(a);
      final s = await w.open();
      expect(s.balance(a), BigInt.from(1000));
      expect(s.legacy(a), isTrue);
      w.net.receipt = NativeStatus.success;
      await s.refresh();
      expect(w.holds, isEmpty);
      expect(s.result(a)?.id, _id(a));
    },
  );

  test('invalid stored caps fail closed without partial restore', () async {
    final w = _Wallet();
    final a = Asset.usdt;
    w.holds['XRP'] = _id(Asset.xrp);
    for (final invalid in [
      '0',
      '1:',
      '01:3',
      '1:-2',
      '1:0:0',
      '1:${BigInt.one << 256}',
    ]) {
      w.holds[a.symbol] = '${_id(a)}:$invalid';
      final s = w.create();
      await expectLater(s.restore(), throwsFormatException);
      expect(s.ready, isFalse);
      expect(s.held(Asset.xrp), isFalse);
    }
  });

  testWidgets(
    'a lost reply keeps a recent deduction without extending its lifetime',
    (t) async {
      final w = _Wallet();
      final a = Asset.sol;
      final s = w.create();
      await s.restore();
      s.online();
      await t.pump();
      await s.reserve(_plan(a), _id(a));
      s.finishAttempt(a);
      w.net.offline = true;
      await s.refresh();
      expect(s.balance(a), BigInt.from(693));
      await t.pump(const Duration(seconds: 91));
      expect(s.balance(a), isNull);
      expect(s.held(a), isTrue);
      s.close();
    },
  );
  group('Session activity cache', () {
    final issued = WatchedToken.parse(
      network: Asset.xrp,
      address: 'rMwjYedjc7qqtKYVLiAccJSmCwih4LnE2q',
      symbol: 'LOCAL',
      currency: 'USD',
    );
    Movement row(
      Asset asset, {
      int height = 90,
      TokenSpec? token,
      BigInt? delta,
    }) => Movement(
      asset: asset,
      token: token,
      id: _id(asset),
      height: height,
      time: 1750000000,
      delta: delta ?? BigInt.parse('9007199254740993'),
      fee: asset == Asset.eth ? BigInt.from(7) : BigInt.zero,
      nonce: asset == Asset.eth ? 0 : null,
      tag: asset == Asset.xrp ? 0xffffffff : null,
      peer: 'recipient',
    );
    Map<String, Object?> page(
      List<Movement> rows, {
      int tip = 100,
      bool complete = true,
    }) => {
      'tip': tip,
      'complete': complete,
      'rows': rows.map((m) => m.snapshot()).toList(),
    };
    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test(
      'ETH settlement saves actual gas and amount without an Activity visit',
      () async {
        final w = _Wallet();
        final id = _id(Asset.eth);
        w.holds['ETH'] = id;
        final from = '0x${'1' * 40}', to = '0x${'2' * 40}';
        final hash = '0x${'c' * 64}';
        final transaction = {
          'from': from,
          'to': to,
          'blockNumber': '0x9',
          'blockHash': hash,
          'transactionIndex': '0x0',
        };
        final methods = <String>[];
        final rpc = NativeRpc(
          post: (_, request) async {
            final method = request['method'] as String;
            methods.add(method);
            return {
              'jsonrpc': '2.0',
              'id': request['id'],
              'result': switch (method) {
                'eth_chainId' => '0x1',
                'eth_getBalance' => '0x10',
                'eth_blockNumber' => '0xa',
                'eth_getTransactionByHash' => {
                  ...transaction,
                  'hash': id,
                  'chainId': '0x1',
                  'nonce': '0x7',
                  'value': '0x64',
                },
                'eth_getTransactionReceipt' => {
                  ...transaction,
                  'transactionHash': id,
                  'status': '0x1',
                  'gasUsed': '0x5208',
                  'effectiveGasPrice': '0x2',
                },
                'eth_getBlockByNumber' => {
                  'number': '0x9',
                  'hash': hash,
                  'timestamp': '0x6553f100',
                  'transactions': [id],
                },
                _ => null,
              },
            };
          },
        );
        final s = NativeSession(
          'owner',
          {Asset.eth: from, Asset.usdt: from},
          _channel,
          () => rpc,
          () {},
        );
        addTearDown(s.close);
        await s.restore();
        s.online();
        await settle();
        expect(w.holds, isEmpty);
        expect(s.statusFor(Asset.eth, id), NativeStatus.success);
        expect(s.ethLog.hasSnapshot, isFalse);
        expect(w.activityWrites, 1);
        final saved = s.savedActivity.single;
        expect(saved.saved, isTrue);
        expect(saved.id, id);
        expect(saved.displayAmount, BigInt.from(100));
        expect(saved.fee, BigInt.from(42000));
        expect(saved.peer, to);
        expect(methods, isNot(contains('eth_sendRawTransaction')));
      },
    );

    test(
      'A finalized ETH receipt survives lock when the index missed the send',
      () async {
        final w = _Wallet();
        final s = await w.open();
        final m = row(Asset.eth, delta: BigInt.from(-307));
        await s.reserve(_plan(Asset.eth, nonce: 0), m.id);
        s.submitted(Asset.eth, m.id);
        s.finishAttempt(Asset.eth);
        s.rememberFinalizedEther(
          row(Asset.eth, delta: BigInt.from(-310)),
          finalizedTip: 90,
        );
        expect(s.savedActivity, isEmpty);
        s.rememberFinalizedEther(m, finalizedTip: 90);
        s.rememberFinalizedEther(m, finalizedTip: 91);
        await settle();
        expect(w.activityWrites, 1);
        expect(s.ethLog.hasSnapshot, isFalse);
        expect(s.balance(Asset.eth), BigInt.from(693));
        expect(s.pending.single.id, m.id);
        expect(s.statusFor(Asset.eth, m.id), NativeStatus.pending);
        w.net.receipt = NativeStatus.success;
        expect(await s.checkStatus(Asset.eth), NativeStatus.success);
        expect(s.pending, isEmpty);
        s.close();
        final reopened = await w.open();
        await reopened.loadActivity();
        reopened.ethLog.accept(page([]));
        List<Movement> list() =>
            ledgerRows(PaymentLog.empty, [reopened.ethLog], reopened);
        expect(list().single.sameFacts(m), isTrue);
        expect(list().single.saved, isTrue);
        expect(list().single.depth(500), 0);
        expect(reopened.statusFor(Asset.eth, m.id), isNull);
        reopened.ethLog.accept(page([m]));
        expect(list().single.saved, isFalse);
        expect(list().single.depth(100), 11);
      },
    );

    test(
      'ETH receipt cache rejects temporary, cross-asset and late observations',
      () async {
        final w = _Wallet();
        final s = await w.open();
        final m = row(Asset.eth);
        s.rememberFinalizedEther(m, finalizedTip: 89);
        for (final candidate in [
          row(Asset.bnb),
          row(Asset.usdt),
          row(Asset.eth, height: 0),
          row(Asset.eth, delta: -m.fee),
          row(
            Asset.eth,
            token: const TokenSpec(
              network: Asset.eth,
              address: '0x1111111111111111111111111111111111111111',
              symbol: 'LOCAL',
              decimals: 18,
            ),
          ),
          m.unverified(),
          Movement.decode(Asset.eth, m.snapshot(), saved: true),
        ]) {
          s.rememberFinalizedEther(candidate, finalizedTip: 100);
        }
        expect(s.savedActivity, isEmpty);
        s.close();
        s.rememberFinalizedEther(m, finalizedTip: 100);
        await settle();
        expect(w.activityWrites, 0);
      },
    );

    test(
      'A direct ETH receipt cannot overwrite an indexed net amount',
      () async {
        final w = _Wallet();
        final s = await w.open();
        final indexed = row(Asset.eth, delta: BigInt.from(-250));
        s.ethLog.accept(page([indexed]));
        await settle();
        s.rememberFinalizedEther(
          row(Asset.eth, delta: BigInt.from(-307)),
          finalizedTip: 100,
        );
        await settle();
        expect(s.savedActivity.single.sameFacts(indexed), isTrue);
        expect(w.activityWrites, 1);
      },
    );

    test(
      'reopening restores four networks, paired ETH and USDT, and exact issued units for display only',
      () async {
        final w = _Wallet()..tokens.add(issued);
        final session = await w.open();
        await session.watch.load();
        await session.loadActivity();
        final spec = session.watch.spec(issued)!;
        final amount = -spec.parseAmount('123456789012345.6');
        final custom = row(Asset.xrp, token: spec, delta: amount);
        final native = _addresses.keys.map((a) => row(a)).toList();
        final logs = NativeSession.historyNetworks.map(session.logFor).toList();
        expect(logs.toSet(), hasLength(4));
        expect(session.logFor(Asset.usdt), same(session.ethLog));
        expect(session.logFor(Asset.sol), same(session.solLog));
        for (final log in logs) {
          log.accept(
            page(native.where((m) => m.asset.feeAsset == log.network).toList()),
          );
        }
        session.tokenLog.sync([
          spec,
        ], (_, _) async => TokenPage(rows: [custom], tip: 100));
        await settle();
        expect(w.activityWrites, greaterThan(0));
        final contents = jsonDecode(w.activity!) as Map;
        expect(contents['owner'], 'owner');
        expect(contents['accounts'], {
          for (final network in NativeSession.historyNetworks)
            network.name: _addresses[network],
        });
        expect(contents['rows'], hasLength(6));
        expect(
          (contents['rows'] as List).singleWhere(
            (m) => m['contract'] != null,
          )['delta'],
          amount.toString(),
        );
        final writes = w.activityWrites;
        session.activityOffset = 351;
        session.activityDays = 90;
        session.activityFilter = Asset.xrp;
        session.close();
        expect(session.savedActivity, isEmpty);
        expect(session.tokenLog.rows, isEmpty);
        expect(session.activityOffset, 0);
        expect(session.activityDays, 30);
        expect(session.activityFilter, isNull);
        for (final log in logs) {
          expect(log.rows, isEmpty);
          expect(log.tip, 0);
          expect(log.next, isNull);
        }

        final reopened = await w.open();
        await Future.wait([reopened.loadActivity(), reopened.loadActivity()]);
        expect(w.activityReads, 2);
        expect(reopened.savedActivity.where((m) => m.token != null), isEmpty);
        await reopened.watch.load();
        final saved = {for (final m in reopened.savedActivity) m.key: m};
        expect(saved, hasLength(6));
        for (final before in [...native, custom]) {
          final after = saved[before.key]!;
          expect(after.saved, isTrue);
          expect(after.sameFacts(before), isTrue);
          expect(reopened.statusFor(after.asset, after.id), isNull);
          expect(reopened.balance(after.asset), BigInt.from(1000));
        }
        expect(
          saved[custom.key]!.format(amount.abs()),
          '123456789012345.6 LOCAL',
        );
        expect(reopened.pending, isEmpty);
        expect(reopened.tokenLog.coverage(spec), isNull);
        for (final network in NativeSession.historyNetworks) {
          expect(reopened.logFor(network).hasSnapshot, isFalse);
        }
        final timeline = ledgerRows(PaymentLog.empty, [
          reopened.ethLog,
        ], reopened);
        expect(timeline, hasLength(6));
        expect(timeline.every((m) => m.saved), isTrue);
        reopened.ethLog.accept(page([row(Asset.eth), row(Asset.usdt)]));
        await settle();
        final merged = ledgerRows(PaymentLog.empty, [
          reopened.ethLog,
        ], reopened);
        expect(merged, hasLength(6));
        expect(
          merged.where((m) => !m.saved).map((m) => m.asset),
          unorderedEquals([Asset.eth, Asset.usdt]),
        );
        expect(w.activityWrites, writes);
      },
    );

    test(
      'rejects wrong owners, account mismatches and duplicate rows without partial restore',
      () async {
        final w = _Wallet();
        final session = await w.open();
        session.ethLog.accept(page([row(Asset.eth), row(Asset.usdt)]));
        await settle();
        session.close();
        final data = jsonDecode(w.activity!) as Map<String, dynamic>;
        final raw = data['rows'] as List;
        final writes = w.activityWrites;
        for (final bad in [
          {...data, 'owner': 'different'},
          for (final a in NativeSession.historyNetworks)
            {
              ...data,
              'accounts': {...data['accounts'] as Map, a.name: 'different'},
            },
          {
            ...data,
            'rows': [...raw, raw.first],
          },
          {
            ...data,
            'rows': [
              ...raw,
              {...raw.first as Map, 'height': 0},
            ],
          },
        ]) {
          w.activity = jsonEncode(bad);
          final next = await w.open();
          await next.loadActivity();
          expect(next.savedActivity, isEmpty);
          next.close();
        }
        expect(w.activityWrites, writes);
      },
    );

    test(
      'pending, incomplete and duplicate native observations stay off disk until verified',
      () async {
        final w = _Wallet();
        final session = await w.open();
        await session.loadActivity();
        final m = row(Asset.bnb);
        final log = session.logFor(Asset.bnb);
        log.accept(page([m], tip: 89));
        await settle();
        expect(w.activityWrites, 0);
        log.accept(page([m], complete: false));
        expect(() => log.accept(page([m, m])), throwsFormatException);
        await settle();
        expect(session.savedActivity, isEmpty);
        expect(w.activityWrites, 0);
        log.accept(page([m]));
        await settle();
        expect(w.activityWrites, 1);
        expect(session.savedActivity.single.sameFacts(m), isTrue);
        expect(jsonDecode(w.activity!)['rows'], hasLength(1));
      },
    );

    test(
      'token pages require both uninterrupted coverage and finality before persistence',
      () async {
        final w = _Wallet()..tokens.add(issued);
        final session = await w.open();
        await session.loadActivity();
        await session.watch.load();
        final spec = session.watch.spec(issued)!;
        final m = row(Asset.xrp, token: spec);
        Future<void> update(int tip, {bool complete = true}) async {
          session.tokenLog.sync(
            [spec],
            (_, _) async => TokenPage(rows: [m], tip: tip, complete: complete),
            refresh: true,
          );
          await settle();
        }

        await update(89);
        expect(w.activityWrites, 0);
        await update(100, complete: false);
        expect(session.tokenLog.rows.single.sameFacts(m), isTrue);
        expect(w.activityWrites, 0);
        expect(session.savedActivity, isEmpty);
        await update(100);
        expect(w.activityWrites, 1);
        expect(session.savedActivity.single.sameFacts(m), isTrue);
        await update(101);
        expect(w.activityWrites, 1);
        session.close();
        w.tokens.clear();
        final reopened = await w.open();
        await reopened.loadActivity();
        await reopened.watch.load();
        await settle();
        expect(reopened.savedActivity, isEmpty);
        expect(jsonDecode(w.activity!)['rows'], isEmpty);
      },
    );

    test(
      'identical heads and advancing tips update depth without another disk write',
      () async {
        final w = _Wallet();
        final session = await w.open();
        final m = row(Asset.sol);
        final log = session.solLog;
        log.accept(page([m]));
        await settle();
        expect(w.activityWrites, 1);
        final last = w.activity;
        final revision = log.revision;
        for (final tip in [100, 101, 105]) {
          log.accept(page([m], tip: tip));
          await settle();
          expect(log.tip, tip);
          expect(log.revision, revision);
          expect(log.rows.values.single.depth(log.tip), tip - m.height + 1);
          expect(w.activityWrites, 1);
          expect(w.activity, last);
        }
      },
    );

    test(
      'a late cache read cannot repopulate a locked session or overwrite new observations',
      () async {
        final w = _Wallet();
        final first = await w.open();
        first.ethLog.accept(page([row(Asset.eth)]));
        await settle();
        first.close();
        final old = w.activity!;
        final held = w.readingActivity = Completer<String?>();
        final locked = await w.open();
        final opening = locked.loadActivity();
        await settle();
        locked.close();
        final changes = w.changes;
        held.complete(old);
        await opening;
        expect(locked.savedActivity, isEmpty);
        expect(w.changes, changes);
        final slow = w.readingActivity = Completer<String?>();
        final current = await w.open();
        final loading = current.loadActivity();
        final live = row(Asset.eth, delta: BigInt.from(123));
        current.ethLog.accept(page([live]));
        slow.complete(old);
        await loading;
        await settle();
        expect(current.savedActivity.single.sameFacts(live), isTrue);
        expect(jsonDecode(w.activity!)['rows'].single['delta'], '123');
      },
    );
  });

  test(
    'Activity replaces a pending send with the indexed transfer without duplicating it',
    () async {
      final w = _Wallet();
      final session = await w.open();
      const asset = Asset.usdt;
      final log = NetworkLog(Asset.eth);
      final id = _id(asset);
      await session.reserve(_plan(asset), id);
      session.submitted(asset, id);
      session.finishAttempt(asset);
      List<Movement> list() => ledgerRows(PaymentLog.empty, [log], session);
      expect(list().single.local, isTrue);
      expect(list().single.delta, BigInt.from(-300));
      expect(session.balance(Asset.eth), BigInt.from(993));
      w.net.receipt = NativeStatus.success;
      await session.checkStatus(asset);
      expect(session.held(asset), isFalse);
      expect(list().single.id, id);
      log.accept({
        'tip': 90,
        'rows': [
          {
            'asset': 'USDT',
            'time': 1750000000,
            'height': 88,
            'id': id,
            'delta': '-300',
            'fee': '0',
            'peer': null,
            'failed': false,
          },
        ],
        'complete': true,
      });
      expect(list().single.local, isFalse);
      expect(list().single.depth(log.tip), 3);
      session.close();
      expect(ledgerRows(PaymentLog.empty, [], session), isEmpty);
    },
  );

  testWidgets(
    'History binds only on demand and locking cancels a pending binding',
    (t) async {
      final w = _Wallet();
      final pending = Completer<Object?>();
      final calls = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        NativeSession.observation,
        (call) async {
          calls.add(call.method);
          return pending.future;
        },
      );
      final session = w.create();
      await session.restore();
      session.online();
      await t.pump();
      await t.pump(const Duration(seconds: 31));
      expect(w.net.reads, contains(Asset.sol));
      expect(calls, isEmpty);
      final result = expectLater(
        session.historyPage(Asset.sol, null),
        throwsFormatException,
      );
      await t.pump();
      expect(calls, ['bindAccounts']);
      session.close();
      await t.pump();
      await result;
      pending.complete(true);
      await t.pump();
      expect(calls, ['bindAccounts']);
    },
  );
}

class _Reads implements TokenReader {
  @override
  Future<TokenReading> readToken(WatchedToken token, String account) async =>
      TokenReading(
        amount: '10',
        decimals: token.network == Asset.xrp ? null : 6,
      );
}
