import 'package:coinsnug_btc/finish.dart' show SnugLoader, SendMotion;
import 'package:coinsnug_btc/tidal.dart' show TidalBand;
import 'package:coinsnug_btc/motion.dart' show Arrival, ScreenEntrance, Settle;
import 'package:coinsnug_btc/sea_glass.dart' show SeaGlassSent;
import 'package:coinsnug_btc/gold_thread.dart';
import 'package:coinsnug_btc/network_fees.dart';
import 'package:coinsnug_btc/pending_sends.dart';
import 'dart:async';
import 'dart:convert';

import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/live.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';

import 'fixtures112.dart';
import 'wallet_test.dart' as vector;

class Offline extends Live {
  final List<String> events = [];
  String? reserved;
  bool fail = false;
  Future<AddressHistory> Function(String)? afterPost;
  @override
  void close() {}
  @override
  Future<AddressHistory> sync(String owner) async {
    events.add('read');
    // A confirmation clears the local reservation, but subsequent reads
    // still see the confirmed chain. Frame timing may allow two refreshes.
    if (events.contains('post') && afterPost != null) return afterPost!(owner);
    return history112(address: BitcoinAddress.parse(owner)!, pending: 0);
  }

  int price = 2;
  @override
  Future<NetworkFees> fees() async =>
      NetworkFees.fromJson({'1': 5, '3': price, '6': 1});
  @override
  Future<void> broadcast(
    String wire,
    String expected, {
    required Future<void> Function() beforeWrite,
  }) async {
    await beforeWrite();
    expect(reserved, expected);
    expect(wire.startsWith('020000000001'), true);
    events.add('post');
    if (fail) throw TimeoutException('interrupted');
  }
}

Rect expectSentDashboard(WidgetTester t) {
  expect(find.text('Payment sent'), findsOneWidget);
  expect(
    t.widget<GoldThread>(find.byType(GoldThread)).clock,
    same(kAlwaysCompleteAnimation),
  );
  expect(find.byType(GoldThreadMark), findsNothing);
  expect(find.byKey(const ValueKey('gold-thread')), findsNothing);
  expect(
    t.widget<ScreenEntrance>(find.byType(ScreenEntrance)).kind,
    Arrival.instant,
  );
  expect(
    t
        .widget<Settle>(
          find.ancestor(
            of: find.byType(NavigationBar),
            matching: find.byType(Settle),
          ),
        )
        .enabled,
    isFalse,
  );
  final ribbon = find.byType(TidalBand);
  expect(t.widget<TidalBand>(ribbon).drift, isFalse);
  return t.getRect(ribbon);
}

