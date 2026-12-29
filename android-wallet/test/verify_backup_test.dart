import 'package:coinsnug_btc/network_fees.dart';
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/live.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'wallet_test.dart' as vector;

/// The normal unlock refresh fails offline. No verification input should cause
/// a second request, including a lookup of the address of another backup.
class _Disconnected extends Live {
  final List<String> calls = [];

  @override
  Future<AddressHistory> sync(String owner) async {
    calls.add(owner == vector.a ? 'refresh' : 'unexpected address');
    throw StateError('offline');
  }

  @override
  Future<NetworkFees> fees() async {
    calls.add('fee');
    throw StateError('offline');
  }

  @override
  Future<void> broadcast(
    String wire,
    String expected, {
    required Future<void> Function() beforeWrite,
  }) async {
    await beforeWrite();
    calls.add('broadcast');
    throw StateError('offline');
  }
}

void main() {
  for (final scenario in [
    'match',
    'match with overdue reminder',
    'different wallet',
    'back and lock',
    'timeout',
  ]) {
    testWidgets('Offline recovery check · $scenario', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = scenario == 'timeout'
          ? const Size(320, 640)
          : const Size(390, 844);
      addTearDown(t.view.reset);
      final network = _Disconnected();
      final bus = t.binding.defaultBinaryMessenger;
      final writes = <String>[];
      final folioWrites = <Object?>[];
      final folioReads = <Object?>[];
      final reminder = scenario == 'match with overdue reminder';
      final match = scenario == 'match' || reminder;
      var folio = reminder || scenario == 'different wallet'
          ? <Object?>[20220131, 6, 20220131]
          : <Object?>[0, 0, 0];
      int today() {
        final now = DateTime.now();
        return now.year * 10000 + now.month * 100 + now.day;
      }

      final vaultCalls = <String>[];
      final clipboard = <String>[];
      var opens = 0;
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/local'),
        (call) async {
          switch (call.method) {
            case 'checkStorage':
              return 'btc-mainnet-v1';
            case 'pending':
              return '';
            case 'preferences':
              return 0;
            case 'readFolio':
              folioReads.add(call.arguments);
              return folio;
            case 'writeFolio':
              folioWrites.add(call.arguments);
              folio = (call.arguments as List).sublist(1);
              return true;
            case 'readBalance':
              return null;
            default:
              writes.add(call.method);
              throw StateError('Unexpected local operation');
          }
        },
      );
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (call) async {
          if (call.method == 'statusBTC') return 'stored';
          vaultCalls.add(call.method);
          if (call.method != 'openBTC')
            throw StateError('Unexpected vault operation');
          return [call.method, call.arguments, vector.fixture()];
        },
      );
      bus.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method.startsWith('Clipboard.')) clipboard.add(call.method);
        return null;
      });

      Future<void> tap(Finder finder, {String? until}) async {
        await t.ensureVisible(finder);
        await t.pumpAndSettle();
        await t.tap(finder);
        await t.pump();
        if (until != null) {
          // Derivation runs on an isolate outside the Flutter test clock.
          for (int i = 0; i < 200 && find.text(until).evaluate().isEmpty; i++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 40)),
            );
            await t.pump();
          }
          expect(find.text(until), findsOneWidget);
        }
        await t.pumpAndSettle();
      }

      Future<void> unlock() async {
        await tap(find.text('Unlock wallet'), until: 'Receive');
        opens++;
        await tap(find.text('Settings'));
      }

      Future<void> start() async {
        expect(find.byKey(const ValueKey('folio-title')), findsOneWidget);
        await tap(find.text('Review backup'));
        await tap(find.text('Verify backup'));
        expect(
          find.textContaining('One backup covers all your networks'),
          findsOneWidget,
        );
        expect(find.text('0 / 24'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(find.text('Verify'), findsNothing);
        expect(find.textContaining('Last word'), findsNothing);
      }

      Future<void> enter(Iterable<int> indices) async {
        for (final index in indices) {
          final word = backupEnglish[index];
          final choice = find.widgetWithText(ActionChip, word);
          for (final letter in word.split('')) {
            if (choice.evaluate().isNotEmpty) break;
            await tap(find.text(letter.toUpperCase()));
          }
          await tap(choice);
        }
      }

      void checkIsolation() {
        expect(writes, isEmpty);
        expect(folioReads, isNotEmpty);
        expect(folioReads, everyElement(vector.a));
        if (!match) expect(folioWrites, isEmpty);
        expect(clipboard, isEmpty);
        expect(vaultCalls, List.filled(opens, 'openBTC'));
        expect(network.calls, List.filled(opens, 'refresh'));
      }

      final original = backupIndices(vector.fixture());
      await t.pumpWidget(BitcoinApp(connect: () => network));
      await t.pumpAndSettle();
      await unlock();
      if (reminder) expect(find.text('Backup check due'), findsOneWidget);
      await start();
      if (match) {
        await enter(original.take(23));
        expect(find.text('23 / 24'), findsOneWidget);
        expect(find.text('Verify'), findsNothing);
        // Changing one checksum bit invalidates the final fixture word.
        await enter([original.last ^ 1]);
        expect(
          find.textContaining('Check the words and order.'),
          findsOneWidget,
        );
        expect(
          t
              .widget<FilledButton>(find.widgetWithText(FilledButton, 'Verify'))
              .onPressed,
          isNull,
        );
        await tap(find.text('Undo'));
        await enter([original.last]);
        expect(find.text('24 / 24'), findsOneWidget);
        expect(folioWrites, isEmpty);
        final before = today();
        await tap(find.text('Verify'), until: 'Backup verified');
        expect(
          find.textContaining('The same 24 words restore your accounts'),
          findsOneWidget,
        );
        // Save only a calendar date and reminder fields. Recovery words,
        // derived secrets and backup material must stay out of storage.
        expect(folioWrites, [
          [
            vector.a,
            anyOf(before, today()),
            reminder ? 6 : 0,
            reminder ? folio.first : 0,
          ],
        ]);
        expect(find.textContaining('Last word'), findsNothing);
        await tap(find.text('Done'));
        expect(find.byKey(const ValueKey('folio-title')), findsOneWidget);
        expect(find.textContaining('Last checked'), findsOneWidget);
        expect(find.text('Backup check due'), findsNothing);
        expect(folioWrites, hasLength(1));
        if (reminder) {
          await tap(find.text('Review backup'));
          expect(find.text('Every 6 months'), findsOneWidget);
        }
      } else if (scenario == 'different wallet') {
        final other = backupIndices(
          Uint8List.fromList(vector.fixture().reversed.toList()),
        );
        expect(backupValid(other), isTrue);
        await enter(other);
        await tap(find.text('Verify'), until: 'Backup doesn’t match');
        expect(find.text('Backup verified'), findsNothing);
        expect(find.text(vector.b), findsNothing);
        expect(find.textContaining('Last word'), findsNothing);
        await tap(find.text('Try again'));
        expect(find.text('0 / 24'), findsOneWidget);
        expect(find.text('Verify'), findsNothing);
      } else {
        await enter(original.take(2));
        expect(find.text('2 / 24'), findsOneWidget);
        if (scenario == 'back and lock') {
          await tap(find.byType(BackButton));
          await start();
          await enter(original.take(1));
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          await t.pump();
          expect(find.text('1 / 24'), findsNothing);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        } else {
          await t.pump(const Duration(seconds: 121));
        }
        await t.pumpAndSettle();
        expect(find.text('Unlock wallet'), findsOneWidget);
        expect(find.textContaining('Last word'), findsNothing);
        checkIsolation();
        await unlock();
        await start();
      }
      checkIsolation();
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
