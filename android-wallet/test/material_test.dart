import 'package:coinsnug_btc/tidal.dart';
import 'package:coinsnug_btc/assets.dart' show Asset;
import 'package:coinsnug_btc/buy_tidal.dart';
import 'package:coinsnug_btc/artwork.dart';
import 'package:coinsnug_btc/inlay.dart' show inlayMark;
import 'package:coinsnug_btc/motion.dart' show wordmark;
import 'dart:typed_data' show BytesBuilder;
import 'package:coinsnug_btc/coin_art.dart';
import 'package:coinsnug_btc/dashboard.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:flutter/foundation.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

// Check regions of the same simulated scene, with no device-specific goldens.
class _Frame {
  _Frame(this.width, this.height, this.rgba);
  final int width, height;
  final Uint8List rgba;
  late final amount = _region(const Rect.fromLTRB(0, 0, 1, .56));
  late final wave = _region(const Rect.fromLTRB(0, .60, 1, .99));

  Uint8List _region(Rect fraction) {
    final x0 = (width * fraction.left).round();
    final x1 = (width * fraction.right).round();
    final y0 = (height * fraction.top).round();
    final y1 = (height * fraction.bottom).round();
    final out = BytesBuilder();
    for (int y = y0; y < y1; y++) {
      final row = y * width;
      out.add(Uint8List.sublistView(rgba, (row + x0) * 4, (row + x1) * 4));
    }
    return out.takeBytes();
  }
}

Future<_Frame> _capture(
  WidgetTester t,
  GlobalKey boundary, {
  double pixelRatio = 1,
}) async {
  final panel =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final pixels = await t.runAsync(() async {
    final image = await panel.toImage(pixelRatio: pixelRatio);
    try {
      return _Frame(
        image.width,
        image.height,
        Uint8List.sublistView((await image.toByteData())!),
      );
    } finally {
      image.dispose();
    }
  });
  return pixels!;
}

