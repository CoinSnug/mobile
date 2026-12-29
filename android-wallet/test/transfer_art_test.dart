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
  const silk = TransferArt.silk(cardSide: 277, compact: false);
  final art = find.byType(TransferArt);
  final surface = find.descendant(
    of: art,
    matching: find.byType(RepaintBoundary),
  );
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  Widget scene(
    TransferArt background, {
    double width = 393,
    bool quiet = false,
    bool enabled = true,
  }) {
    return MediaQuery(
      data: MediaQueryData(disableAnimations: quiet),
      child: TickerMode(
        enabled: enabled,
        child: Center(
          child: SizedBox(
            width: width,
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

  // Test the artwork alone. Neither the opaque card nor the QR itself
  // should be needed to hide a stray stroke in the code's white margin.
  void checkSilk(Uint8List frame, int width, TransferArt design) {
    final code = (design.cardSide - 18).round();
    final left = (width - code) / 2;
    final top = (design.height - design.bottom - design.cardSide + 9).round();
    for (var y = top; y < top + code; y++) {
      final start = (width * y + left.ceil()) * 4;
      final end = (width * y + (left + code).floor()) * 4;
      expect(
        Uint8List.sublistView(frame, start, end).every((b) => b == 0),
        isTrue,
      );
    }
    final gutter = ((width - design.cardSide) / 2).floor();
    for (final edge in [0, width - gutter]) {
      int blue = 0, gold = 0;
      for (var y = 0; y < design.height; y++) {
        for (var x = edge; x < edge + gutter; x++) {
          final i = (y * width + x) * 4;
          if (frame[i + 2] > frame[i] + 45) blue++;
          if (frame[i] > 160 && frame[i] > frame[i + 2] + 65) gold++;
        }
      }
      expect(blue, greaterThan(20));
      expect(gold, greaterThan(10));
    }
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

  for (final design in [mosaic, silk]) {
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
        if (design.scene == TransferScene.silk) {
          checkSilk(anchor, 393, silk);
          for (final (width, sample) in const [
            (320, TransferArt.silk(cardSide: 240, compact: true)),
            (430, silk),
            (520, TransferArt.silk(cardSide: 240, compact: true)),
          ]) {
            await t.pumpWidget(scene(sample, width: width.toDouble()));
            await t.pump(const Duration(milliseconds: 700));
            checkSilk(await pixels(t), width, sample);
          }
        }
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'Reduce Motion keeps the two illustrations visible and stationary',
    (t) async {
      for (final design in [mosaic, silk]) {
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
      await t.pumpWidget(scene(silk));
      await t.pump(const Duration(seconds: 1));
      final live = await pixels(t);
      await t.pumpWidget(scene(silk, enabled: false));
      await t.pump(const Duration(seconds: 2));
      expect(listEquals(live, await pixels(t)), isTrue);
      await t.pumpWidget(scene(silk));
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
    'Silk surrounds one stationary Receive code and leaves Copy live',
    (t) async {
      await start(t, 'Receive');
      final qr = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is AddressPainter,
      );
      final rect = t.getRect(qr);
      final state = t.state(art);
      expect(t.widget<TransferArt>(art).scene, TransferScene.silk);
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
