import 'package:coinsnug_btc/inlay.dart' show inlayMark;
import 'package:coinsnug_btc/motion.dart' show wordmark;
import 'package:coinsnug_btc/coin_art.dart' show WelcomeArt;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:coinsnug_btc/engraved_actions.dart';
import 'package:coinsnug_btc/finish.dart' show Snug;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader('DMSans')
          ..addFont(rootBundle.load('assets/DMSans_400Regular.ttf'))
          ..addFont(rootBundle.load('assets/DMSans_700Bold.ttf')))
        .load();
  });

  Widget sample(EngravedAction action, VoidCallback? onPressed) => MaterialApp(
    theme: Snug.theme(),
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 317,
          child: EngravedActionButton(kind: action, onPressed: onPressed),
        ),
      ),
    ),
  );

  for (final action in EngravedAction.values) {
    testWidgets(
      'Silk · ${action.label} is one accessible button across its surface',
      (t) async {
        final handle = t.ensureSemantics();
        try {
          var taps = 0;
          await t.pumpWidget(sample(action, () => taps++));
          await t.pumpAndSettle();
          final button = find.byType(
            action.primary ? FilledButton : TextButton,
          );
          expect(button, findsOneWidget);
          expect(find.bySemanticsLabel(action.label), findsOneWidget);
          expect(
            t.getSemantics(button),
            isSemantics(
              label: action.label,
              isButton: true,
              isEnabled: true,
              hasTapAction: true,
            ),
          );
          final label = t.getRect(find.text(action.label));
          final bounds = t.getRect(button);
          final icon = find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is EngravedGlyph,
          );
          final iconBounds = t.getRect(icon);
          expect(iconBounds.right, lessThan(label.left));
          expect(iconBounds.center.dy, closeTo(label.center.dy, .01));
          expect(
            (iconBounds.left + label.right) / 2,
            closeTo(bounds.center.dx, .1),
          );
          expect(bounds.width, 317);
          expect(bounds.height, action.primary ? 57 : 52);
          expect(iconBounds.width, action.primary ? 22 : 18);
          expect(
            label.left - iconBounds.right,
            closeTo(action.primary ? 9.7 : 7, .01),
          );
          if (!action.primary) {
            final pill = find.ancestor(
              of: find.text(action.label),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is Container &&
                    w.decoration is BoxDecoration &&
                    (w.decoration! as BoxDecoration).color ==
                        (action == EngravedAction.delete
                            ? const Color(0xfffff3f4)
                            : const Color(0xffeff3ff)),
              ),
            );
            expect(pill, findsNothing);
            expect(
              t.widget<Text>(find.text(action.label)).style!.color,
              action == EngravedAction.delete
                  ? const Color(0xffaa3b4e)
                  : const Color(0xff284cc3),
            );
          }
          final points = [
            iconBounds.center,
            label.center,
            bounds.centerLeft + const Offset(12, 0),
            bounds.centerRight - const Offset(12, 0),
          ];
          for (var i = 0; i < points.length; i++) {
            await t.tapAt(points[i]);
            await t.pumpAndSettle();
            expect(taps, i + 1);
          }

          final finger = await t.startGesture(points.last);
          await t.pump(const Duration(milliseconds: 110));
          await finger.moveBy(const Offset(0, 95));
          await finger.up();
          await t.pumpAndSettle();
          expect(taps, points.length);

          await t.pumpWidget(sample(action, null));
          await t.pumpAndSettle();
          expect(
            t.getSemantics(button),
            isSemantics(
              label: action.label,
              isButton: true,
              isEnabled: false,
              hasTapAction: false,
            ),
          );
          for (final point in points) {
            await t.tapAt(point);
            await t.pumpAndSettle();
          }
          expect(taps, points.length);
          expect(t.takeException(), isNull);
        } finally {
          handle.dispose();
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }
  // The darker end of Silk shares the cobalt of the Enamel face.
  // The brighter end is intentionally lighter. Sample both separately,
  // clear of the bevel, label and icon, so a flat button also fails.
  for (final action in [EngravedAction.unlock, EngravedAction.create]) {
    testWidgets(
      '${action.label} keeps the Silk gradient and Enamel cobalt',
      (t) async {
        // Mirror the Android startup preload before inspecting the first frame.
        await t.pumpWidget(const SizedBox.shrink());
        await t.runAsync(() async {
          await Future.wait([
            precacheImage(wordmark, t.binding.rootElement!),
            precacheImage(inlayMark, t.binding.rootElement!),
          ]);
        });
        final key = GlobalKey();
        await t.pumpWidget(
          MaterialApp(
            theme: Snug.theme(),
            home: Scaffold(
              body: Center(
                child: RepaintBoundary(
                  key: key,
                  child: SizedBox(
                    width: 353,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 353,
                          height: 375,
                          child: WelcomeArt(),
                        ),
                        SizedBox(
                          width: 317,
                          child: EngravedActionButton(
                            kind: action,
                            onPressed: () {},
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final data = await t.runAsync(() async {
          final image = await boundary.toImage();
          try {
            return (await image.toByteData())!.buffer.asUint8List();
          } finally {
            image.dispose();
          }
        });
        final pixels = data!;
        List<double> average(Iterable<Offset> samples) {
          final sum = [0.0, 0.0, 0.0];
          var count = 0;
          for (final pt in samples) {
            final start = 4 * (pt.dy.round() * 353 + pt.dx.round());
            for (var c = 0; c < 3; c++) {
              sum[c] += pixels[start + c];
            }
            count++;
          }
          return sum.map((x) => x / count).toList();
        }

        final mark = average([
          for (int i = 0; i <= 48; i++)
            for (final r in [30.0, 36.0, 42.0])
              const Offset(176.5, 375 * 146 / 480.15) +
                  Offset.fromDirection(
                    -1.77 - 4.27 * i / 48,
                    r * 375 / 480.15 * 227 / 120,
                  ),
        ]);
        List<double> edge({required bool right}) => average([
          for (int x = 36; x <= 74; x += 2)
            for (final y in [395.0, 412.0])
              Offset(right ? 353.0 - x : x.toDouble(), y),
        ]);
        final light = edge(right: false);
        final dark = edge(right: true);
        // Reference means for these regions of the approved artwork and
        // the original Silk ramp, allowing for rasterisation differences.
        const enamel = [12, 43, 179];
        const silkStart = [22, 74, 223];
        const silkEnd = [6, 45, 180];
        for (var c = 0; c < 3; c++) {
          final reason = 'RGB channel $c, emblem $mark, Silk $light to $dark';
          expect(mark[c], closeTo(enamel[c], 9), reason: reason);
          expect(light[c], closeTo(silkStart[c], 6), reason: reason);
          expect(dark[c], closeTo(silkEnd[c], 6), reason: reason);
          expect(dark[c], closeTo(mark[c], 12), reason: reason);
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }
}
