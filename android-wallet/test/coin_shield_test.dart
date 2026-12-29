import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:coinsnug_btc/inlay.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// Sample both facets and the surrounding gold. An unmarked coin has no
// central split, and a stripe would continue below the tapered point.
Future<void> _expectShield(
  ui.Image image,
  ui.Offset centre,
  double radius,
  String label, {
  double angle = 0,
}) async {
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  int green(double x, double y) {
    final local = ui.Offset(x, y);
    final point =
        centre +
        ui.Offset.fromDirection(
          angle + local.direction,
          radius * local.distance,
        );
    final i = (point.dy.floor() * image.width + point.dx.floor()) * 4;
    expect(bytes.getUint8(i + 3), 255, reason: label);
    return bytes.getUint8(i + 1);
  }

  final contrast = green(-.28, 0) - green(.28, 0);
  expect(contrast, greaterThan(35), reason: label);
  final below = (green(-.34, .67) - green(.34, .67)).abs();
  expect(below, lessThan(contrast), reason: label);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'The app icon, headers, emblem and lock card share the Shield relief',
    () async {
      for (final (name, x, y, r) in const [
        ('app', 616.0, 444.0, 134.0),
        ('inlay', 552.0, 377.0, 133.0),
        ('logo-primary', 251.0, 159.0, 71.0),
        ('reverse', 251.0, 159.0, 71.0),
        ('entry/choice-locked-front', 292.0, 270.0, 25.5),
        ('entry/choice-drop', 193.0, 192.0, 188.0),
      ]) {
        final data = await rootBundle.load('assets/$name.png');
        final codec = await ui.instantiateImageCodec(
          Uint8List.sublistView(data),
        );
        final image = (await codec.getNextFrame()).image;
        try {
          await _expectShield(image, ui.Offset(x, y), r, name);
        } finally {
          image.dispose();
          codec.dispose();
        }
      }
    },
  );

  test('The Shield moves and rotates with the loading coin', () async {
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
        await _expectShield(
          image,
          centre,
          4 * (turn == 0 ? 17.4 : 14.9),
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
