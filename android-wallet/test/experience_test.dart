import 'package:coinsnug_btc/finish.dart' show SnugLoader, SendMotion;
import 'dart:async';

import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/bitcoin_activity.dart';

import 'fixtures112.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';

import 'flow_test.dart' show Offline;
import 'wallet_test.dart' as vector;

class Delayed extends Offline {
  final pending = Completer<AddressHistory>();
  @override
  Future<AddressHistory> sync(String owner) {
    events.add('read');
    return pending.future;
  }
}

class Updating extends Offline {
  bool failNext = false;
  @override
  Future<AddressHistory> sync(String owner) async {
    events.add('read');
    if (failNext) {
      failNext = false;
      throw StateError('offline');
    }
    return history112(
      address: BitcoinAddress.parse(owner)!,
      pending: 0,
      count: events.length,
    );
  }
}

void expectSilent() {
  expect(
    find.textContaining(
      RegExp(
        'connect|offline|last updated|last known|no network|waiting for|retry|back online',
        caseSensitive: false,
      ),
    ),
    findsNothing,
  );
  expect(find.byIcon(Icons.cloud_off_outlined), findsNothing);
  expect(find.byType(SnackBar), findsNothing);
}

void main() {
  for (final mode in [
    'updates',
    'defer',
    'retry',
    'cached',
    'idle',
    'overlap',
    'scan',
    'denied',
    'cancel',
    'settings',
    'flowPrivacy',
    'offline',
    'lock',
  ]) {
    testWidgets('Wallet experience $mode', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(340, 740);
      addTearDown(t.view.reset);
      final live = (mode == 'offline' || mode == 'lock' || mode == 'overlap')
          ? Delayed()
          : ['updates', 'defer', 'retry', 'cached', 'idle'].contains(mode)
          ? Updating()
          : Offline();
      final bus = t.binding.defaultBinaryMessenger;
      int settings = 0, stops = 0;
      List<dynamic>? last;
      String payload = vector.b;
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/local'),
        (c) async {
          switch (c.method) {
            case 'readFolio':
              return [0, 0, 0];
            case 'readBalance':
              expectSync(c.arguments, vector.a);
              return last;
            case 'writeBalance':
              expectSync(c.arguments[0], vector.a);
              last = (c.arguments as List).sublist(1);
              return true;
            case 'pending':
              return '';
            case 'preferences':
              return settings;
            case 'setPreferences':
              settings = c.arguments as int;
              return true;
            case 'checkStorage':
              return 'btc-mainnet-v1';
            default:
              throw StateError(c.method);
          }
        },
      );
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (c) async {
          if (c.method == 'statusBTC') return 'stored';
          expectSync(c.method, 'openBTC');
          return [c.method, c.arguments, vector.fixture()];
        },
      );
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/scan'),
        (c) async {
          switch (c.method) {
            case 'permit':
              return mode != 'denied';
            case 'start':
              return 'ok';
            case 'stop':
              stops++;
              return null;
            case 'frame':
              return mode == 'cancel' ? null : payload;
            default:
              throw StateError(c.method);
          }
        },
      );
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pump(const Duration(milliseconds: 300));
        await t.tap(f);
        await t.pump();
      }

      Future<void> press(String text) async {
        await tap(find.text(text));
        await t.pumpAndSettle();
      }

      Future<void> unlock() async {
        await tap(find.text('Unlock wallet'));
        for (
          int i = 0;
          i < 160 && find.text('Receive').evaluate().isEmpty;
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await t.pump();
        }
        await t.pump(const Duration(milliseconds: 300));
        expect(find.text('Receive'), findsOneWidget);
      }

      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(BitcoinApp(connect: () => live));
      await t.pumpAndSettle();
      expect(live.events, isEmpty);
      await unlock();
      expect(live.events, ['read']);
      expect(find.text('Check balance'), findsNothing);
      expect(find.text('Refresh'), findsNothing);
      expect(find.text('Coming soon', skipOffstage: false), findsNothing);
      expect(find.text('Buy', skipOffstage: false), findsNothing);
      for (final label in ['Send', 'Receive']) {
        final button = find.widgetWithText(TextButton, label);
        expect(button, findsOneWidget);
        expect(t.widget<TextButton>(button).onPressed, isNotNull);
      }
      Future<void> elapse(int seconds) async {
        await t.pump(Duration(seconds: seconds));
        await t.pump(const Duration(milliseconds: 100));
      }

      if (mode == 'overlap' && live is Delayed) {
        await elapse(62);
        expect(live.events, ['read']);
        await tap(find.byTooltip('Lock'));
        live.pending.completeError(StateError('late'));
        await t.pumpAndSettle();
        await elapse(62);
        expect(live.events, ['read']);
      } else if (live is Updating) {
        expect(find.text('0.001 BTC'), findsOneWidget);
        if (mode == 'updates') {
          await elapse(31);
          expect(find.text('0.002 BTC'), findsOneWidget);
          await press('Activity');
          await elapse(31);
          // The chart occupies the first part of the scrollable viewport.
          final payments = find.text('Received', skipOffstage: false);
          expect(payments, findsNWidgets(3));
          await t.ensureVisible(payments.last);
          await t.pumpAndSettle();
          expect(find.text('Received').hitTestable(), findsNWidgets(3));
          await press('Wallet');
          await press('Receive');
          await elapse(31);
          expect(live.events.length, 4);
          await tap(find.byType(BackButton));
          await t.pumpAndSettle();
          expect(find.text('0.004 BTC'), findsOneWidget);
          await tap(find.byTooltip('Lock'));
          await t.pumpAndSettle();
          await elapse(90);
          expect(live.events.length, 4);
        } else if (mode == 'defer') {
          await press('Send');
          await t.enterText(find.byType(TextField).first, vector.b);
          await elapse(31);
          expect(live.events.length, 1);
          expect(find.text(vector.b), findsOneWidget);
          await tap(find.byType(BackButton));
          await t.pumpAndSettle();
          expect(live.events.length, 2);
        } else if (mode == 'cached') {
          expect(last!.first, 100000);
          expect(find.textContaining('Block '), findsOneWidget);
          expect(find.text('Recent activity'), findsNothing);
          await tap(find.byTooltip('Lock'));
          await t.pumpAndSettle();
          expect(find.text('0.001 BTC'), findsNothing);
          live.failNext = true;
          await unlock();
          await t.pumpAndSettle();
          expect(find.text('0.001 BTC'), findsOneWidget);
          expectSilent();
          expect(find.text('Balance unverified'), findsOneWidget);
          expect(
            t
                .widget<TextButton>(find.widgetWithText(TextButton, 'Send'))
                .onPressed,
            isNotNull,
          );
          expect(find.byKey(const ValueKey('asset-list')), findsOneWidget);
          expect(find.textContaining('Last checked'), findsWidgets);
          await press('Activity');
          expect(find.text('Received'), findsOneWidget);
          expect(find.text('Confirmed'), findsOneWidget);
          expect(find.text('Saved activity'), findsOneWidget);
          expect(find.textContaining('Last checked'), findsWidgets);
          expectSilent();
          await elapse(6);
          expect(live.events, ['read', 'read', 'read']);
          // The chart occupies the first part of the scrollable viewport.
          final payments = find.text('Received', skipOffstage: false);
          expect(payments, findsNWidgets(3));
          await t.ensureVisible(payments.last);
          await t.pumpAndSettle();
          expect(find.text('Received').hitTestable(), findsNWidgets(3));
          expectSilent();
          await press('Wallet');
          expect(find.text('0.003 BTC'), findsOneWidget);
          expect(last!.first, 300000);
        } else if (mode == 'retry') {
          live.failNext = true;
          await elapse(30);
          expect(find.text('0.001 BTC'), findsOneWidget);
          expectSilent();
          expect(find.text('Balance unverified'), findsOneWidget);
          expect(find.byKey(const ValueKey('asset-BTC')), findsOneWidget);
          expect(find.text('0.001'), findsOneWidget);
          expect(find.textContaining('Last checked'), findsWidgets);
          await elapse(4);
          expect(live.events.length, 2);
          await elapse(1);
          expect(live.events.length, 3);
          expect(find.text('0.003 BTC'), findsOneWidget);
          expectSilent();
        } else {
          for (int i = 0; i < 4; i++) {
            await elapse(31);
          }
          await t.pumpAndSettle();
          expect(find.text('Unlock wallet'), findsOneWidget);
          expect(live.events.length, 4);
        }
      } else if (live is Delayed) {
        if (mode == 'lock') {
          await tap(find.byTooltip('Lock'));
          live.pending.completeError(StateError('late'));
          await t.pumpAndSettle();
          expect(find.text('Unlock wallet'), findsOneWidget);
        } else {
          await press('Receive');
          expect(
            find.text('This address remains valid permanently.'),
            findsOneWidget,
          );
          live.pending.completeError(StateError('offline'));
          await t.pumpAndSettle();
          expect(find.text(vector.a), findsOneWidget);
          await tap(find.byType(BackButton));
          await t.pumpAndSettle();
          expectSilent();
          expect(find.text('— BTC'), findsOneWidget);
          expect(find.text('0 BTC'), findsNothing);
          expect(find.text('No payments yet'), findsNothing);
          expect(find.textContaining('Confirmed'), findsNothing);
          await press('Activity');
          expectSilent();
          expect(find.text('No payments yet'), findsNothing);
          // Backgrounding cancels the pending retry and locks the wallet.
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
          await t.pump();
          await elapse(65);
          expect(live.events, ['read']);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await t.pumpAndSettle();
          expect(find.text('Unlock wallet'), findsOneWidget);
          expect(live.events, ['read']);
        }
      } else if (mode == 'flowPrivacy') {
        await press('Activity');
        await tap(find.text('Received', skipOffstage: false).first);
        await t.pumpAndSettle();
        await tap(find.byTooltip('Save payment'));
        await t.pumpAndSettle();
        expect(find.byTooltip('Unsave payment'), findsOneWidget);
        await press('Add label');
        await t.enterText(find.byKey(const ValueKey('flow-edit')), 'Rent');
        await t.pumpAndSettle();
        await press('Save label');
        expect(find.text('Rent'), findsOneWidget);
        expect(last!.first, 200000);
        expect(last!.last, contains('Rent'));
        final original = t
            .widget<Text>(find.textContaining(RegExp(r'^[a-f0-9]{64}$')))
            .data!;
        // Privacy cover takes precedence over the receipt and sheet animation.
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump();
        expect(find.text('Rent', skipOffstage: false), findsNothing);
        expect(find.text(original, skipOffstage: false), findsNothing);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        await unlock();
        await press('Activity');
        expect(find.text(original), findsNothing);
        await tap(find.byKey(ValueKey('tx-$original'), skipOffstage: false));
        await t.pumpAndSettle();
        expect(find.text(original), findsOneWidget);
        expect(find.text('Rent'), findsOneWidget);
        expect(find.byTooltip('Unsave payment'), findsOneWidget);
        await tap(find.byTooltip('Close'));
        await t.pumpAndSettle();
        await press('Wallet');
        expect(find.text('0.002 BTC'), findsOneWidget);
      } else if (mode == 'settings') {
        await press('Activity');
        expect(find.text('This address only'), findsNothing);
        expect(find.text(vector.a), findsNothing);
        expect(find.text('Received'), findsWidgets);
        await press('Settings');
        for (final label in [
          'Reduce motion',
          'sats',
          'Hide balance on unlock',
        ]) {
          await press(label);
        }
        expect(settings, 7);
        await tap(find.byTooltip('Lock'));
        await t.pumpAndSettle();
        await unlock();
        expect(find.text('Balance hidden'), findsOneWidget);
        await tap(find.byTooltip('Show balance'));
        await t.pumpAndSettle();
        expect(find.text('200,000 sat'), findsOneWidget);
        await press('Settings');
        await press('Hide balance on unlock');
        await press('Reduce motion');
        await press('BTC');
        expect(settings, 0);
      } else {
        await press('Send');
        final field = find.byType(TextField).first;
        final scan = find.byTooltip('Scan QR code');
        expect(find.descendant(of: field, matching: scan), findsOneWidget);
        expect(find.byTooltip('Paste address'), findsNothing);
        String address() => t.widget<TextField>(field).controller!.text;
        await t.enterText(field, vector.a);
        await t.pumpAndSettle();
        expect(address(), vector.a);
        await t.enterText(find.byType(TextField).at(1), '1234');
        await tap(scan);
        if (mode == 'cancel') {
          await t.pump(const Duration(milliseconds: 300));
          expect(
            t.widget<SnugLoader>(find.byType(SnugLoader)).stage,
            SendMotion.camera,
          );
          await press('Cancel');
          expect(find.bySemanticsLabel('Starting camera'), findsNothing);
          await t.pump(const Duration(milliseconds: 150));
          expect(address(), vector.a);
        } else {
          await t.pumpAndSettle();
          if (mode == 'denied') {
            expect(address(), vector.a);
            expect(find.textContaining('Allow camera'), findsOneWidget);
          } else {
            expect(address(), vector.b);
            for (final bad in [
              'bitcoin:${vector.a}?amount=1',
              'wrong',
              'https://example.org',
              '',
            ]) {
              payload = bad;
              await tap(scan);
              await t.pumpAndSettle();
              expect(address(), vector.b);
              expect(find.textContaining('Scan one Bitcoin'), findsOneWidget);
            }
            payload = 'bitcoin:${vector.a}';
            await tap(scan);
            await t.pumpAndSettle();
            expect(address(), vector.a);
          }
        }
        expect(stops, greaterThan(0));
        expect(
          t.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
          '1234',
        );
        expect(live.events, ['read']);
      }
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
