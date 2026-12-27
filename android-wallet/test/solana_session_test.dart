import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/native_session.dart';
import 'package:coinsnug_btc/portfolio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const owner = '44ZsKstjBY52Zz1iB9Q9HqVPbpK4d6BqAJgqshz1bXPs';
const _accounts = {
  Asset.eth: 'eth',
  Asset.usdt: 'eth',
  Asset.bnb: 'eth',
  Asset.xrp: 'xrp',
  Asset.sol: owner,
};

class _ReadOnly extends Fake implements NativeService {
  @override
  Future<BigInt> balance(Asset asset, String address) async => BigInt.zero;
  @override
  void close() {}
}

Map<String, Object?> _page(int high, int n, {bool more = false}) {
  String sig(int i) => '${'x' * 84}${i.toRadixString(9).replaceAll('0', 'a')}';
  return {
    'tip': 420000000,
    'rows': [
      for (int i = high; i > high - n; i--)
        {
          'asset': 'SOL',
          'id': sig(i),
          'time': 1778142826 + i,
          'height': 418000000 + i,
          'delta': i.isEven ? '1' : '-6000',
          'fee': i.isEven ? '0' : '5000',
          'peer': null,
          'failed': false,
        },
    ],
    'complete': true,
    'next': more ? sig(high - n + 1) : null,
  };
}

Future<void> _load(NativeSession session, {bool older = false}) =>
    session.solLog.load(
      read: (after) => session.historyPage(Asset.sol, after),
      active: () => session.connected,
      changed: () {},
      cutoff: 1800000000,
      older: older,
      auto: !older,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late NativeSession session;
  final cursors = <String?>[];
  final replies = <Object>[];
  void start() {
    cursors.clear();
    replies.clear();
    messenger.setMockMethodCallHandler(NativeSession.observation, (call) async {
      if (call.method == 'watchAccounts') {
        expectSync((call.arguments as Map)['SOL'], owner);
        return true;
      }
      if (call.method == 'pollAccounts') return true;
      expectSync(call.method, 'history');
      final args = call.arguments as List;
      expectSync(args.take(2), ['SOL', owner]);
      cursors.add(args.last as String?);
      final reply = replies.removeAt(0);
      if (reply is PlatformException) throw reply;
      if (reply is Future<Object?>) return await reply;
      return reply;
    });
    session = NativeSession(
      'test',
      _accounts,
      const MethodChannel('test.sol.history'),
      _ReadOnly.new,
      () {},
    );
    session.online();
    addTearDown(() {
      session.close();
      messenger.setMockMethodCallHandler(NativeSession.observation, null);
    });
  }

  test('Three eight-signature pages cross the method codec without losing exact SOL values', () async {
    start();
    final a = _page(40, 8, more: true), b = _page(32, 8, more: true);
    replies.addAll([a, b, _page(24, 8, more: true)]);
    await _load(session);
    expect(cursors, [null, a['next'], b['next']]);
    expect(session.solLog.rows, hasLength(24));
    expect(session.solLog.rows.values.first.delta, BigInt.one);
    expect(session.solLog.rows.values.last.fee, BigInt.from(5000));
    expect(session.solLog.reliable, isTrue);
    expect(session.solLog.canLoadMore, isTrue);
  });

  test(
    'Lock during an older page clears the session and drops its late reply',
    () async {
      start();
      final delayed = Completer<Object?>();
      final first = _page(40, 8, more: true);
      replies.addAll([
        first,
        _page(32, 8, more: true),
        _page(24, 8, more: true),
        delayed.future,
      ]);
      await _load(session);
      final old = session.solLog;
      final operation = _load(session, older: true);
      await Future<void>.delayed(Duration.zero);
      expect(old.busy, isTrue);
      expect(cursors, hasLength(4));
      session.close();
      await operation;
      expect(session.connected, isFalse);
      expect(session.solLog, isNot(same(old)));
      delayed.complete(_page(16, 4));
      await Future<void>.delayed(Duration.zero);
      expect(old.rows, isEmpty);
      expect(session.solLog.rows, isEmpty);
      expect(session.solLog.tip, 0);
      expect(session.solLog.next, isNull);
      expect(session.solLog, isA<NetworkLog>());
    },
  );

  testWidgets(
    'Lock between a failed request and automatic retry cancels the retry timer',
    (t) async {
      start();
      replies.addAll([PlatformException(code: 'unavailable'), _page(1, 1)]);
      final operation = _load(session);
      await t.pump();
      expect(cursors, [null]);
      session.close();
      await t.pump(const Duration(seconds: 2));
      await operation;
      expect(cursors, [null]);
      expect(session.solLog.rows, isEmpty);
    },
  );
}
