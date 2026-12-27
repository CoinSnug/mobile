import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/pending_sends.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fixtures112.dart';
import 'flow_test.dart' show Offline;
import 'native_rpc_test.dart' show Stub;
import 'wallet_test.dart' as vector;

void main() {
  final h = history112(address: BitcoinAddress.parse(vector.a)!, pending: 0);
  final p = Plan.maximum(vector.a, spendable(h), vector.b, 2);
  final box = Outbox.empty.prepare(p, now: DateTime.utc(2024)).dispatch;
  final back = box.returnPlan(h, p.txid, 2);
  for (final mode in ['approve', 'reject', 'persist', 'reopen']) {
    testWidgets(
      'Bitcoin Max return through Activity · $mode',
      (t) async {
        t.view
          ..physicalSize = const Size(393, 852)
          ..devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final bus = t.binding.defaultBinaryMessenger;
        final btc = Offline();
        final events = <String>[];
        final markers = <String, String>{
          if (mode == 'reopen') p.txid: '${back.txid}:2',
        };
        final services = Stub();
        var journal = box.raw;
        bus.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/observations'),
          (c) async => switch (c.method) {
            'bindAccounts' => true,
            'history' => {'tip': 1000, 'rows': [], 'complete': true},
            _ => false,
          },
        );
        bus.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/vault'),
          (c) async {
            if (c.method == 'statusBTC') return 'stored';
            if (c.method != 'openBTC') {
              events.add(c.method);
              if (c.method != 'returnBTC' || mode == 'reject')
                return 'cancelled';
            }
            return [c.method, c.arguments, vector.fixture()];
          },
        );
        bus.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/local'),
          (c) async {
            switch (c.method) {
              case 'checkStorage':
                return 'btc-mainnet-v1';
              case 'readBalance':
                return null;
              case 'preferences':
                return 0;
              case 'writeBalance':
                return true;
              case 'pending':
                return journal;
              case 'readTokens':
                return [];
              case 'readNativeHolds':
                return <String, String>{};
              case 'readBitcoinReturns':
                return markers;
              case 'replacePending':
                throw StateError('A return must retain the original');
              case 'markBitcoinReturn':
                expectSync(c.arguments, [
                  vector.a,
                  journal,
                  p.txid,
                  '${back.txid}:2',
                ]);
                events.add('mark');
                if (mode == 'persist') return false;
                markers[p.txid] = '${back.txid}:2';
                btc.reserved = back.txid;
                return true;
              default:
                throw StateError(c.method);
            }
          },
        );
        Future<void> wait(Finder target) async {
          for (int i = 0; i < 200 && target.evaluate().isEmpty; i++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)),
            );
            await t.pump(const Duration(milliseconds: 25));
          }
          expect(target, findsOneWidget);
          await t.pumpAndSettle();
        }

        Future<void> tap(Finder target) async {
          await t.ensureVisible(target);
          await t.pumpAndSettle();
          await t.tap(target);
          await t.pumpAndSettle();
        }

        await t.pumpWidget(
          BitcoinApp(connect: () => btc, nativeConnect: () => services.rpc),
        );
        await t.pumpAndSettle();
        await t.tap(find.text('Unlock wallet'));
        await wait(find.text('Receive'));
        await tap(find.text('Activity').last);
        await tap(find.byKey(const ValueKey('filter-BTC')));
        await tap(find.byKey(ValueKey('tx-BTC:${p.txid}')));
        if (mode == 'reopen')
          expect(find.text('Review same transaction'), findsNothing);
        await tap(
          find.text(mode == 'reopen' ? 'Review same return' : 'Recover funds'),
        );
        expect(find.text('Review Bitcoin return'), findsOneWidget);
        expect(events, isEmpty);
        expect(btc.events, isNot(contains('post')));
        await tap(find.text('Approve Bitcoin return'));
        if (mode == 'approve' || mode == 'reopen') {
          await wait(find.textContaining('Return submitted.'));
          expect(events, ['returnBTC', 'mark']);
          expect(btc.events.where((e) => e == 'post'), hasLength(1));
          expect(find.text('Review same transaction'), findsNothing);
        } else {
          await wait(
            find.textContaining(
              mode == 'reject'
                  ? 'Return stopped'
                  : 'This payment could still confirm.',
            ),
          );
          if (mode == 'persist') {
            for (var i = 0; i < 150 && !events.contains('mark'); i++) {
              await t.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 12)),
              );
              await t.pump(const Duration(milliseconds: 20));
            }
          }
          expect(events, ['returnBTC', if (mode == 'persist') 'mark']);
          expect(btc.events, isNot(contains('post')));
        }
        expect(journal, box.raw);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }
}
