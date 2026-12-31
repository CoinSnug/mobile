import 'dart:async';

import 'package:coinsnug_btc/entry_screen.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final state in [
    'stored',
    'absent',
    'setup',
    'empty',
    'lost',
    'blocked',
    'busy',
    'interrupted',
    'stale',
  ]) {
    testWidgets('Automatic wallet routing $state', (t) async {
      final messenger = t.binding.defaultBinaryMessenger;
      final gate = Completer<String>();
      var calls = 0;
      var attempts = 0;
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/local'),
        (call) async {
          expectSync(call.method, 'checkStorage');
          attempts++;
          return state == 'blocked' && attempts == 1
              ? 'blocked'
              : 'btc-mainnet-v1';
        },
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (call) async {
          expectSync(call.method, 'statusBTC');
          calls++;
          if (calls == 1 && state != 'blocked') return gate.future;
          return 'stored';
        },
      );
      void neutral() {
        for (final label in [
          'Create wallet',
          'Restore wallet',
          'Unlock wallet',
          'Wallet options',
          'Delete wallet',
          'Check storage',
          'Checking…',
        ]) {
          expect(find.text(label), findsNothing);
        }
      }

      await t.pumpWidget(const BitcoinApp());
      await t.pump();
      neutral();
      if (state == 'stale') {
        expect(calls, 1);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump();
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pump();
        await t.pumpAndSettle();
        expect(find.text('Unlock wallet'), findsOneWidget);
      }
      gate.complete(state == 'stale' ? 'empty' : state);
      await t.pump();
      if (state == 'interrupted' || state == 'busy') {
        // The delayed mark intentionally doesn't schedule frames while the
        // initial 120ms storage retry is outstanding. Advance fake time.
        await t.pump(const Duration(milliseconds: 119));
        expect(calls, 1);
        neutral();
        await t.pump(const Duration(milliseconds: 1));
        expect(calls, 2);
      }
      await t.pumpAndSettle();
      if (state == 'lost' || state == 'blocked' || state == 'setup') {
        if (state == 'setup')
          expect(find.text('Set up a screen lock'), findsOneWidget);
        neutral();
        if (state == 'blocked') expect(calls, 0);
        await t.ensureVisible(find.text('Try again'));
        await t.pumpAndSettle();
        await t.tap(find.text('Try again'));
        await t.pumpAndSettle();
      }
      final empty = state == 'absent' || state == 'empty';
      for (final label in ['Create wallet', 'Restore wallet']) {
        expect(find.text(label), empty ? findsOneWidget : findsNothing);
      }
      for (final label in ['Unlock wallet', 'Wallet options']) {
        expect(find.text(label), empty ? findsNothing : findsOneWidget);
      }
      expect(find.text('Check storage'), findsNothing);
      expect(find.textContaining('Unlock to see'), findsNothing);
      expect(
        find.textContaining('balance updates automatically'),
        findsNothing,
      );
      expect(find.textContaining('Self-custody'), findsNothing);
      final screen = t.widget<EntryScreen>(find.byType(EntryScreen));
      expect(screen.kind, empty ? EntryKind.choice : EntryKind.quiet);
      expect(find.text('Delete wallet'), findsNothing);
      expect(find.text('Welcome', skipOffstage: false), findsNothing);
      expect(find.text('Set up your'), empty ? findsOneWidget : findsNothing);
      expect(find.text('locked'), empty ? findsNothing : findsOneWidget);
      expect(
        find.text('Your balance and activity are hidden.'),
        empty ? findsNothing : findsOneWidget,
      );
      expect(
        find.byKey(ValueKey(empty ? 'setup-infinity' : 'silk-wave')),
        findsOneWidget,
      );
      expect(find.byTooltip('Privacy and support'), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is Image && w.fit == BoxFit.cover),
        findsNothing,
      );
      expect(
        calls,
        ['setup', 'stale', 'lost', 'busy', 'interrupted'].contains(state)
            ? 2
            : 1,
      );
    });
  }
}
