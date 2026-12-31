import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:coinsnug_btc/inlay.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// The Enamel gold face has a diagonal highlight and no stamped symbol.
// Measure in the coin's own coordinates, including after a loader turn.
Future<void> _expectEnamelCoin(
  ui.Image image,
  ui.Offset centre,
  double radius,
  String label, {
  double angle = 0,
}) async {
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  int sample(double x, double y) {
    final local = ui.Offset(x, y);
    final point =
        centre +
        ui.Offset.fromDirection(
          angle + local.direction,
          radius * local.distance,
        );
    final i = (point.dy.floor() * image.width + point.dx.floor()) * 4;
    expect(bytes.getUint8(i + 3), 255, reason: label);
    return i;
  }

  var low = 255, high = 0;
  for (var x = -5; x <= 5; x++) {
    for (var y = -5; y <= 5; y++) {
      if (x * x + y * y > 25) continue;
      final i = sample(x * .116, y * .116);
      final green = bytes.getUint8(i + 1);
      final gold = bytes.getUint8(i) - bytes.getUint8(i + 2);
      expect(gold, greaterThan(72), reason: label);
      low = math.min(low, green);
      high = math.max(high, green);
    }
  }
  expect(low, greaterThan(126), reason: label);
  expect(high - low, inInclusiveRange(45, 105), reason: label);

  int greenAt(double x, double y) => bytes.getUint8(sample(x, y) + 1);
  final highlight = greenAt(-.16, -.16);
  expect(highlight - greenAt(.4, .4), greaterThan(45), reason: label);
  expect(highlight - greenAt(-.55, -.55), greaterThan(10), reason: label);
  // The polished lip catches the light again past the darker lower face.
  // Use several points to allow for rounding in the small lock-card sprite.
  var rimGreen = 0;
  for (var i = 90; i <= 99; i++) {
    final point =
        centre + ui.Offset.fromDirection(angle + math.pi / 4, radius * i / 100);
    final j = (point.dy.floor() * image.width + point.dx.floor()) * 4;
    if (bytes.getUint8(j + 3) > 230 && bytes.getUint8(j) > 200) {
      rimGreen = math.max(rimGreen, bytes.getUint8(j + 1));
    }
  }
  expect(rimGreen - greenAt(.4, .4), greaterThan(28), reason: label);
  for (final d in [-.35, .35]) {
    expect(greenAt(d - .16, -d - .16), closeTo(highlight, 20), reason: label);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'The icon, headers, emblem and lock card share the blank Enamel coin',
    () async {
      // Setup is a separate illustration. Keep its original wallet and plus.
      final setup = await rootBundle.load('assets/entry/choice-coin.png');
      expect(
        sha256.convert(Uint8List.sublistView(setup)).toString(),
        'd6e124ac5e6972e70b4848e0c03343e388739f921205c0e027e9d6cc3399a639',
      );
      for (final (name, x, y, r) in const [
        ('app', 662.0, 466.0, 177.0),
        ('inlay', 551.0, 377.0, 147.0),
        ('logo-primary', 251.0, 159.0, 77.4),
        ('reverse', 251.0, 159.0, 77.4),
        ('entry/choice-locked-front', 292.0, 270.0, 28.4),
        ('entry/choice-drop', 192.0, 192.0, 189.0),
      ]) {
        final data = await rootBundle.load('assets/$name.png');
        final codec = await ui.instantiateImageCodec(
          Uint8List.sublistView(data),
        );
        final image = (await codec.getNextFrame()).image;
        try {
          await _expectEnamelCoin(image, ui.Offset(x, y), r, name);
        } finally {
          image.dispose();
          codec.dispose();
        }
      }
    },
  );

  test('The Enamel highlight rotates with the loading coin', () async {
    for (final turn in [0.0, .5]) {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)..translate(200, 200);
      paintInlay(canvas, 400, turn: turn);
      final picture = recorder.endRecording();
      final image = await picture.toImage(400, 400);
      try {
        final angle = turn == 0 ? 0.0 : math.pi - .5;
        final local = turn == 0
            ? const ui.Offset(13.25, -10.4)
            : const ui.Offset(19.75, -16.9);
        final centre =
            const ui.Offset(200, 200) +
            ui.Offset.fromDirection(
              angle + local.direction,
              4 * local.distance,
            );
        await _expectEnamelCoin(
          image,
          centre,
          4 * (turn == 0 ? 19.5 : 16.5),
          'turn $turn',
          angle: angle,
        );
      } finally {
        image.dispose();
        picture.dispose();
      }
    }
  });
}
