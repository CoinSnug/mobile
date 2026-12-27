import 'dart:async';

import 'package:coinsnug_btc/network_fees.dart';
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/service_limits.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures112.dart';
import 'flow_test.dart' show Offline;
import 'wallet_test.dart' as vector;

enum _State {
  startup,
  refreshing,
  resolving,
  offline,
  feeOffline,
  feeAtReview,
  readAtReview,
  feeAfterLock,
  limited,
  zero,
  pending,
  incomplete,
  reserved,
}

class _Network extends Offline {
  _Network(this.state);
  final _State state;
  final delayed = Completer<AddressHistory>();
  final address = BitcoinAddress.parse(vector.a)!;

  int feeReads = 0;
  bool get refresh => state == _State.refreshing || state == _State.resolving;

  @override
  Future<NetworkFees> fees() async {
    feeReads++;
    if (state == _State.feeOffline && feeReads <= 2 ||
        state == _State.feeAtReview && feeReads == 2 ||
        state == _State.feeAfterLock) {
      throw StateError('Fee read failed');
    }
    if (state == _State.limited && feeReads == 1) {
      ServiceLimits.pause(ServiceGroup.bitcoin, retryAfter: ['16']);
      throw StateError('Limited');
    }
    return NetworkFees.fromJson({'3': 3});
  }

  @override
  Future<AddressHistory> sync(String owner) async {
    events.add('read');
    expectSync(owner, address.text);
    if (state == _State.startup || (refresh && events.length == 2)) {
      return delayed.future;
    }
    if (state == _State.offline && events.length == 1 ||
        state == _State.readAtReview && events.length == 2)
      throw StateError('Offline');
    return history112(
      address: address,
      pending: state == _State.pending ? 1 : 0,
      count: switch (state) {
        _State.zero => 0,
        _State.incomplete => 26, // First page only, one receipt missing.
        _ => 2,
      },
    );
  }
}

