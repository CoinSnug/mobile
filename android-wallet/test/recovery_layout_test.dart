import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test.dart' show Offline;

void main() {
  for (final size in [const Size(320, 640), const Size(430, 900)]) {
    testWidgets('Private keyboard stays still at ${size.width} dp', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      final bus = t.binding.defaultBinaryMessenger;
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/local'),
        (call) async {
          expectSync(call.method, 'checkStorage');
          return 'btc-mainnet-v1';
        },
      );
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (call) async {
          expectSync(call.method, 'statusBTC');
          return 'empty';
        },
      );
      final offline = Offline();
      await t.pumpWidget(BitcoinApp(connect: () => offline));
      await t.pumpAndSettle();
      for (final f in [
        find.text('Restore wallet'),
        find.byType(Checkbox),
        find.text('Enter recovery words'),
      ]) {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      expect(find.byType(TextField), findsNothing);
      final keys = [
        for (final ch in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split(''))
          find.widgetWithText(TextButton, ch),
      ];
      final bounds = keys.map(t.getRect).toList();
      for (final key in bounds) {
        expect(key.width, greaterThanOrEqualTo(48));
        expect(key.height, greaterThanOrEqualTo(48));
        expect(key.right, lessThanOrEqualTo(size.width));
        expect(key.bottom, lessThanOrEqualTo(size.height));
      }
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      for (final label in ['Z', 'Undo']) {
        await t.tap(find.text(label));
        await t.pump();
        expect(keys.map(t.getRect), orderedEquals(bounds));
        await t.pumpAndSettle();
        expect(keys.map(t.getRect), orderedEquals(bounds));
        expect(
          find.byType(ActionChip),
          label == 'Z' ? findsWidgets : findsNothing,
        );
      }
      expect(offline.events, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
