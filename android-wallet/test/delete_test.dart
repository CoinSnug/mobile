import 'dart:async';

import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

enum _Case {
  deleted,
  cancelled,
  authError,
  pendingBeforeWarning,
  pendingBeforeApproval,
  pendingDuringApproval,
  storageError,
  background,
  lateReply,
  keepWallet,
}

void main() {
  for (final scenario in _Case.values) {
    testWidgets('Lock screen removal · ${scenario.name}', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      addTearDown(t.view.reset);
      final bus = t.binding.defaultBinaryMessenger;
      final lateResponse = Completer<String>();
      final requests = <Object?>[];
      final cancellations = <Object?>[];
      var saved = true;
      var checks = 0;
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/local'),
        (call) async {
          if (call.method == 'checkStorage') return 'btc-mainnet-v1';
          expectSync(call.method, 'pending');
          expectSync(call.arguments, isNull);
          checks++;
          if (scenario == _Case.storageError) {
            throw PlatformException(code: 'unreadable');
          }
          if (scenario == _Case.pendingBeforeWarning ||
              (scenario == _Case.pendingBeforeApproval && checks == 2)) {
            return 'blocked';
          }
          return '';
        },
      );
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (call) async {
          if (call.method == 'statusBTC') return saved ? 'stored' : 'empty';
          if (call.method == 'cancel1120') {
            cancellations.add(call.arguments);
            return null;
          }
          expectSync(call.method, 'deleteBTC');
          requests.add(call.arguments);
          expectSync(checks, requests.length * 2);
          if (scenario == _Case.lateReply) return lateResponse.future;
          if (scenario == _Case.authError) {
            throw PlatformException(code: 'unavailable');
          }
          if (scenario == _Case.pendingDuringApproval) return 'pending';
          if (scenario == _Case.deleted) {
            saved = false;
            return 'deleted';
          }
          return 'cancelled';
        },
      );

      Future<void> tap(Finder target, {bool settle = true}) async {
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pump();
        if (settle) await t.pumpAndSettle();
      }

      Future<void> press(String label) => tap(find.text(label));

      void expectLocked() {
        expect(find.text('Unlock wallet'), findsOneWidget);
        expect(find.text('Wallet options'), findsOneWidget);
        expect(find.text('Delete wallet'), findsNothing);
        expect(find.text('Create wallet'), findsNothing);
        expect(find.text('DELETE'), findsNothing);
        expect(find.byType(TextField), findsNothing);
      }

      void privateWarning() {
        expect(find.textContaining('Balance unverified'), findsOneWidget);
        expect(find.textContaining(' BTC'), findsNothing);
        expect(find.text('Keep wallet'), findsOneWidget);
      }

      Future<void> advance() async {
        expect(find.text('Delete wallet?'), findsOneWidget);
        privateWarning();
        expect(find.textContaining('Without your recovery words'), findsOneWidget);
        expect(t.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
        await press('Continue to final warning');
        expect(find.byType(TextField), findsNothing);
        await tap(find.byType(Checkbox));
        await press('Continue to final warning');
        expect(find.text('Remove from this phone?'), findsOneWidget);
        privateWarning();
        expect(find.text('Type DELETE to confirm'), findsOneWidget);
        expect(find.text('0 / 24'), findsNothing);
        expect(find.byType(ActionChip), findsNothing);
        expect(
          t.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty,
        );
      }

      await t.pumpWidget(const BitcoinApp());
      await t.pumpAndSettle();
      expectLocked();
      await press('Wallet options');
      await press('Delete wallet');
      expect(requests, isEmpty);
      expect(checks, 1);
      if (scenario == _Case.pendingBeforeWarning ||
          scenario == _Case.storageError) {
        expectLocked();
        expect(find.textContaining('pending payment'), findsOneWidget);
        expect(find.byType(Checkbox), findsNothing);
        return;
      }
      await advance();
      for (final wrong in ['delete', 'DELET', 'DELETE ']) {
        await t.enterText(find.byType(TextField), wrong);
        await t.pumpAndSettle();
        await press('Delete permanently');
        expect(checks, 1);
        expect(requests, isEmpty);
      }
      await t.enterText(find.byType(TextField), 'DELETE');
      await t.pumpAndSettle();
      expect(requests, isEmpty);
      if (scenario == _Case.keepWallet) {
        await press('Keep wallet');
      } else if (scenario == _Case.background) {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump();
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
      } else if (scenario == _Case.lateReply) {
        await tap(find.text('Delete permanently'), settle: false);
        expect(requests, hasLength(1));
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await t.pump();
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        expectLocked();
        expect(cancellations, [(requests.single as List).first]);
        // An old approval reply cannot change a freshly checked stored wallet.
        lateResponse.complete('deleted');
        await t.pumpAndSettle();
        expect(find.text('Wallet removed from this phone.'), findsNothing);
      } else {
        await press('Delete permanently');
      }
      final blocked = [
        _Case.pendingBeforeApproval,
        _Case.keepWallet,
        _Case.background,
      ].contains(scenario);
      expect(requests, hasLength(blocked ? 0 : 1));
      expect(
        checks,
        [_Case.keepWallet, _Case.background].contains(scenario) ? 1 : 2,
      );
      if (scenario == _Case.deleted) {
        expect(find.text('Create wallet'), findsOneWidget);
        expect(find.text('Restore wallet'), findsOneWidget);
        expect(find.text('Delete wallet'), findsNothing);
        expect(find.text('DELETE'), findsNothing);
      } else {
        expectLocked();
      }
      if (scenario == _Case.cancelled) {
        // Cancelled approval must discard both the typed text and the nonce.
        await press('Wallet options');
        await press('Delete wallet');
        await advance();
        await t.enterText(find.byType(TextField), 'DELETE');
        await t.pumpAndSettle();
        await press('Delete permanently');
        expectLocked();
        expect(requests, hasLength(2));
      }
      final tokens = <String>{};
      for (final request in requests) {
        expect(request, [matches(RegExp(r'^[0-9a-f]{64}$')), 'DELETE']);
        expect(tokens.add((request as List).first as String), isTrue);
      }
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
