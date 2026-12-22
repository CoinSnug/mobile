import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'iphone121_test.dart' show registerIPhoneTests;

// Optional preview. Only the test fixture is rendered. The output directory
// is supplied explicitly, and normal flutter test runs never write images.
void main() {
  final output = Directory(Platform.environment['COINSNUG_FRAMES']!);
  if (!output.existsSync())
    throw StateError('Prepare a frame output directory first.');
  registerIPhoneTests(
    capture: (tester, key, name) async {
      if (!name.startsWith('393-')) return;
      expect(find.byType(ActionChip), findsNothing);
      expect(find.text('Write down all 24 words'), findsNothing);
      // Asset decoding runs outside Flutter's virtual test clock.
      bool loading() => tester
          .widgetList<RawImage>(find.byType(RawImage))
          .any((image) => image.image == null);
      for (var attempt = 0; attempt < 80 && loading(); attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(loading(), isFalse);
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(
          pixelRatio: tester.view.devicePixelRatio,
        );
        try {
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          await File('${output.path}/$name.png').writeAsBytes(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          );
        } finally {
          image.dispose();
        }
      });
    },
  );
}
