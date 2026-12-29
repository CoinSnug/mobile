import 'dart:async';
import 'package:coinsnug_btc/choice_art.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/inlay.dart';
import 'package:coinsnug_btc/motion.dart';
import 'package:flutter/foundation.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'motion122_test.dart' show MotionFixture;

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  for (final empty in [true, false]) {
    testWidgets(
      'One public launch logo hands off to the selected illustration, empty = $empty',
      (t) async {
        final f = MotionFixture();
        final ready = Completer<void>();
        await f.start(t, empty: empty, launchReady: ready.future);
        final flying = find.byKey(const ValueKey('launch-wordmark'));
        f.covered(t);
        expect(t.widget<Image>(flying).image, wordmark);
        await t.runAsync(() async {
          await Future.wait([
            precacheImage(wordmark, t.binding.rootElement!),
            precacheImage(inlayMark, t.binding.rootElement!),
            for (final asset
                in empty ? ChoiceArt.setupAssets : ChoiceArt.lockedAssets)
              precacheImage(AssetImage(asset), t.binding.rootElement!),
          ]);
        });
        ready.complete();
        await t.pumpAndSettle();
        f.entry(t, empty: empty, progress: 1);
        expect(flying, findsNothing);
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.image(wordmark),
          ),
          findsNothing,
        );
        final art = find.byType(ChoiceArt);
        expect(art, findsOneWidget);
        final images = find.descendant(of: art, matching: find.byType(Image));
        expect(images, findsWidgets);
        if (empty) {
          final setup = t.widget<ChoiceArt>(art);
          expect(setup.locked, isFalse);
          // The fingerprint stays behind the white card in the settled
          // setup pose. Positions use the 393 x 852 illustration coordinates.
          for (final (index, centre) in const [
            (0, Offset(188, 379)),
            (1, Offset(241, 389)),
          ]) {
            final layer = t.widget<Positioned>(
              find.byKey(ValueKey(ChoiceArt.setupAssets[index])),
            );
            expect(layer.left! + layer.width! / 2, centre.dx);
            expect(layer.top! + layer.height! / 2, centre.dy);
          }
          f.orbit(t, const Offset(201.5, 381.5), behind: false);
          for (final name in ChoiceArt.lockedAssets) {
            expect(find.image(AssetImage(name)), findsNothing);
          }
        } else {
          final wave = t.widget<ChoiceArt>(art);
          expect(wave.locked, isTrue);
          expect(wave.silkWave, isTrue);
          for (final name in ChoiceArt.setupAssets) {
            expect(find.image(AssetImage(name)), findsNothing);
          }
          final bounds = t.getRect(art);
          for (final (index, width, x, y) in [
            (0, 896, 158.0, 403.0),
            (1, 896, 228.0, 425.0),
            (2, 120, 291.35, 454.79),
          ]) {
            final image = find.descendant(
              of: art,
              matching: find.image(AssetImage(ChoiceArt.lockedAssets[index])),
            );
            expect(t.widget<Image>(image).excludeFromSemantics, isTrue);
            final raw = find.descendant(
              of: image,
              matching: find.byType(RawImage),
            );
            expect(t.widget<RawImage>(raw).image?.width, width);
            final center = t.getCenter(raw);
            expect(
              center.dx,
              closeTo(bounds.left + bounds.width * x / 393, .1),
            );
            expect(
              center.dy,
              closeTo(bounds.top + bounds.height * y / 852, .1),
            );
          }
        }
        expect(
          find.text(empty ? 'Create wallet' : 'Unlock wallet').hitTestable(),
          findsOneWidget,
        );
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }

  for (final reduce in [true, false]) {
    testWidgets(
      'Loader shows both inlaid materials and honours Reduce Motion = $reduce',
      (t) async {
        final key = GlobalKey();
        await t.pumpWidget(
          MediaQuery(
            data: MediaQueryData(disableAnimations: reduce),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Center(
                child: RepaintBoundary(
                  key: key,
                  child: const SnugLoader(size: 28),
                ),
              ),
            ),
          ),
        );
        await t.pump(const Duration(milliseconds: 165));
        await t.pump(const Duration(milliseconds: 400));
        Future<Uint8List?> frame() => t.runAsync(() async {
          final box =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await box.toImage(pixelRatio: 3);
          try {
            return (await image.toByteData())!.buffer.asUint8List();
          } finally {
            image.dispose();
          }
        });
        final first = (await frame())!;
        final blues = <int>{};
        final golds = <int>{};
        for (var i = 0; i < first.length; i += 4) {
          if (first[i + 3] < 245) continue;
          if (first[i + 2] - first[i] > 100) blues.add(first[i + 2]);
          if (first[i] - first[i + 2] > 100) golds.add(first[i + 1]);
        }
        expect(blues.length, greaterThan(8));
        expect(golds.length, greaterThan(8));
        await t.pump(const Duration(milliseconds: 315));
        expect(listEquals(first, await frame()), reduce);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }
}
