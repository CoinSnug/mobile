import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/halo.dart';
import 'package:coinsnug_btc/wallet.dart';

import 'flow_test.dart' show Offline;

void main() {
  testWidgets(
    'New keys, three random words confirmed, biometric save, unlock and independent recovery',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 760);
      addTearDown(t.view.reset);
      final bus = t.binding.defaultBinaryMessenger;
      Uint8List? saved;
      final live = Offline();
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/local'),
        (c) async => c.method == 'readBalance'
            ? null
            : c.method == 'writeBalance'
            ? true
            : c.method == 'preferences'
            ? 0
            : c.method == 'pending'
            ? ''
            : 'btc-mainnet-v1',
      );
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (c) async {
          if (c.method == 'statusBTC')
            return saved == null ? 'empty' : 'stored';
          if (c.method == 'saveBTC') {
            expect(saved, isNull);
            saved = Uint8List.fromList(c.arguments[1] as Uint8List);
            return [c.method, c.arguments[0], Uint8List.fromList(saved!)];
          }
          expect(c.method, 'openBTC');
          return [c.method, c.arguments, Uint8List.fromList(saved!)];
        },
      );
      Future<void> tap(String label, {String? wait}) async {
        final f = find.text(label);
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pump();
        if (wait != null) {
          if (label == 'Verify' || label == 'Show recovery words') {
            final scene = t.widget<HaloWait>(find.byType(HaloWait));
            expect(
              scene.stage,
              label == 'Show recovery words'
                  ? HaloStage.creating
                  : (t.state(find.byType(Home)) as dynamic).restoring
                  ? HaloStage.restoring
                  : HaloStage.saving,
            );
            expect(find.byType(ActionChip, skipOffstage: false), findsNothing);
            expect(
              find.text('Confirm my backup', skipOffstage: false),
              findsNothing,
            );
            expect(saved, isNull);
          }
          for (int i = 0; i < 200 && find.text(wait).evaluate().isEmpty; i++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)),
            );
            await t.pump(const Duration(milliseconds: 60));
          }
        }
        await t.pumpAndSettle();
      }

      Future<void> enter(List<String> words) async {
        for (final word in words) {
          for (final letter in word.split('')) {
            if (find.widgetWithText(ActionChip, word).evaluate().isNotEmpty)
              break;
            await tap(letter.toUpperCase());
          }
          final chip = find.widgetWithText(ActionChip, word);
          await t.ensureVisible(chip);
          await t.pumpAndSettle();
          await t.tap(chip);
          await t.pumpAndSettle();
        }
      }

      Future<void> verify() async {
        await tap('Verify', wait: 'Receive');
        await tap('Receive');
      }

      Future<void> setup({bool restore = false}) async {
        await t.pumpWidget(BitcoinApp(connect: () => live));
        await t.pumpAndSettle();
        await tap(restore ? 'Restore wallet' : 'Create wallet');
        await t.ensureVisible(find.byType(Checkbox));
        await t.pumpAndSettle();
        await t.tap(find.byType(Checkbox));
        await t.pumpAndSettle();
      }

      await setup();
      await tap('Show recovery words', wait: 'Write down all 24 words');
      final words = t
          .widgetList<Text>(find.byType(Text))
          .map((e) => e.data ?? '')
          .where((s) => RegExp(r'^\d+\. [a-z]+$').hasMatch(s))
          .map((s) => s.split(' ').last)
          .toList();
      expect(words.length, 24);
      final address = deriveAddress(
        words.map((w) => backupEnglish.indexOf(w)).toList(),
      );
      await tap('Confirm my backup');
      List<int> ranks() => t
          .widgetList<Text>(find.byType(Text))
          .map((e) => e.data ?? '')
          .where((s) => RegExp(r'^Word [0-9]+$').hasMatch(s))
          .map((s) => int.parse(s.split(' ').last))
          .toList();
      final positions = ranks();
      expect(positions.length, 3);
      expect(positions.toSet().length, 3);
      expect(positions, everyElement(inInclusiveRange(1, 24)));
      final selected = [for (final n in positions) words[n - 1]];
      expect(find.text('Verify'), findsNothing);
      await enter([
        ...selected.take(2),
        selected.last == 'zoo' ? 'able' : 'zoo',
      ]);
      await tap('Verify');
      expect(saved, isNull);
      expect(find.textContaining('didn’t match'), findsOneWidget);
      expect(ranks(), positions);
      await enter(selected.take(2).toList());
      expect(find.text('Verify'), findsNothing);
      await tap('Undo');
      await enter(selected.skip(1).toList());
      await verify();
      expect(live.events.last, 'read');
      expect(find.text(address), findsOneWidget);
      await t.tap(find.byTooltip('Lock'));
      await t.pumpAndSettle();
      await tap('Unlock wallet', wait: 'Receive');
      await tap('Receive');
      expect(find.text(address), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      saved = null;
      await setup(restore: true);
      await tap('Enter recovery words');
      await enter(words.take(3).toList());
      expect(find.text('Verify'), findsNothing);
      await enter(words.skip(3).toList());
      await verify();
      expect(live.events.last, 'read');
      expect(find.text(address), findsOneWidget);
      expect(live.events, ['read', 'read', 'read']);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