void main() {
  // Inspect the clear face above the pocket seam at both display sizes.
  for (final size in [100.0, 116.0]) {
    testWidgets(
      'Empty pocket has a blank gold coin and blue fabric at $size pt',
      (t) async {
        final boundary = GlobalKey();
        await t.pumpWidget(
          Center(
            child: RepaintBoundary(
              key: boundary,
              child: ColoredBox(
                color: Snug.paper,
                child: PocketArt(PocketScene.empty, size: size),
              ),
            ),
          ),
        );
        final picture = await _capture(t, boundary, pixelRatio: 3);
        expect(picture.width, (size * 3).round());
        expect(picture.height, picture.width);
        final face = picture._region(
          const Rect.fromLTRB(46 / 128, 32 / 128, 78 / 128, 49 / 128),
        );
        var low = 255, high = 0, gold = 0;
        for (var i = 0; i < face.length; i += 4) {
          final g = face[i + 1];
          if (g < low) low = g;
          if (g > high) high = g;
          if (face[i] - face[i + 2] > 72) gold++;
        }
        expect(gold, face.length ~/ 4);
        expect(low, greaterThan(130));
        expect(high - low, inInclusiveRange(36, 100));
        final pocket = picture._region(const Rect.fromLTRB(.39, .68, .54, .80));
        var cobalt = 0;
        for (var i = 0; i < pocket.length; i += 4) {
          if (pocket[i + 2] > pocket[i] + 30) cobalt++;
        }
        expect(cobalt, greaterThan(pocket.length / 4 * .9));
      },
    );
  }

  for (final ratio in [.83, 1.24]) {
    testWidgets(
      'Horizon emblem and fine strands on the first frame at $ratio',
      (t) async {
        // Mirror the Android startup preload before inspecting the first frame.
        await t.pumpWidget(const SizedBox.shrink());
        await t.runAsync(() async {
          await Future.wait([
            precacheImage(wordmark, t.binding.rootElement!),
            precacheImage(inlayMark, t.binding.rootElement!),
          ]);
        });
        const width = 340.0;
        final height = width / ratio;
        final boundary = GlobalKey();
        await t.pumpWidget(
          Center(
            child: SizedBox(
              width: width,
              height: height,
              child: RepaintBoundary(key: boundary, child: const WelcomeArt()),
            ),
          ),
        );
        final first = await _capture(t, boundary, pixelRatio: 2);
        await t.pump(const Duration(seconds: 1));
        expect(
          listEquals(
            first.rgba,
            (await _capture(t, boundary, pixelRatio: 2)).rgba,
          ),
          isTrue,
        );

        // The approved mark is a blue C and a separate gold disc. Sample
        // in its 100-unit coordinate system so clipping or stretching at
        // either panel aspect ratio fails independently of phone density.
        final visible = Size(width, height);
        final centre = Offset(width * .5, visible.height * 146 / 480.15);
        final scale = (width / 393).clamp(0.0, height / 480.15) * 227 / 120;
        int channel(Offset point, int index) {
          final p = centre + (point - const Offset(50, 50)) * scale;
          return first.rgba[4 *
                  ((p.dy * 2).round() * first.width + (p.dx * 2).round()) +
              index];
        }

        for (var i = 0; i <= 48; i++) {
          final ray = Offset.fromDirection(-1.77 - 4.27 * i / 48);
          for (final radius in [29.0, 36.0, 43.0]) {
            final sample = const Offset(50, 50) + ray * radius;
            expect(
              channel(sample, 2) - channel(sample, 0),
              greaterThan(85),
              reason: 'Blue arc at $sample',
            );
          }
        }
        for (int i = 0; i < 32; i++) {
          final ray = Offset.fromDirection(i * .19634954);
          final point = const Offset(61, 39) + ray * 12;
          expect(
            channel(point, 0) - channel(point, 2),
            greaterThan(62),
            reason: 'Gold disc at $point',
          );
        }
        // Pale openings on both sides of the dot must stay clear. Also
        // sample the Enamel highlight and the warmer lower right of the disc.
        for (final p in [const Offset(41, 57), const Offset(85, 23)]) {
          expect(channel(p, 0), greaterThan(180));
          expect(channel(p, 2), greaterThan(190));
        }
        expect(
          channel(const Offset(61, 38), 1) - channel(const Offset(71, 48), 1),
          greaterThan(50),
        );

        // The fine strands of Horizon cross the lower half. Sample two
        // transects to distinguish them from a plain shaded background.
        int strokes(double dx, double low, double high) {
          final x = (dx * first.width).round();
          int transitions = 0;
          for (
            int y = (first.height * low).round();
            y < (first.height * high).round();
            y++
          ) {
            final at = (y * first.width + x) * 4;
            if ((first.rgba[at] - first.rgba[at + first.width * 4]).abs() > 12)
              transitions++;
          }
          return transitions;
        }

        expect(strokes(.93, .31, .83), greaterThan(12));
        expect(strokes(.07, .49, .94), greaterThan(12));
      },
    );
  }

  final theme = Snug.theme();
  Widget scene(
    String? value, {
    bool reduce = false,
    bool hidden = false,
    bool pending = false,
    double factor = 1,
    double width = 393,
    VoidCallback? toggle,
  }) => MaterialApp(
    theme: theme,
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: reduce,
          textScaler: TextScaler.linear(factor),
        ),
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: width - 40,
              child: BitcoinPanel(
                value: value,
                concealed: hidden,
                status: hidden
                    ? 'Balance hidden'
                    : pending
                    ? 'Block 950,000 · 2 sends pending'
                    : value == null
                    ? ''
                    : 'Block 950,000 · Confirmed',
                pending: pending,
                onToggle: toggle ?? () {},
              ),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('Wallet options and legacy Buy retain their Tidal line work', (
    t,
  ) async {
    // Inspect only the wave layer, leaving the coin and its reflection alone.
    List<Paint> paths(Finder band, double lineWidth) {
      final layer = find
          .descendant(of: band, matching: find.byType(CustomPaint))
          .first;
      final canvas = TestRecordingCanvas();
      t.widget<CustomPaint>(layer).painter!.paint(canvas, t.getSize(layer));
      final calls = canvas.invocations.map((entry) => entry.invocation);
      expect(calls.any((call) => call.memberName == #drawRawPoints), isTrue);
      final strokes = [
        for (final call in calls)
          if (call.memberName == #drawPath)
            call.positionalArguments[1] as Paint,
      ];
      expect(
        strokes.any(
          (pen) =>
              pen.style == PaintingStyle.stroke &&
              pen.shader != null &&
              (pen.strokeWidth - lineWidth).abs() < .001,
        ),
        isTrue,
      );
      return strokes;
    }

    await t.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Center(
          child: SizedBox(
            width: 393,
            height: 196,
            child: TidalBand(
              clock: kAlwaysCompleteAnimation,
              entrance: TidalEntrance.goldTrail,
              drift: false,
            ),
          ),
        ),
      ),
    );
    final tidal = paths(find.byType(TidalBand), 1.16);
    expect(tidal.where((pen) => pen.style == PaintingStyle.fill), isEmpty);
    for (final review in [false, true]) {
      await t.pumpWidget(
        MaterialApp(
          home: Center(
            child: TidalBuyWave(asset: Asset.btc, review: review),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 300));
      final buy = paths(find.byType(TidalBuyWave), 1.45);
      expect(
        buy
            .where((pen) => pen.style == PaintingStyle.fill)
            .map((pen) => pen.color.toARGB32()),
        List.filled(3, 0xff3c7afa),
      );
    }
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'The gold bead and falling drop land on one identical Tidal surface',
    (t) async {
      final key = GlobalKey();
      Future<_Frame> frame(TidalEntrance entry, int ms) async {
        await t.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(),
            child: Center(
              child: SizedBox(
                width: 393,
                height: 238,
                child: RepaintBoundary(
                  key: key,
                  child: ColoredBox(
                    color: Colors.white,
                    child: TidalBand(
                      entrance: entry,
                      clock: AlwaysStoppedAnimation(ms / 850),
                      drift: false,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        return _capture(t, key, pixelRatio: 2);
      }

      int gold(_Frame image, Rect area) {
        final bytes = image._region(area);
        var count = 0;
        for (int i = 0; i < bytes.length; i += 4) {
          if (bytes[i] > 200 && bytes[i] - bytes[i + 2] > 70) count++;
        }
        return count;
      }

      const above = Rect.fromLTRB(.4, 0, .6, .56);
      const left = Rect.fromLTRB(0, .64, .4, .96);
      final bead = await frame(TidalEntrance.goldTrail, 265);
      final drop = await frame(TidalEntrance.ripple, 265);
      expect(gold(bead, left), greaterThan(350));
      expect(gold(bead, above), 0);
      expect(gold(drop, above), greaterThan(400));
      expect(gold(drop, left), 0);
      final wave = await frame(TidalEntrance.goldTrail, 850);
      final other = await frame(TidalEntrance.ripple, 850);
      expect(listEquals(wave.rgba, other.rgba), isTrue);
      expect(gold(wave, left), greaterThan(80));
      expect(gold(wave, above), 0);
      for (int n = 0; n < 10; n++) {
        final pixels = wave._region(
          Rect.fromLTRB(n / 10, .59, (n + 1) / 10, .945),
        );
        var blue = 0;
        for (int i = 0; i < pixels.length; i += 4) {
          if (pixels[i + 2] - pixels[i] > 32) blue++;
        }
        expect(blue, greaterThan(100));
      }
    },
  );

  testWidgets('Stillwater strands span the display below a clear balance', (
    t,
  ) async {
    final boundary = GlobalKey();
    await t.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(),
        child: Center(
          child: SizedBox(
            width: 393,
            height: 238,
            child: RepaintBoundary(
              key: boundary,
              child: const Directionality(
                textDirection: TextDirection.ltr,
                child: ColoredBox(
                  color: Snug.paper,
                  child: WalletArt(unlocked: false),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final image = await _capture(t, boundary, pixelRatio: 3);
    int blue = 0, gold = 0, highContrast = 0;
    final spans = <int>{};
    for (int y = 0; y < image.height; y++) {
      for (int x = 0; x < image.width; x++) {
        final i = 4 * (y * image.width + x);
        final r = image.rgba[i], b = image.rgba[i + 2];
        if (y < 130 * 3 && r < 202) highContrast++;
        if (b - r > 60) {
          blue++;
          spans.add(x * 10 ~/ image.width);
        }
        if (r - b > 50) gold++;
      }
    }
    expect(highContrast, 0);
    expect(blue, greaterThan(2100));
    expect(spans.length, 10);
    expect(gold, inInclusiveRange(250, 4500));
  });

  for (final reduce in [false, true]) {
    testWidgets(
      'Confluence drifts continuously without moving balances. Reduced motion $reduce',
      (t) async {
        final boundary = GlobalKey();
        Widget build(String amount) => RepaintBoundary(
          key: boundary,
          child: scene(amount, reduce: reduce),
        );
        Future<_Frame> capture() async {
          final rect = t.getRect(find.byType(BitcoinPanel));
          final image = await _capture(t, boundary);
          return _Frame(
            rect.width.round(),
            rect.height.round(),
            image._region(
              Rect.fromLTRB(
                rect.left / image.width,
                rect.top / image.height,
                rect.right / image.width,
                rect.bottom / image.height,
              ),
            ),
          );
        }

        await t.runAsync(
          () => precacheImage(skyRibbon, t.binding.rootElement!),
        );
        await t.pumpWidget(build('0.002 BTC'));
        expect(find.text('0.002 BTC'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BitcoinPanel),
            matching: find.byType(Image),
          ),
          findsNothing,
        );
        final first = await capture();
        await t.pump(const Duration(milliseconds: 480));
        final lit = await capture();
        await t.pump(const Duration(milliseconds: 720));
        final resting = await capture();
        expect(listEquals(first.amount, lit.amount), isTrue);
        expect(listEquals(first.wave, resting.wave), reduce);
        expect(listEquals(lit.wave, resting.wave), reduce);
        expect(t.binding.hasScheduledFrame, isFalse);
        await t.pumpWidget(build('0.00187432 BTC'));
        expect(find.text('0.002 BTC'), findsNothing);
        expect(find.text('0.00187432 BTC'), findsOneWidget);
        await t.pump(const Duration(milliseconds: 480));
        final refreshed = await capture();
        expect(listEquals(resting.amount, refreshed.amount), isFalse);
        expect(listEquals(resting.wave, refreshed.wave), reduce);
        expect(t.binding.hasScheduledFrame, isFalse);
      },
    );
  }

  testWidgets(
    'Hiding the amount removes wallet values from text and semantics',
    (t) async {
      var toggles = 0;
      const value = '0.02486 BTC';
      await t.pumpWidget(scene(value, toggle: () => toggles++));
      expect(
        t.getSize(find.byTooltip('Hide balance')).shortestSide,
        greaterThanOrEqualTo(48),
      );
      await t.tap(find.byTooltip('Hide balance'));
      expect(toggles, 1);
      await t.pumpWidget(scene(value, hidden: true));
      expect(find.text(value), findsNothing);
      expect(find.bySemanticsLabel(RegExp(r'0[.]02486|950,000')), findsNothing);
      expect(find.text('Balance hidden'), findsOneWidget);
      expect(find.byTooltip('Show balance'), findsOneWidget);
      await t.pumpWidget(scene(null));
      expect(find.text('— BTC'), findsOneWidget);
      expect(find.textContaining('Confirmed'), findsNothing);
    },
  );
  for (final width in [320.0, 393.0, 430.0]) {
    testWidgets('A6 centred amounts and pending status fit $width points', (
      t,
    ) async {
      for (final factor in [1.0, 2.0]) {
        for (final value in [
          '0 BTC',
          '20999999.99999999 BTC',
          '2,099,999,999,999,999 sat',
        ]) {
          await t.pumpWidget(
            scene(value, width: width, factor: factor, pending: true),
          );
          final bounds = t.getRect(find.byType(BitcoinPanel));
          final figure = t.getRect(find.text(value));
          final status = t.getRect(find.textContaining('2 sends pending'));
          expect(figure.center.dx, closeTo(bounds.center.dx, .5));
          expect(figure.left, greaterThanOrEqualTo(bounds.left - 1));
          expect(figure.bottom, lessThan(status.top));
          expect(status.bottom, lessThanOrEqualTo(bounds.bottom - 90));
          expect(t.takeException(), isNull);
        }
      }
    });
  }
  testWidgets('Slow movement off a button releases a press without firing it', (
    t,
  ) async {
    int taps = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Center(
          child: PressScale(
            raised: true,
            child: FilledButton(
              onPressed: () => taps++,
              child: const Text('Action'),
            ),
          ),
        ),
      ),
    );
    final button = find.byType(AnimatedScale);
    final finger = await t.startGesture(t.getCenter(button));
    await t.pump();
    expect(t.widget<AnimatedScale>(button).scale, lessThan(1));
    for (int i = 0; i < 18; i++) {
      await finger.moveBy(const Offset(0, 3));
    }
    await t.pumpAndSettle();
    expect(t.widget<AnimatedScale>(button).scale, 1);
    await finger.cancel();
    expect(taps, 0);
  });
}
