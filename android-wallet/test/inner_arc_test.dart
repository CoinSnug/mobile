import 'dart:ui' as ui;
import 'package:coinsnug_btc/inlay.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// Measure the metal on a chord well away from the coin and its shadow.
Future<int> _gold(ui.Image image, int y, int left, int right) async {
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  int hits = 0;
  for (var x = left; x < right; x++) {
    final i = 4 * (y * image.width + x);
    final red = bytes.getUint8(i);
    if (bytes.getUint8(i + 3) > 128 &&
        red > 150 &&
        red - bytes.getUint8(i + 2) > 45)
      hits++;
  }
  return hits;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Inner Arc stays inside the blue C across bundled emblem sizes',
    () async {
      for (final (file, y, x, width, glintX, glintY) in const [
        ('app', 510, 328, 30, 389, 199),
        ('inlay', 445, 269, 21, 332, 175),
        ('logo-primary', 197, 102, 11, 136, 52),
        ('reverse', 197, 102, 11, 136, 52),
        ('entry/choice-mark', 415, 250, 20, 309, 163),
        ('entry/choice-locked-front', 282, 238, 4, 250, 230),
      ]) {
        final bytes = await rootBundle.load('assets/$file.png');
        final codec = await ui.instantiateImageCodec(
          Uint8List.sublistView(bytes),
        );
        final image = (await codec.getNextFrame()).image;
        try {
          // Enamel has an ice-blue reflection above a deep cobalt body.
          // Sampling both excludes a lost highlight or a white cut-out.
          final pixels = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final glint = (image.width * glintY + glintX) * 4;
          expect(pixels.getUint8(glint + 3), 255, reason: file);
          expect(
            pixels.getUint8(glint),
            inInclusiveRange(165, 235),
            reason: file,
          );
          expect(pixels.getUint8(glint + 1), greaterThan(214), reason: file);
          expect(pixels.getUint8(glint + 2), greaterThan(238), reason: file);
          final blue = (image.width * y + x - width * 2) * 4;
          expect(
            pixels.getUint8(blue + 2) - pixels.getUint8(blue),
            greaterThan(100),
            reason: file,
          );

          final gold = await _gold(image, y, x - 11, x + 22);
          expect(gold, closeTo(width, 1), reason: file);
          if (file == 'app') {
            expect(
              await _gold(image, 510, 130, 300),
              0,
              reason: 'Keep the outside of the C blue',
            );
            expect(
              await _gold(image, 510, 350, 420),
              0,
              reason: 'Keep the gap around the coin',
            );
          }
        } finally {
          image.dispose();
          codec.dispose();
        }
      }
    },
  );

  test(
    'The animated inlay keeps its inside trim at rest and mid-turn',
    () async {
      for (final turn in [0.0, .5]) {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder)..translate(200, 200);
        paintInlay(canvas, 400, turn: turn);
        final picture = recorder.endRecording();
        final image = await picture.toImage(400, 400);
        try {
          final x = turn == 0 ? 104 : 296;
          expect(
            await _gold(image, 200, x - 16, x + 16),
            inInclusiveRange(9, 14),
          );
          final outside = turn == 0 ? 12 : 388;
          expect(await _gold(image, 200, outside - 10, outside + 10), 0);
        } finally {
          image.dispose();
          picture.dispose();
        }
      }
    },
  );
}
