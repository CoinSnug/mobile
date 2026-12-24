import 'package:coinsnug_btc/coin_art.dart';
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
      'Inlaid logo handoff to a single Nest signature, empty = $empty',
      (t) async {
        final f = MotionFixture();
        await f.start(t, empty: empty);
        // The application preloads both assets before releasing its first frame.
        await t.runAsync(() async {
          await Future.wait([
            precacheImage(wordmark, t.binding.rootElement!),
            precacheImage(inlayMark, t.binding.rootElement!),
          ]);
        });
        await t.pump();
        final flying = find.byKey(const ValueKey('launch-wordmark'));
        expect(t.widget<Image>(flying).image, wordmark);
        expect(find.byType(WelcomeArt), findsNothing);
        await t.pumpAndSettle();
        expect(flying, findsNothing);
        expect(find.image(wordmark), findsOneWidget);
        expect(find.image(inlayMark), findsOneWidget);
        final art = find.byType(WelcomeArt);
        final letters = find.byKey(const ValueKey('nest-name'));
        final mark = find.byKey(const ValueKey('nest-emblem'));
        expect(find.descendant(of: art, matching: letters), findsOneWidget);
        expect(find.descendant(of: art, matching: mark), findsOneWidget);
        expect(
          find.descendant(of: letters, matching: find.image(wordmark)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: mark, matching: find.image(inlayMark)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.image(wordmark),
          ),
          findsNothing,
        );
        final raw = find.descendant(of: mark, matching: find.byType(RawImage));
        expect(t.widget<RawImage>(raw).image?.width, 900);
        final rect = t.getRect(raw);
        expect(rect.width, closeTo(rect.height, .01));
        expect(t.getRect(art).contains(rect.bottomRight), isTrue);
        expect(t.getRect(art).contains(rect.topLeft), isTrue);
        expect(t.getRect(art).contains(t.getRect(letters).bottomRight), isTrue);
        // The 100-unit inlay sits in a 120-unit transparent image. Permit
        // a shadow in the margin while keeping letters below the enamel.
        final enamelBottom = rect.center.dy + rect.height * 50 / 120;
        expect(t.getRect(letters).top, greaterThan(enamelBottom));
        expect(t.getSize(letters).width, closeTo(151, .01));
        expect(t.getCenter(letters).dx, closeTo(rect.center.dx, .01));
        expect(
          t.widget<Image>(find.image(inlayMark)).excludeFromSemantics,
          isTrue,
        );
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
