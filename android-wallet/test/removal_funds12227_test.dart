import 'dart:async';

import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'accounting11821_test.dart' as data;
import 'fixtures112.dart';
import 'wallet_test.dart' as vector;

class _Fixture extends data.Simulated {
  _Fixture() : super(data.original);
  // A read following unlock can differ from the snapshot at deletion time.
  int reads = 0;
  int approvals = 0;
  AddressHistory? next;
  Completer<AddressHistory>? delayed;
  @override
  Future<AddressHistory> sync(String address) async {
    reads++;
    expectSync(address, vector.a);
    if (reads == 1) return data.original;
    if (delayed != null) return delayed!.future;
    if (next == null) throw TimeoutException('Unavailable');
    return next!;
  }

  Future<void> open(WidgetTester t, {required bool hidden}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    addTearDown(t.view.reset);
    final bus = t.binding.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/local'),
      (c) async => switch (c.method) {
        'checkStorage' => 'btc-mainnet-v1',
        'preferences' => hidden ? 1 : 0,
        'readFolio' => [0, 0, 0],
        'readBalance' => null,
        'writeBalance' => true,
        'pending' => '',
        _ => throw StateError(c.method),
      },
    );
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/vault'),
      (c) async {
        if (c.method == 'statusBTC') return 'stored';
        if (c.method == 'openBTC')
          return [c.method, c.arguments, vector.fixture()];
        approvals++;
        throw StateError('No approval expected');
      },
    );
    await t.pumpWidget(BitcoinApp(connect: () => this));
    await t.pumpAndSettle();
    final unlock = find.text('Unlock wallet');
    await t.ensureVisible(unlock);
    await t.pumpAndSettle();
    await t.tap(unlock);
    for (int i = 0; i < 300 && find.text('Settings').evaluate().isEmpty; i++) {
      await t.pump();
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 35)),
      );
    }
    await t.pumpAndSettle();
    expect(reads, 1);
    await data.tap(t, 'Settings');
  }
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  for (final count in [64, 65]) {
    testWidgets('Max shows residual before approval for $count deposits', (
      t,
    ) async {
      final h = data.Harness(data.allPages(count), '');
      await h.open(t);
      await data.tap(t, 'Send');
      await t.enterText(find.byType(TextField).first, vector.b);
      await t.pumpAndSettle();
      await data.tap(t, 'Max');
      final warning = find.textContaining(
        'Max leaves 0.001 BTC in this wallet',
      );
      expect(warning, count == 65 ? findsOneWidget : findsNothing);
      await data.tap(t, 'Review payment');
      expect(find.text('Confirm and send'), findsOneWidget);
      expect(warning, count == 65 ? findsOneWidget : findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    }, variant: android);
  }
  final incoming = history112(count: 0, address: data.owner);
  final multiple = history112(count: 2, address: data.owner);
  final empty = history112(count: 0, pending: 0, address: data.owner);
  final scenarios = <String, (AddressHistory?, String)>{
    'funded': (data.original, 'Confirmed balance · 0.001 BTC'),
    'incoming': (incoming, 'Incoming · 0.000005 BTC'),
    'hidden': (
      multiple,
      'This wallet still holds Bitcoin. An incoming Bitcoin payment',
    ),
    'offline': (null, 'Balance unverified'),
    'other address': (history112(), 'Balance unverified'),
    'truncated': (
      history112(address: data.owner, count: 26),
      'Balance unverified',
    ),
    'new receipt': (empty, 'Your coins and tokens stay on their networks'),
    'connection lost': (data.original, 'Confirmed balance · 0.001 BTC'),
    'cancel recheck': (data.original, 'Confirmed balance · 0.001 BTC'),
  };
  for (final caseName in scenarios.keys) {
    testWidgets('Removal checks again and protects amounts · $caseName', (
      t,
    ) async {
      final fixture = _Fixture();
      final (snapshot, expected) = scenarios[caseName]!;
      await fixture.open(t, hidden: caseName == 'hidden');
      fixture.next = snapshot;
      await data.tap(t, 'Delete wallet');
      expect(fixture.reads, 2);
      void warning() {
        expect(find.textContaining(expected), findsOneWidget);
        if (caseName == 'hidden' || expected == 'Balance unverified') {
          expect(find.textContaining(' BTC'), findsNothing);
          expect(find.bySemanticsLabel(RegExp(r'\d BTC')), findsNothing);
        }
      }

      warning();
      expect(
        find.textContaining('The same 24 words restore your accounts'),
        findsOneWidget,
      );
      expect(
        find.textContaining('won’t move funds or cancel payments'),
        findsOneWidget,
      );
      expect(find.textContaining('your Bitcoin'), findsNothing);
      await t.ensureVisible(find.byType(Checkbox));
      await t.pumpAndSettle();
      await t.tap(find.byType(Checkbox));
      await t.pumpAndSettle();
      await data.tap(t, 'Continue to final warning');
      expect(find.text('Type DELETE to confirm'), findsOneWidget);
      expect(
        find.textContaining('coins and tokens on every network'),
        findsOneWidget,
      );
      if (snapshot != empty) warning();
      if ([
        'new receipt',
        'connection lost',
        'cancel recheck',
      ].contains(caseName)) {
        await t.enterText(find.byType(TextField), 'DELETE');
        await t.pumpAndSettle();
        if (caseName == 'cancel recheck') {
          fixture.delayed = Completer<AddressHistory>();
          await t.ensureVisible(find.text('Delete permanently'));
          await t.pumpAndSettle();
          await t.tap(find.text('Delete permanently'));
          await t.pump(const Duration(milliseconds: 350));
          await t.tap(find.byType(BackButton));
          await t.pumpAndSettle();
          fixture.delayed!.complete(snapshot!);
          await t.pumpAndSettle();
          expect(find.byKey(const ValueKey('folio-title')), findsOneWidget);
          expect(find.text('DELETE'), findsNothing);
        } else {
          fixture.next = caseName == 'new receipt' ? incoming : null;
          await data.tap(t, 'Delete permanently');
          expect(
            find.textContaining(
              caseName == 'new receipt'
                  ? 'Incoming · 0.000005 BTC'
                  : 'Balance unverified',
            ),
            findsOneWidget,
          );
          expect(t.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
          expect(find.byType(TextField), findsNothing);
        }
        expect(fixture.reads, 3);
      }
      expect(fixture.approvals, 0);
      await t.pumpWidget(const SizedBox.shrink());
    }, variant: android);
  }
}
