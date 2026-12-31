import 'dart:typed_data';

import 'package:coinsnug_btc/dashboard.dart';
import 'package:coinsnug_btc/gold_thread.dart';
import 'package:coinsnug_btc/tidal.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const _band = ValueKey('confluence-frame');

Widget _sample(int ms, {bool reduce = false, bool drift = true}) => MediaQuery(
  data: MediaQueryData(disableAnimations: reduce),
  child: Center(
    child: RepaintBoundary(
      key: _band,
      child: SizedBox(
        width: 393,
        height: 91,
        child: ColoredBox(
          color: Colors.white,
          child: TidalBand(
            clock: ms == 850
                ? kAlwaysCompleteAnimation
                : AlwaysStoppedAnimation(ms / 850),
            entrance: TidalEntrance.confluence,
            drift: drift,
          ),
        ),
      ),
    ),
  ),
);

Future<Uint8List> _capture(WidgetTester t) async {
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(_band));
  final bytes = await t.runAsync(() async {
    final frame = await boundary.toImage(pixelRatio: 2);
    try {
      return Uint8List.sublistView((await frame.toByteData())!);
    } finally {
      frame.dispose();
    }
  });
  return bytes!;
}

// Count saturated gold and blue pixels in a slice, allowing for differences
// in edge sampling between Flutter's software renderer and the Android GPU.
(int, int) _ink(Uint8List pixels, int left, int right) {
  var gold = 0, blue = 0;
  for (var y = 0; y < 182; y++) {
    for (var x = left * 2; x < right * 2; x++) {
      final i = (y * 786 + x) * 4;
      if (pixels[i] - pixels[i + 2] > 70) gold++;
      if (pixels[i + 2] - pixels[i] > 80) blue++;
    }
  }
  return (gold, blue);
}

Future<void> _load(WidgetTester t) async {
  await t.runAsync(() => precacheImage(skyRibbon, t.binding.rootElement!));
  await t.pump();
}

void main() {
  testWidgets('Confluence enters from opposite edges, then spans the display', (
    t,
  ) async {
    expect(GoldThread.duration, const Duration(milliseconds: 850));
    await _load(t);
    await t.pumpWidget(_sample(0));
    expect(_ink(await _capture(t), 0, 393), (0, 0));
    await t.pumpWidget(_sample(265));
    final entering = await _capture(t);
    expect(_ink(entering, 0, 120).$1, greaterThan(120));
    expect(_ink(entering, 143, 201), (0, 0));
    expect(_ink(entering, 270, 393).$2, greaterThan(1000));
    expect(_ink(entering, 270, 393).$1, 0);
    await t.pumpWidget(_sample(485));
    expect(_ink(await _capture(t), 160, 207).$1, greaterThan(150));
    await t.pumpWidget(_sample(850));
    final settled = await _capture(t);
    for (var x = 0; x < 390; x += 30) {
      final (gold, blue) = _ink(settled, x, x + 30);
      expect(gold, greaterThan(150));
      expect(blue, greaterThan(1000));
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Reduce Motion shows the settled art even during unlock', (
    t,
  ) async {
    await _load(t);
    await t.pumpWidget(_sample(190, reduce: true));
    final quiet = await _capture(t);
    await t.pumpWidget(_sample(850));
    expect(listEquals(quiet, await _capture(t)), isTrue);
    await t.pumpWidget(_sample(850, reduce: true));
    await t.pump(const Duration(seconds: 2));
    expect(listEquals(quiet, await _capture(t)), isTrue);
    expect(t.binding.hasScheduledFrame, isFalse);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'One drift cycle returns to the entrance frame and pauses for a receipt',
    (t) async {
      await _load(t);
      await t.pumpWidget(_sample(850));
      final initial = await _capture(t);
      // 144 ticks of the existing 24 Hz timer, including microsecond rounding.
      const half = Duration(microseconds: 41667 * 72);
      await t.pump(half);
      expect(listEquals(initial, await _capture(t)), isFalse);
      await t.pump(half);
      expect(listEquals(initial, await _capture(t)), isTrue);
      await t.pumpWidget(_sample(850, drift: false));
      await t.pump(half);
      expect(listEquals(initial, await _capture(t)), isTrue);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Artwork stays below the status and outside the shortcut targets',
    (t) async {
      for (final width in [320.0, 393.0, 430.0]) {
        for (final scale in [1.0, 2.0]) {
          final gutter = width < 360 ? 16.0 : 20.0;
          var taps = 0;
          await t.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 852),
                  textScaler: TextScaler.linear(scale),
                ),
                child: Material(
                  child: Center(
                    child: SizedBox(
                      width: width - 2 * gutter,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          BitcoinPanel(
                            value: '0 BTC',
                            fiatValue: r'$0.00',
                            concealed: false,
                            status: 'Confirmed',
                            pending: false,
                            onToggle: () {},
                          ),
                          TextButton(
                            onPressed: () => taps++,
                            child: const Text('Send'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          final band = find.byType(TidalBand);
          expect(t.widget<TidalBand>(band).entrance, TidalEntrance.confluence);
          final rect = t.getRect(band);
          expect(rect.width, width);
          expect(rect.height, scale == 1 ? 91 : 82);
          expect(
            rect.top,
            greaterThanOrEqualTo(t.getBottomLeft(find.text('Confirmed')).dy),
          );
          expect(
            rect.bottom,
            closeTo(t.getTopLeft(find.byType(TextButton)).dy, .001),
          );
          await t.tap(find.text('Send'));
          expect(taps, 1);
          expect(t.takeException(), isNull);
        }
      }
      await t.pumpWidget(const SizedBox());
    },
  );
}
