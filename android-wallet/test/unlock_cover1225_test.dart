import 'dart:async';

import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;
import 'resume1221_test.dart' show background, foreground, nativeLock;
import 'wallet_test.dart' as vector;

enum _Case {
  success,
  systemQuiet,
  savedQuiet,
  denied,
  backgroundDuringApproval,
  backgroundDuringRead,
  captureDuringRead,
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final cover = find.byKey(const ValueKey('unlock-cover'));
  final art = find.byWidgetPredicate(
    (w) => const [
      ValueKey('entry-welcome'),
      ValueKey('entry-quiet'),
      ValueKey('entry-choice'),
    ].contains(w.key),
    skipOffstage: false,
  );
  final unlock = find.text('Unlock wallet');
  final dashboard = find.text('Send');

  for (final scenario in _Case.values) {
    testWidgets('Device authentication handoff · ${scenario.name}', (t) async {
      final app = MotionFixture();
      final savedQuiet = scenario == _Case.savedQuiet;
      final systemQuiet = scenario == _Case.systemQuiet;
      await app.start(t, systemQuiet: systemQuiet, savedQuiet: savedQuiet);
      await t.pumpAndSettle();
      expect(art, findsOneWidget);
      expect(unlock.hitTestable(), findsOneWidget);
      final approval = Completer<Object?>();
      final balance = Completer<Object?>();
      final calls = <String>[];
      final bus = t.binding.defaultBinaryMessenger;
      String? token;
      var coveredBeforePrompt = false;
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (call) async {
          calls.add(call.method);
          switch (call.method) {
            case 'statusBTC':
              return 'stored';
            case 'cancel1120':
              expectSync(call.arguments, token);
              return null;
            case 'openBTC':
              token = call.arguments as String;
              // The Android shield can disappear before the vault answers.
              // Commit the public frame before even requesting device authentication.
              coveredBeforePrompt =
                  cover.evaluate().isNotEmpty && art.evaluate().isEmpty;
              return approval.future;
            default:
              throw StateError(call.method);
          }
        },
      );
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/local'),
        (call) async {
          calls.add(call.method);
          return switch (call.method) {
            'checkStorage' => 'btc-mainnet-v1',
            'pending' => '',
            'preferences' => savedQuiet ? 4 : 0,
            'readBalance' => await balance.future,
            'writeBalance' => true,
            _ => throw StateError(call.method),
          };
        },
      );

      void expectCovered() {
        expect(cover, findsOneWidget);
        expect(art, findsNothing);
        expect(unlock, findsNothing);
        expect(find.text('Delete wallet'), findsNothing);
        expect(find.text('Wallet options'), findsNothing);
        for (final key in ['tuck', 'silk-wave', 'setup-infinity']) {
          expect(find.byKey(ValueKey(key), skipOffstage: false), findsNothing);
        }
        expect(dashboard, findsNothing);
        expect(app.service.events, isEmpty);
      }

      await t.tap(unlock);
      await t.pump();
      expect(token, isNotNull);
      expect(coveredBeforePrompt, isTrue);
      expectCovered();
      final change = t.binding.handleAppLifecycleStateChanged;
      change(AppLifecycleState.inactive);
      await t.pump(const Duration(milliseconds: 190));
      expectCovered();

      if (scenario == _Case.backgroundDuringApproval) {
        change(AppLifecycleState.hidden);
        change(AppLifecycleState.paused);
        await t.pump();
        foreground(t);
        approval.complete(['openBTC', token, vector.fixture()]);
        await t.pumpAndSettle();
        expect(calls, contains('cancel1120'));
        expect(calls, isNot(contains('readBalance')));
      } else {
        change(AppLifecycleState.resumed);
        await t.pump();
        expectCovered();
        await t.pump(const Duration(milliseconds: 300));
        expectCovered();
        if (scenario == _Case.denied) {
          approval.complete('cancelled');
          await t.pumpAndSettle();
          expect(calls, isNot(contains('pending')));
        } else {
          approval.complete(['openBTC', token, vector.fixture()]);
          await t.pump();
          expectCovered();
          // Address rebuilding runs off the fake clock.
          for (var n = 0; n < 200 && !calls.contains('readBalance'); n++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 25)),
            );
            await t.pump();
            expectCovered();
          }
          expect(calls, contains('readBalance'));
          for (var i = 0; i < 8; i++) {
            await t.pump(const Duration(milliseconds: 80));
            expectCovered();
          }

          if (scenario == _Case.backgroundDuringRead) {
            background(t);
            await t.pump();
            foreground(t);
          } else if (scenario == _Case.captureDuringRead) {
            await nativeLock(t, 'lockForCapture');
            await nativeLock(t, 'showLock');
          }
          balance.complete(null);
          await t.pump();
          if (scenario == _Case.success || systemQuiet || savedQuiet) {
            // No intermediate lock frame, including on the first paint.
            for (var n = 0; n < 8; n++) {
              expect(art, findsNothing);
              expect(unlock, findsNothing);
              expect(
                cover.evaluate().isNotEmpty || dashboard.evaluate().isNotEmpty,
                isTrue,
              );
              await t.pump(const Duration(milliseconds: 16));
            }
            await t.pumpAndSettle();
            expect(cover, findsNothing);
            expect(dashboard.hitTestable(), findsOneWidget);
            expect(app.service.events, ['read']);
            if (systemQuiet || savedQuiet) expect(app.cues, isEmpty);
            await t.pumpWidget(const SizedBox.shrink());
            return;
          }
          await t.pumpAndSettle();
        }
      }
      expect(cover, findsNothing);
      expect(art, findsOneWidget);
      expect(
        unlock.hitTestable(),
        findsOneWidget,
        reason: 'Retry action should remain visible at ${t.getRect(unlock)}',
      );
      expect(dashboard, findsNothing);
      expect(app.service.events, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    }, variant: android);
  }
}
