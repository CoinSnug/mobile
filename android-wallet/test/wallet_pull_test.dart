import 'dart:async';

import 'package:coinsnug_btc/asset_rows.dart';
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures112.dart';
import 'flow_test.dart' show Offline;
import 'wallet_test.dart' as vector;

class _SlowReads extends Offline {
  _SlowReads(this.initialCount);
  final int initialCount;
  final requests = <Completer<AddressHistory>>[];

  AddressHistory history(int count) => history112(
    address: BitcoinAddress.parse(vector.a)!,
    count: count,
    pending: 0,
  );

  @override
  Future<AddressHistory> sync(String owner) async {
    expectSync(owner, vector.a);
    events.add('read');
    if (events.length == 1 && initialCount >= 0) return history(initialCount);
    final next = Completer<AddressHistory>();
    requests.add(next);
    return next.future;
  }
}

Future<void> _unlock(
  WidgetTester t,
  _SlowReads network, {
  List<Object>? saved,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(430, 932);
  addTearDown(t.view.reset);
  final bus = t.binding.defaultBinaryMessenger;
  bus.setMockMethodCallHandler(
    const MethodChannel('com.coinsnug.bitcoin/local'),
    (call) async => switch (call.method) {
      'checkStorage' => 'btc-mainnet-v1',
      'preferences' => 0,
      'pending' => '',
      'readBalance' => saved,
      'writeBalance' => true,
      _ => throw StateError(call.method),
    },
  );
  bus.setMockMethodCallHandler(
    const MethodChannel('com.coinsnug.bitcoin/vault'),
    (call) async {
      if (call.method == 'statusBTC') return 'stored';
      expectSync(call.method, 'openBTC');
      return [call.method, call.arguments, vector.fixture()];
    },
  );
  await t.pumpWidget(BitcoinApp(connect: () => network));
  await t.pumpAndSettle();
  await t.tap(find.text('Unlock wallet'));
  for (int i = 0; i < 200 && find.text('Receive').evaluate().isEmpty; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await t.pump();
  }
  await t.pumpAndSettle();
  expect(network.events, ['read']);
}

// Keep the read pending past the gesture and the indicator settling into place.
Future<void> _pull(
  WidgetTester t,
  String balance, {
  double distance = 480,
}) async {
  await t.drag(find.text(balance), Offset(0, distance));
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

Future<void> _history(WidgetTester t, int count) async {
  await t.tap(find.text('Activity'));
  await t.pumpAndSettle();
  expect(find.text('Received', skipOffstage: false), findsNWidgets(count));
  expect(find.text('Confirmed', skipOffstage: false), findsNWidgets(count));
  expect(find.text('Status unknown'), findsNothing);
  await t.tap(find.text('Wallet'));
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'Cold unlock shows the saved confirmations before the first read',
    (t) async {
      final network = _SlowReads(-1);
      final saved = network.history(3);
      final log = PaymentLog.empty.update(saved, {});
      final when = DateTime(2020, 12, 24, 14, 5);
      await _unlock(
        t,
        network,
        saved: [saved.balance, when.millisecondsSinceEpoch, log.encode()],
      );
      expect(network.requests.single.isCompleted, isFalse);
      expect(find.text('Last known balance'), findsOneWidget);
      expect(find.text('0.003 BTC'), findsOneWidget);
      await _history(t, 3);
      expect(find.text('Status unknown'), findsNothing);
      expect(
        find.textContaining('Last checked 24 Dec 2020, 14:05'),
        findsWidgets,
      );
      expect(find.text('Block 950,000 · Confirmed'), findsNothing);
      network.requests.single.complete(network.history(3));
      await t.pumpAndSettle();
      expect(find.text('Block 950,000 · Confirmed'), findsOneWidget);
      await _history(t, 3);
      expect(find.textContaining('Last checked 24 Dec 2020'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'A stalled lookup retains past confirmations but marks the balance stale',
    (t) async {
      final network = _SlowReads(1);
      await _unlock(t, network);
      expect(find.text('Block 950,000 · Confirmed'), findsOneWidget);
      await t.pump(const Duration(seconds: 31));
      expect(network.requests, hasLength(1));
      await t.pump(const Duration(seconds: 60));
      expect(find.text('Block 950,000 · Confirmed'), findsNothing);
      expect(find.text('Balance unverified'), findsOneWidget);
      expect(find.textContaining('Last checked'), findsWidgets);
      await _history(t, 1);
      expect(find.text('Status unknown'), findsNothing);
      network.requests.single.complete(network.history(2));
      await t.pumpAndSettle();
      expect(find.text('Block 950,000 · Confirmed'), findsOneWidget);
      expect(find.text('Balance unverified'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Wallet refreshes even when the page is short and repeated pulls share one read',
    (t) async {
      final network = _SlowReads(0);
      await _unlock(t, network);
      const empty = '0 BTC';
      expect(find.byKey(const ValueKey('asset-list')), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('Buy'), findsNothing);
      expect(find.text('Coming soon'), findsNothing);
      final receive = t.getRect(find.widgetWithText(TextButton, 'Receive'));
      final art = t.getRect(find.byKey(const ValueKey('asset-list')));
      expect(art.top - receive.bottom, closeTo(16, .1));
      final scroll = Scrollable.of(t.element(find.text(empty))).position;
      expect(scroll.maxScrollExtent, 0);
      await _pull(t, empty, distance: 40);
      await t.pumpAndSettle();
      expect(network.requests, isEmpty);
      await _pull(t, empty);
      expect(network.requests, hasLength(1));
      await _pull(t, empty);
      expect(network.requests, hasLength(1));
      expect(find.text(empty), findsOneWidget);
      network.requests.single.complete(network.history(1));
      await t.pumpAndSettle();
      expect(network.events, ['read', 'read']);
      expect(find.text('0.001 BTC'), findsOneWidget);
      expect(find.text('Received'), findsNothing);
      expect(find.text('0.001'), findsOneWidget);
      expect(t.getRect(find.byKey(const ValueKey('asset-list'))), art);
      await _history(t, 1);
      expect(find.text('Buy'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Offline pull keeps the last balance and payments visible until a successful retry',
    (t) async {
      final network = _SlowReads(1);
      await _unlock(t, network);
      const known = '0.001 BTC';
      void retained({bool stale = false}) {
        expect(find.text(known), findsOneWidget);
        expect(find.byType(AssetRows), findsOneWidget);
        expect(find.text('0.001'), findsOneWidget);
        expect(find.text('0 BTC'), findsNothing);
        expect(
          find.text(stale ? 'Balance unverified' : 'Block 950,000 · Confirmed'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Last checked'),
          stale ? findsWidgets : findsNothing,
        );
        if (stale) {
          expect(find.text('Block 950,000 · Confirmed'), findsNothing);
          expect(find.text('Status unknown'), findsNothing);
        }
        expect(find.textContaining('reconnect'), findsNothing);
        expect(find.text('Retry'), findsNothing);
      }

      await _pull(t, known);
      retained();
      network.requests.single.completeError(StateError('offline'));
      await t.pumpAndSettle();
      retained(stale: true);
      await _pull(t, known);
      retained(stale: true);
      expect(network.requests, hasLength(2));
      network.requests.last.complete(network.history(2));
      await t.pumpAndSettle();
      expect(network.events, ['read', 'read', 'read']);
      expect(find.text('0.002 BTC'), findsOneWidget);
      await _history(t, 2);
      expect(find.textContaining('Last updated'), findsNothing);
      // A successful manual refresh cancels the previously queued retry.
      await t.pump(const Duration(seconds: 6));
      expect(network.requests, hasLength(2));
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Silent retries back off, cap at 30s and restart at 5s after recovery',
    (t) async {
      final network = _SlowReads(1);
      await _unlock(t, network);
      const known = '0.001 BTC';
      await _pull(t, known);

      Future<void> nextRead(int seconds) async {
        final before = network.requests.length;
        await t.pump(Duration(milliseconds: seconds * 1000 - 1));
        expect(network.requests, hasLength(before));
        await t.pump(const Duration(milliseconds: 1));
        expect(network.requests, hasLength(before + 1));
      }

      for (final delay in [5, 10, 20, 30, 30]) {
        network.requests.last.completeError(StateError('offline'));
        await t.pump();
        await nextRead(delay);
        expect(find.text(known), findsOneWidget);
        expect(find.byType(AssetRows), findsOneWidget);
        expect(find.text('0.001'), findsOneWidget);
        expect(find.textContaining('Last checked'), findsWidgets);
        expect(find.text('Balance unverified'), findsOneWidget);
        expect(find.textContaining('reconnect'), findsNothing);
        expect(find.textContaining('Last updated'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(find.byType(SnugLoader), findsNothing);
      }
      // Keep this session active into the next regular polling interval.
      await t.tap(find.text(known));
      network.requests.last.complete(network.history(2));
      await t.pump();
      await t.pump();
      expect(find.text('0.002 BTC'), findsOneWidget);
      await nextRead(30);
      network.requests.last.completeError(StateError('offline'));
      await t.pump();
      await nextRead(5);
      expect(find.text('0.002 BTC'), findsOneWidget);
      expect(network.events, everyElement('read'));
      network.requests.last.complete(network.history(3));
      await t.pumpAndSettle();
      expect(find.text('0.003 BTC'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Pull feedback stays in the header and a late reply cannot reopen a locked wallet',
    (t) async {
      final network = _SlowReads(1);
      await _unlock(t, network);
      final feedback = find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(SnugLoader),
      );
      expect(feedback, findsNothing);
      final balance = find.text('0.001 BTC');
      final start = t.getRect(balance);
      final lock = find.byTooltip('Lock');
      final lockBefore = t.getRect(lock);
      await _pull(t, '0.001 BTC');
      await t.pump(const Duration(milliseconds: 220));
      expect(feedback, findsOneWidget);
      expect(t.getRect(balance), start);
      expect(t.getRect(lock), lockBefore);
      expect(t.getRect(feedback).overlaps(lockBefore), isFalse);
      await t.tap(lock);
      await t.pumpAndSettle();
      expect(feedback, findsNothing);
      expect(find.text('Unlock wallet'), findsOneWidget);
      network.requests.single.complete(network.history(2));
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet'), findsOneWidget);
      expect(find.text('0.002 BTC'), findsNothing);
      expect(find.text('Received'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