void main() {
  for (final state in _State.values) {
    testWidgets('Dashboard Send opens safely during ${state.name}', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 760);
      addTearDown(t.view.reset);
      final network = _Network(state);
      final started = t.binding.clock.now();
      ServiceLimits.resetForTesting(
        elapsed: () => t.binding.clock.now().difference(started),
      );
      addTearDown(() => ServiceLimits.resetForTesting());
      final bus = t.binding.defaultBinaryMessenger;
      final vault = <String>[];
      final resolved = <String>[];
      // Fixture 3 becomes visible only on the later refresh.
      final third = '3'.padLeft(64, '0');
      final unexpected = <String>[];
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/local'),
        (c) async {
          switch (c.method) {
            case 'checkStorage':
              return 'btc-mainnet-v1';
            case 'preferences':
              return 0;
            case 'pending':
              return switch (state) {
                _State.reserved => 'a' * 64,
                _State.resolving => third,
                _ => '',
              };
            case 'replacePending':
              final args = c.arguments as List;
              expectSync(args, [vector.a, third, '']);
              resolved.add(args[1] as String);
              return true;
            case 'pendingRate':
              return 2;
            case 'readBalance':
              return state == _State.offline
                  ? [100000, DateTime.now().millisecondsSinceEpoch - 60000]
                  : null;
            case 'writeBalance':
              return true;
            default:
              unexpected.add(c.method);
              throw StateError(c.method);
          }
        },
      );
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (c) async {
          if (c.method == 'statusBTC') return 'stored';
          vault.add(c.method);
          return [c.method, c.arguments, vector.fixture()];
        },
      );
      await t.pumpWidget(BitcoinApp(connect: () => network));
      await t.pumpAndSettle();
      await t.tap(find.text('Unlock wallet'));
      // Unlock runs outside the fake clock. A deliberately pending refresh
      // may animate indefinitely, so don't settle until it has completed.
      for (int i = 0; i < 200 && find.text('Send').evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await t.pump();
      }
      await t.pump(const Duration(milliseconds: 350));
      if (network.refresh) {
        await t.pump(const Duration(seconds: 31));
        expect(network.events, ['read', 'read']);
      }
      final send = find.widgetWithText(TextButton, 'Send');
      expect(t.widget<TextButton>(send).onPressed, isNotNull);
      await t.tap(send);
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      expect(find.text('Send Bitcoin'), findsOneWidget);
      expect(find.text('Retry original transaction'), findsNothing);
      expect(find.textContaining('Confirmed ·'), findsNothing);

      await t.enterText(find.byType(TextField).first, vector.b);
      await t.enterText(find.byType(TextField).at(1), '0.00005');
      await t.pump(const Duration(milliseconds: 350));
      bool enabled(String label) =>
          t
              .widget<ButtonStyleButton>(
                find.ancestor(
                  of: find.text(label),
                  matching: find.bySubtype<ButtonStyleButton>(),
                ),
              )
              .onPressed !=
          null;
      void quiet() {
        expect(find.text('Retry'), findsNothing);
        expect(find.text('Retry fee estimate'), findsNothing);
        expect(
          find.textContaining(
            RegExp(
              'reconnect|connection|offline|couldn.t (get|verify|update)|checking your balance',
              caseSensitive: false,
            ),
          ),
          findsNothing,
        );
        expect(find.text('Payment sent'), findsNothing);
        expect(find.text('Confirm and send'), findsNothing);
        expect(find.text(vector.b), findsOneWidget);
        expect(find.text('0.00005'), findsOneWidget);
      }

      if ([
        _State.feeOffline,
        _State.feeAfterLock,
        _State.feeAtReview,
        _State.readAtReview,
        _State.limited,
      ].contains(state)) {
        expect(network.feeReads, 1);
        if (state == _State.readAtReview || state == _State.feeAtReview) {
          expect(enabled('Review payment'), isTrue);
          await t.ensureVisible(find.text('Review payment'));
          await t.pumpAndSettle();
          await t.tap(find.text('Review payment'));
          await t.pumpAndSettle();
        }
        quiet();
        expect(enabled('Review payment'), isFalse);
        // Max can be requested during a fee retry. Losing the actual
        // wallet snapshot at review is different: no spendable inputs.
        expect(enabled('Max'), state != _State.readAtReview);
        if (state == _State.feeAfterLock) {
          await t.tap(find.byTooltip('Lock'));
          await t.pumpAndSettle();
          await t.pump(const Duration(seconds: 31));
          expect(network.feeReads, 1);
          expect(find.text('Unlock wallet'), findsOneWidget);
        } else {
          if (state == _State.feeOffline || state == _State.limited) {
            await t.pump(const Duration(seconds: 3));
            expect(network.feeReads, 1);
            await t.pump(const Duration(seconds: 3));
            expect(network.feeReads, state == _State.feeOffline ? 2 : 1);
            expect(enabled('Review payment'), isFalse);
            quiet();
            await t.pump(const Duration(seconds: 11));
          } else {
            await t.pump(const Duration(seconds: 6));
          }
          await t.pumpAndSettle();
          expect(
            network.feeReads,
            [_State.feeOffline, _State.feeAtReview].contains(state) ? 3 : 2,
          );
          quiet();
          expect(enabled('Review payment'), isTrue);
          expect(enabled('Max'), isTrue);
          expect(find.text('0.00000426 BTC'), findsOneWidget);
        }
        expect(vault, ['openBTC']);
        expect(network.events, isNot(contains('post')));
        expect(unexpected, isEmpty);
        await t.pumpWidget(const SizedBox.shrink());
        return;
      }
      // A pending receipt never funds a payment, but does not block the
      // two existing independent confirmed inputs.
      expect(enabled('Review payment'), state == _State.pending);
      // A refresh with a previously verified spendable snapshot may
      // fetch the fee concurrently. It must still wait for the new inputs.
      final funded = state == _State.pending || state == _State.refreshing;
      expect(enabled('Max'), funded);
      expect(find.text('Payment verification failed.'), findsNothing);
      // The network rate is public even if there are no spendable coins.
      final priced = ![_State.startup, _State.offline].contains(state);
      expect(network.feeReads, priced ? 1 : 0);
      if (priced && !funded) expect(find.text('3 sat/vB'), findsOneWidget);
      if (state == _State.refreshing) {
        await t.ensureVisible(find.text('Max'));
        await t.pump();
        await t.tap(find.text('Max'));
        await t.pump();
        expect(find.textContaining('Calculating Max'), findsOneWidget);
        expect(
          t.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
          isEmpty,
        );
        expect(enabled('Review payment'), isFalse);
      }
      if (state == _State.startup ||
          network.refresh ||
          state == _State.offline) {
        final count = switch (state) {
          _State.offline => 2,
          _State.resolving => 3,
          _ => 1,
        };
        if (state == _State.offline) {
          expect(find.text('Last known · 0.001 BTC'), findsOneWidget);
          expect(find.textContaining('Available ·'), findsNothing);
          quiet();
          await t.pump(const Duration(seconds: 5));
          expect(network.events, ['read', 'read']);
        } else {
          network.delayed.complete(
            history112(address: network.address, count: count, pending: 0),
          );
        }
        await t.pumpAndSettle();
        expect(find.text('Send Bitcoin'), findsOneWidget);
        expect(find.text('Available · 0.00$count BTC'), findsOneWidget);
        expect(find.text(vector.b), findsOneWidget);
        if (state == _State.refreshing) {
          // The incoming snapshot has only one spendable input. Do not
          // calculate from the two inputs present before refresh.
          expect(
            t.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
            '0.00099667',
          );
          expect(find.text('0.00000333 BTC'), findsOneWidget);
        } else {
          expect(find.text('0.00005'), findsOneWidget);
          expect(find.text('0.00000426 BTC'), findsOneWidget);
        }
        expect(network.feeReads, 1);
        expect(enabled('Review payment'), isTrue);
        expect(enabled('Max'), isTrue);
      } else if (state == _State.zero) {
        expect(find.text('Available · 0 BTC'), findsOneWidget);
      } else if (state == _State.pending) {
        // A pending incoming payment must never increase the balance.
        expect(find.text('Available · 0.002 BTC'), findsOneWidget);
      }
      expect(resolved, state == _State.resolving ? [third] : isEmpty);
      expect(vault, ['openBTC']);
      expect(unexpected, isEmpty);
      expect(network.events, isNot(contains('post')));
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
