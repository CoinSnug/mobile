// Optional visual review from actual widget frames, with only offline fixtures.
// Set COINSNUG_FRAMES to a new, empty directory before running this file.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'motion122_test.dart' show MotionFixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final family in ['DMSans', 'SnugFigures']) {
      await (FontLoader(family)
            ..addFont(rootBundle.load('assets/${family}_400Regular.ttf'))
            ..addFont(rootBundle.load('assets/${family}_700Bold.ttf')))
          .load();
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  testWidgets(
    'Rendered 393pt CoinSnug motion review',
    (t) async {
      final output = Directory(Platform.environment['COINSNUG_FRAMES']!);
      expect(output.listSync(), isEmpty);
      final f = MotionFixture();
      await f.start(t);
      var i = 0;
      // Resolve the real logo at time zero before advancing the frame clock.
      bool waiting() => t
          .widgetList<RawImage>(find.byType(RawImage))
          .any((w) => w.image == null);
      for (int k = 0; k < 100 && waiting(); k++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump();
      }
      expect(waiting(), false);
      Future<void> frames(int count) async {
        for (int k = 0; k < count; k++) {
          if (i > 0) await t.pump(const Duration(microseconds: 33333));
          final boundary =
              f.key.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          await t.runAsync(() async {
            final screen = await boundary.toImage(pixelRatio: 2);
            try {
              final b = (await screen.toByteData(
                format: ui.ImageByteFormat.png,
              ))!;
              await File(
                '${output.path}/frame${i.toString().padLeft(4, "0")}.png',
              ).writeAsBytes(
                b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes),
              );
            } finally {
              screen.dispose();
            }
          });
          i++;
        }
      }

      Future<void> press(Finder key, {int hold = 31}) async {
        final touch = await t.startGesture(t.getCenter(key));
        await frames(3);
        await touch.up();
        await t.pump();
        await frames(hold);
      }

      await frames(61);
      await f.unlock(t);
      await t.pump();
      await frames(49);
      await press(find.text('Activity'));
      await press(find.text('Received').first);
      await press(find.text('Settings'));
      await press(find.text('Wallet'));
      await press(find.text('Send'), hold: 39);
      await press(find.byType(BackButton), hold: 30);
      await press(find.text('Receive'), hold: 40);
      await press(find.byTooltip('Lock'), hold: 25);
      expect(f.service.events, ['read']);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
