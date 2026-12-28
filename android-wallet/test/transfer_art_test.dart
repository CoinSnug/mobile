import 'dart:typed_data';

import 'package:coinsnug_btc/qr.dart';
import 'package:coinsnug_btc/transfer_art.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;
import 'wallet_test.dart' as vector;

void main() {
  const mosaic = TransferArt.mosaic();
  const orbit = TransferArt.orbit(cardSide: 277, compact: false);
  final art = find.byType(TransferArt);
  final surface = find.descendant(
    of: art,
    matching: find.byType(RepaintBoundary),
  );
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  Widget scene(
    TransferArt background, {
    bool quiet = false,
    bool enabled = true,
  }) {
    return MediaQuery(
      data: MediaQueryData(disableAnimations: quiet),
      child: TickerMode(
        enabled: enabled,
        child: Center(
          child: SizedBox(
            width: 393,
            height: background.height,
            child: background,
          ),
        ),
      ),
    );
  }

  Future<Uint8List> pixels(WidgetTester t) async {
    final box = t.renderObject<RenderRepaintBoundary>(surface);
    final data = await t.runAsync(() async {
      final image = await box.toImage();
      try {
        final bytes = (await image.toByteData())!;
        return bytes.buffer.asUint8List(
          bytes.offsetInBytes,
          bytes.lengthInBytes,
        );
      } finally {
        image.dispose();
      }
    });
    return data!;
  }

  Future<void> start(WidgetTester t, String label) async {
    final f = MotionFixture();
    await f.start(t);
    await t.pumpAndSettle();
    await f.unlock(t);
    await t.pumpAndSettle();
    await t.tap(find.text(label));
    await t.pump();
  }

  for (final design in [mosaic, orbit]) {
    testWidgets(
      '${design.scene.name} reveals once, moves and repeats after six seconds',
      (t) async {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpWidget(scene(design));
        final first = await pixels(t);
        await t.pump(const Duration(seconds: 1));
        final anchor = await pixels(t);
        expect(listEquals(first, anchor), isFalse);
        await t.pump(const Duration(seconds: 3));
        expect(listEquals(anchor, await pixels(t)), isFalse);
        await t.pump(const Duration(seconds: 3));
        expect(listEquals(anchor, await pixels(t)), isTrue);
        if (design.scene == TransferScene.orbit) {
          // Art alone is completely transparent under the QR and its quiet zone.
          for (var y = 36; y < 295; y++) {
            final start = ((393 * y + 67) * 4);
            expect(
              anchor.sublist(start, start + 259 * 4).every((b) => b == 0),
              isTrue,
            );
          }
        }
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'Reduce Motion keeps the two illustrations visible and stationary',
    (t) async {
      for (final design in [mosaic, orbit]) {
        await t.pumpWidget(scene(design, quiet: true));
        final still = await pixels(t);
        expect(still.where((v) => v > 10 && v < 245).length, greaterThan(1000));
        await t.pump(const Duration(seconds: 2));
        expect(listEquals(still, await pixels(t)), isTrue);
        await t.pumpWidget(scene(design));
        await t.pump(const Duration(seconds: 2));
        expect(listEquals(still, await pixels(t)), isFalse);
        await t.pumpWidget(const SizedBox.shrink());
      }
    },
  );

  testWidgets(
    'Pausing the route or the app stops the artwork and resumes in place',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(scene(orbit));
      await t.pump(const Duration(seconds: 1));
      final live = await pixels(t);
      await t.pumpWidget(scene(orbit, enabled: false));
      await t.pump(const Duration(seconds: 2));
      expect(listEquals(live, await pixels(t)), isTrue);
      await t.pumpWidget(scene(orbit));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump(const Duration(seconds: 3));
      expect(listEquals(live, await pixels(t)), isTrue);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump(const Duration(seconds: 1));
      expect(listEquals(live, await pixels(t)), isFalse);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Mosaic stays in the balance gap while Send is edited', (
    t,
  ) async {
    await start(t, 'Send');
    expect(t.widget<TransferArt>(art).scene, TransferScene.mosaic);
    final original = t.state(art);
    await t.pumpAndSettle();
    final amount = find.byKey(const ValueKey('ripple-amount'));
    final address = find.byKey(const ValueKey('ripple-recipient'));
    expect(t.getRect(art).top, greaterThanOrEqualTo(t.getRect(amount).bottom));
    expect(t.getRect(art).bottom, lessThanOrEqualTo(t.getRect(address).top));
    await t.enterText(amount, '0.00001');
    await t.pump(const Duration(seconds: 2));
    expect(t.state(art), same(original));
    expect(t.widget<TextField>(amount).controller!.text, '0.00001');
    expect(find.text('Max').hitTestable(), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(art, findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  testWidgets(
    'Orbit surrounds one stationary Receive code and leaves Copy live',
    (t) async {
      await start(t, 'Receive');
      final qr = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is AddressPainter,
      );
      final rect = t.getRect(qr);
      final state = t.state(art);
      expect(t.widget<TransferArt>(art).scene, TransferScene.orbit);
      for (final ms in [220, 370, 60, 350, 3000, 3000]) {
        await t.pump(Duration(milliseconds: ms));
        expect(t.state(art), same(state));
        expect(qr, findsOneWidget);
        expect(t.getRect(qr), rect);
        expect(
          (t.widget<CustomPaint>(qr).painter as AddressPainter).text,
          vector.a,
        );
        expect(t.getRect(art).contains(rect.center), isTrue);
      }
      expect(find.text('Copy address').hitTestable(), findsOneWidget);
      await t.tap(find.byTooltip('Lock'));
      await t.pumpAndSettle();
      expect(art, findsNothing);
      expect(qr, findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
}