void main() {
  for (final mode in [
    'send',
    'Slow',
    'Fast',
    'max',
    'settlement',
    'propagation',
    'repriced',
    'lost',
    'retryAccepted',
    'retryResolved',
    'cancel',
    'changed',
    'setup',
  ]) {
    testWidgets('BTC flow $mode', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      final tier = mode == 'Slow' || mode == 'Fast';
      final expectedRate = switch (mode) {
        'Slow' => 1,
        'Fast' => 5,
        _ => 2,
      };
      final reviewedTotal = switch (mode) {
        'Slow' => '0.00005142 BTC',
        'Fast' => '0.0000571 BTC',
        'max' => '0.002 BTC',
        _ => '0.00005284 BTC',
      };
      final uncertain =
          mode == 'lost' || mode == 'retryResolved' || mode == 'retryAccepted';
      final service = Offline()..fail = uncertain;
      List<dynamic>? cached;
      String journal = '';
      final firstLookup = Completer<AddressHistory>();
      final commit = Completer<void>();
      if (mode == 'settlement' || mode == 'propagation') {
        service.afterPost = (_) => firstLookup.future;
      }
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/local'),
        (c) async {
          if (c.method == 'readBalance') return cached;
          if (c.method == 'writeBalance') {
            cached = (c.arguments as List).sublist(1);
            return true;
          }
          if (c.method == 'preferences') return 0;
          if (c.method == 'pending') return journal;
          if (c.method == 'replacePending') {
            expectSync(c.arguments[0], vector.a);
            expectSync(c.arguments[1], journal);
            final next = Outbox.decode(c.arguments[2]);
            if (mode == 'propagation' &&
                next.items.values.any((p) => p.accepted)) {
              await commit.future;
            }
            if (journal.isEmpty) {
              service.events.add('reserve');
              expectSync(next.items.values.single.rate, expectedRate);
              if (tier) {
                expectSync(next.items.values.single.fee, 142 * expectedRate);
                expectSync(
                  next.items.values.single.total,
                  5000 + 142 * expectedRate,
                );
              }
            }
            journal = next.raw;
            service.reserved = next.items.isEmpty
                ? null
                : next.items.keys.single;
            return true;
          }
          expect(c.method, 'checkStorage');
          return 'btc-mainnet-v1';
        },
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (c) async {
          if (c.method == 'statusBTC')
            return mode == 'setup' ? 'empty' : 'stored';
          service.events.add(c.method);
          if (c.method == 'sendBTC' && mode == 'cancel') return 'cancelled';
          final seed = vector.fixture();
          if (c.method == 'sendBTC' && mode == 'changed') seed[0] = 5;
          return [c.method, c.arguments, seed];
        },
      );
      await t.pumpWidget(BitcoinApp(connect: () => service));
      await t.pumpAndSettle();
      Future<void> press(String label, {String? until}) async {
        final f = find.text(label);
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        if (until != null) {
          for (int i = 0; i < 200 && find.text(until).evaluate().isEmpty; i++) {
            await t.pump(const Duration(milliseconds: 60));
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)),
            );
          }
        }
        await t.pumpAndSettle();
      }

      if (mode == 'setup') {
        await press('Create wallet');
        await t.ensureVisible(find.byType(Checkbox));
        await t.pumpAndSettle();
        await t.tap(find.byType(Checkbox));
        await t.pumpAndSettle();
        await press('Show recovery words', until: 'Write down all 24 words');
        await press('Confirm my backup');
        expect(find.text('Confirm your backup'), findsOneWidget);
        expect(find.text('Receive'), findsNothing);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump();
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        expect(find.text('Create wallet'), findsOneWidget);
        return;
      }
      await press('Unlock wallet', until: 'Receive');
      await press('Receive');
      expect(find.text(vector.a), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.text('Check balance'), findsNothing);
      await press('Send');
      await t.enterText(find.byType(TextField).at(0), vector.b);
      await t.pumpAndSettle();
      expect(find.text('Amount'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Amount in BTC')), findsOneWidget);
      expect(find.text('0.0019964 BTC'), findsOneWidget);
      if (mode == 'max' || mode == 'repriced') {
        await press('Max');
        expect(
          t.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
          '0.0019964',
        );
        expect(find.text('0.0000036 BTC'), findsOneWidget);
        expect(find.text('0.002 BTC'), findsOneWidget);
      } else {
        await t.enterText(find.byType(TextField).at(1), '0.00005');
        await t.pumpAndSettle();
        expect(find.text('0.00005284 BTC'), findsOneWidget);
      }
      if (tier) {
        await press('Customise');
        await press(mode);
        expect(find.text(reviewedTotal), findsOneWidget);
      }
      if (mode == 'repriced') service.price = 4;
      await press('Review payment');
      if (mode == 'repriced') {
        expect(find.textContaining('Network fee updated'), findsOneWidget);
        expect(find.text('Confirm and send'), findsNothing);
        expect(service.events.where((e) => e == 'post'), isEmpty);
        await press('Max');
        expect(
          t.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
          '0.0019928',
        );
        await t.pumpWidget(const SizedBox.shrink());
        return;
      }
      expect(find.text(reviewedTotal), findsOneWidget);
      expect(service.events, ['openBTC', 'read', 'read']);
      if (mode == 'propagation') {
        final send = find.text('Confirm and send');
        await t.ensureVisible(send);
        await t.pumpAndSettle();
        await t.tap(send);
        for (int i = 0; i < 100 && !service.events.contains('post'); i++) {
          await t.pump(const Duration(milliseconds: 60));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
        }
        await t.pump();
        // Acknowledgement enters the dashboard before the held write
        // finishes. The finally block must not restart the same visit.
        final ribbon = expectSentDashboard(t);
        final badge = find.byKey(const ValueKey('sea-glass-pill'));
        final receipt = t.state(find.byType(SeaGlassSent));
        final start = t.getRect(badge);
        final assets = find.byKey(const ValueKey('asset-list'));
        final originalRows = t.getRect(assets);
        await t.pump(const Duration(milliseconds: 200));
        expect(expectSentDashboard(t), ribbon);
        expect(t.getRect(badge), isNot(start));
        expect(find.byKey(const ValueKey('sent-tiles')), findsOneWidget);
        expect(
          t.widget<SnugLoader>(find.byType(SnugLoader)).stage,
          SendMotion.process,
        );
        await t.pump(const Duration(milliseconds: 400));
        final expandedRows = t.getRect(assets);
        expect(expandedRows, originalRows.translate(0, 24));
        expect(t.getCenter(find.byType(SnugLoader)).dy, expandedRows.top - 20);
        expect(expectSentDashboard(t), ribbon);
        expect(service.events.last, 'post');
        expect(find.textContaining('Send pending'), findsOneWidget);
        expect(find.text('Review same transaction'), findsNothing);
        expect(Outbox.decode(journal).items.values.single.accepted, isFalse);
        commit.complete();
        await t.pump();
        await t.pump(const Duration(milliseconds: 30));
        expect(expectSentDashboard(t), ribbon);
        expect(t.state(find.byType(SeaGlassSent)), same(receipt));
        expect(find.bySemanticsLabel('Processing payment'), findsNothing);
        await t.pumpAndSettle();
        expect(t.getRect(assets), originalRows);
      } else {
        await press('Confirm and send', until: 'Receive');
      }
      // The dashboard applies the acknowledged payment, including its fee,
      // on the first frame. Failed or ambiguous results never imply success.
      const remaining = '0.00194716 BTC';
      final shown = switch (mode) {
        'max' => '0 BTC',
        'send' || 'settlement' || 'propagation' => remaining,
        'Slow' => '0.00194858 BTC',
        'Fast' => '0.0019429 BTC',
        _ => '0.002 BTC',
      };
      expect(find.text(shown), findsOneWidget);
      expect(cached!.first, 200000);
      void checkPending() {
        expect(find.text('Status unknown'), findsNothing);
        expect(find.text('Payment status uncertain'), findsNothing);
        expect(find.textContaining('Send pending'), findsOneWidget);
        final dynamic home = t.state(find.byType(Home));
        final log = home.payments as PaymentLog;
        expect(
          log.entries.where((row) => row.height != null && !row.missing),
          hasLength(2),
        );
        expect(
          log.entries.where((row) => row.height == null && !row.missing),
          hasLength(1),
        );
        expect(find.text('Review same transaction'), findsNothing);
        expect(find.text(remaining), findsOneWidget);
        expect(service.events.where((e) => e == 'post'), hasLength(1));
      }

      if (mode == 'propagation') {
        final address = BitcoinAddress.parse(vector.a)!;
        final id = service.reserved!;
        checkPending();
        expect(find.text('Balance unverified'), findsNothing);
        expect(Outbox.decode(journal).items.values.single.accepted, isTrue);
        firstLookup.complete(history112(address: address, pending: 0));
        await t.pumpAndSettle();
        checkPending();
        final reads = service.events.length;
        // The explorers disagree during propagation. No refresh tap, unlock,
        // or second broadcast is required for the read to recover.
        service.afterPost = (_) async => throw StateError('different tips');
        await t.pump(const Duration(seconds: 6));
        await t.pumpAndSettle();
        expect(service.events.length, reads + 1);
        checkPending();
        expect(find.textContaining('Last checked'), findsWidgets);
        expect(find.textContaining('Last known balance'), findsOneWidget);
        service.afterPost = (_) async => _observed(address, id, false);
        await t.pump(const Duration(seconds: 11));
        await t.pumpAndSettle();
        expect(service.events.length, reads + 2);
        expect(find.textContaining('Last known balance'), findsNothing);
        checkPending();
        service.afterPost = (_) async => _observed(address, id, true);
        await t.pump(const Duration(seconds: 31));
        await t.pumpAndSettle();
        await press('Activity');
        expect(find.text('Confirmed', skipOffstage: false), findsNWidgets(3));
        expect(find.text('Pending'), findsNothing);
        await press('Wallet');
        expect(find.text(remaining), findsOneWidget);
        expect(service.reserved, isNull);
        expect(service.events.where((e) => e == 'post'), hasLength(1));
        expect(service.events.where((e) => e == 'openBTC'), hasLength(1));
        await t.pumpWidget(const SizedBox.shrink());
        return;
      }
      if (mode == 'settlement') {
        expect(find.text('Payment sent'), findsOneWidget);
        expect(find.byKey(const ValueKey('sea-glass-pill')), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        checkPending();
        expect(find.text('Balance unverified'), findsNothing);
        expect(firstLookup.isCompleted, isFalse);
        final address = BitcoinAddress.parse(vector.a)!;
        final id = service.reserved!;
        // An explorer that has not yet indexed our transaction.
        firstLookup.complete(history112(address: address, pending: 0));
        await t.pumpAndSettle();
        expect(find.text(remaining), findsOneWidget);
        expect(find.textContaining('Send pending'), findsOneWidget);
        await press('Send');
        expect(find.text('Send Bitcoin'), findsOneWidget);
        expect(find.text('Payment sent'), findsNothing);
        // Unindexed change is excluded. The independent receipt is free.
        expect(find.text('Available · 0.001 BTC'), findsOneWidget);
        expect(find.textContaining('Wait for your last payment'), findsNothing);
        await t.tap(find.byType(BackButton));
        await t.pumpAndSettle();
        expect(find.text('Payment sent'), findsNothing);
        await t.tap(find.byTooltip('Lock'));
        await t.pumpAndSettle();
        service.afterPost = (_) async => throw StateError('offline');
        await press('Unlock wallet', until: 'Receive');
        expect(find.text(remaining), findsOneWidget);
        expect(find.textContaining('Last checked'), findsWidgets);
        expect(find.textContaining('Last known balance'), findsOneWidget);
        checkPending();
        await press('Send');
        expect(find.text('Last known · 0.00194716 BTC'), findsOneWidget);
        await t.tap(find.byType(BackButton));
        await t.pumpAndSettle();
        service.afterPost = (_) async => _observed(address, id, false);
        await t.pump(const Duration(seconds: 61));
        await t.pumpAndSettle();
        expect(find.text(remaining), findsOneWidget);
        expect(find.textContaining('Send pending'), findsOneWidget);
        expect(cached!.first, 200000);
        expect(
          PaymentLog.decode(cached![2]).entries.where((e) => e.txid == id),
          hasLength(1),
        );
        service.afterPost = (_) async => _observed(address, id, true);
        await t.pump(const Duration(seconds: 31));
        await t.pumpAndSettle();
        expect(service.reserved, isNull);
        expect(cached!.first, 194716);
        // Stay confirmed on the next refresh even after the reservation clears.
        await t.tap(find.byTooltip('Hide balance'));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Show balance'));
        await t.pumpAndSettle();
        final reads = service.events.where((e) => e == 'read').length;
        await t.pump(const Duration(seconds: 31));
        await t.pumpAndSettle();
        expect(
          service.events.where((e) => e == 'read').length,
          greaterThan(reads),
        );
        expect(cached!.first, 194716);
        expect(find.text(remaining), findsOneWidget);
        expect(find.textContaining('· Confirmed'), findsOneWidget);
        expect(find.text('Pending'), findsNothing);
        expect(service.events.where((e) => e == 'post'), hasLength(1));
        await t.pumpWidget(const SizedBox.shrink());
        return;
      }
      expect(
        find.text('Payment sent'),
        (mode == 'send' || mode == 'max' || tier)
            ? findsOneWidget
            : findsNothing,
      );
      if (mode == 'send' || mode == 'max' || tier) {
        expect(find.textContaining('Send pending'), findsOneWidget);
        expect(find.textContaining('Payment submitted'), findsNothing);
        expect(
          find.byKey(const ValueKey('wallet-payment-result')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('sea-glass-pill')), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        await t.pump(const Duration(seconds: 3));
        await t.pumpAndSettle();
        expect(find.text('Payment sent'), findsNothing);
        expect(find.textContaining('Send pending'), findsOneWidget);
      }
      if (mode == 'cancel' || mode == 'changed') {
        expect(service.events.sublist(3), ['sendBTC', 'read']);
        expect(service.reserved, isNull);
        expect(find.textContaining('Nothing sent'), findsOneWidget);
      } else {
        expect(service.events, [
          'openBTC',
          'read',
          'read',
          'sendBTC',
          'read',
          'reserve',
          'post',
          'read',
        ]);
        await t.tap(find.byTooltip('Lock'));
        await t.pumpAndSettle();
        final originalTime = DateTime(2020, 12, 24, 14, 5);
        if (mode == 'retryAccepted') {
          final row = Outbox.decode(journal).items.values.single.data();
          row[8] = originalTime.millisecondsSinceEpoch;
          journal = jsonEncode([row]);
          service.fail = false;
        }
        await press('Unlock wallet', until: 'Receive');
        expect(find.text(shown), findsOneWidget);
        expect(find.text('Awaiting confirmation'), findsNothing);
        expect(find.textContaining('Send pending'), findsOneWidget);
        expect(find.text('Checking payment status'), findsNothing);
        expect(find.text('Review same transaction'), findsNothing);
        await press('Activity');
        if (uncertain) {
          expect(find.text('Checking payment status'), findsOneWidget);
          expect(find.text('Payment status uncertain'), findsOneWidget);
        } else {
          expect(find.text('Pending'), findsOneWidget);
          await press('Wallet');
        }
        expect(service.events.where((e) => e == 'post').length, 1);
        if (mode == 'retryResolved') {
          await press('Review same transaction');
          await t.enterText(find.byType(TextField).first, vector.b);
          await t.enterText(find.byType(TextField).at(1), '0.00005');
          await t.pumpAndSettle();
          service.afterPost = (_) async => throw StateError('Offline');
          await press('Review payment');
          expect(find.text('Retry'), findsNothing);
          expect(find.textContaining('Reconnect'), findsNothing);
          expect(find.textContaining('Couldn’t update'), findsNothing);
          expect(find.text('Confirm and send'), findsNothing);
          final originalId = service.reserved!;
          service.afterPost = (_) async =>
              _observed(BitcoinAddress.parse(vector.a)!, originalId, true);
          // Reconcile the original ID after recovery, without replaying it.
          await t.pump(const Duration(seconds: 5));
          await t.pumpAndSettle();
          expect(find.text('Payment confirmed.'), findsNothing);
          expect(find.textContaining('· Confirmed'), findsOneWidget);
          expect(find.textContaining('Send pending'), findsNothing);
          expect(find.text(remaining), findsOneWidget);
          expect(find.text('Retry original transaction'), findsNothing);
          expect(service.reserved, isNull);
          await press('Send');
          expect(find.text('Send Bitcoin'), findsOneWidget);
          expect(find.text(vector.b), findsNothing);
          expect(find.text('0.00005'), findsNothing);
          expect(service.events.where((e) => e == 'post'), hasLength(1));
        }
        if (mode == 'lost' || mode == 'retryAccepted') {
          expect(find.text('Check balance'), findsNothing);
          await press('Review same transaction');
          await t.enterText(find.byType(TextField).at(0), vector.b);
          await t.enterText(find.byType(TextField).at(1), '0.00005555');
          await press('Review payment');
          expect(find.textContaining('different payment'), findsOneWidget);
          expect(service.events.where((e) => e == 'post').length, 1);
          await t.enterText(find.byType(TextField).at(1), '0.00005');
          await press('Review payment');
          await press('Submit same transaction', until: 'Receive');
          expect(service.events.where((e) => e == 'reserve').length, 1);
          expect(service.events.where((e) => e == 'post').length, 2);
          if (mode == 'retryAccepted') {
            final row = Outbox.decode(journal).items.values.single;
            expect(row.firstAttemptAt, originalTime);
            expect(row.accepted, isTrue);
            expect(find.textContaining('Send pending'), findsOneWidget);
            expect(find.text('Payment sent'), findsOneWidget);
            expect(find.text('Payment pending'), findsNothing);
            expect(find.text('Payment status uncertain'), findsNothing);
            expect(find.text('Review same transaction'), findsNothing);
            expect(find.text(remaining), findsOneWidget);
            final reads = service.events.length;
            await t.pump(const Duration(seconds: 6));
            await t.pumpAndSettle();
            expect(service.events.length, reads + 1);
            expect(service.events.last, 'read');
            await press('Activity');
            // Activity restores the scroll position of the original retry.
            await t.drag(find.byType(CustomScrollView), const Offset(0, 600));
            await t.pumpAndSettle();
            expect(find.text('Payment pending'), findsOneWidget);
            expect(find.text('Review same transaction'), findsNothing);
            await press('Wallet');
          }
        }
      }
      await t.tap(find.byTooltip('Lock'));
      await t.pumpAndSettle();
    });
  }
}

// A 100,000 sat input pays 5,000 sat and 284 sat fee, returning 94,716
// to this wallet. Another 100,000 sat input remains untouched.
AddressHistory _observed(BitcoinAddress address, String id, bool confirmed) {
  final stats = stats112(address: address, pending: 0);
  final section = stats[confirmed ? 'chain_stats' : 'mempool_stats'] as Map;
  section['tx_count']++;
  section['funded_txo_count']++;
  section['funded_txo_sum'] += 94716;
  section['spent_txo_count'] = 1;
  section['spent_txo_sum'] = 100000;
  final page = page112(address: address, pending: 0);
  final source = page.first;
  page.insert(0, {
    'txid': id,
    'fee': 284,
    'status': confirmed ? source['status'] : {'confirmed': false},
    'vin': [
      {
        'txid': source['txid'],
        'vout': 0,
        'prevout': source['vout'][0],
        'is_coinbase': false,
      },
    ],
    'vout': [
      {
        'value': 5000,
        'scriptpubkey': BitcoinAddress.parse(vector.b)!.scriptHex,
        'scriptpubkey_address': vector.b,
      },
      {
        'value': 94716,
        'scriptpubkey': address.scriptHex,
        'scriptpubkey_address': address.text,
      },
    ],
  });
  return AddressHistory.reconcile(
    address: address,
    tip: tip112,
    firstStats: stats,
    secondStats: stats,
    firstPage: page,
    secondPage: page,
  );
}
