import 'package:coinsnug_btc/dashboard.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader(
      'SnugOpen',
    )..addFont(rootBundle.load('assets/SnugOpen_600SemiBold.ttf'))).load();
  });

  for (final (label, glyph) in [
    ('Send', SnugGlyph.send),
    ('Receive', SnugGlyph.receive),
  ]) {
    testWidgets(
      'C6 $label keeps its bevel, action and accessible label',
      (t) async {
        var taps = 0;
        Future<void> show({bool enabled = true, double scale = 1}) async {
          await t.pumpWidget(
            MaterialApp(
              theme: Snug.theme(),
              home: Scaffold(
                body: Center(
                  child: MediaQuery(
                    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                    child: SizedBox(
                      width: 168,
                      child: WalletShortcut(
                        label: label,
                        icon: glyph,
                        onPressed: enabled ? () => taps++ : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          expect(find.bySemanticsLabel(label), findsOneWidget);
          expect(
            t.getSemantics(find.text(label)),
            isSemantics(
              label: label,
              isButton: true,
              isEnabled: enabled,
              hasTapAction: enabled,
            ),
          );
        }

        await show();
        final button = find.byType(WalletShortcut);
        final icon = find.byType(SnugIcon);
        final text = find.text(label);
        expect(t.getSize(button), const Size(168, 55));
        expect(
          find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is DashboardBevel,
          ),
          findsOneWidget,
        );
        final arrow = t.widget<SnugIcon>(icon);
        expect(arrow.glyph, glyph);
        expect(arrow.color ?? IconTheme.of(t.element(icon)).color, Snug.blue);
        final style = t.renderObject<RenderParagraph>(text).text.style!;
        expect(style.fontFamily, 'SnugOpen');
        expect(style.fontWeight, FontWeight.w600);
        expect(style.fontSize, 17.5);
        expect(style.letterSpacing, .24);
        expect(style.color, Snug.blue);
        await t.tap(icon);
        await t.pumpAndSettle();
        expect(taps, 1);

        await show(enabled: false);
        await t.tap(text);
        await t.pumpAndSettle();
        expect(taps, 1);

        await show(scale: 2);
        expect(t.getSize(button).height, greaterThan(55));
        expect(
          t.renderObject<RenderParagraph>(text).didExceedMaxLines,
          isFalse,
        );
        expect(t.takeException(), isNull);
        await t.tap(text);
        await t.pumpAndSettle();
        expect(taps, 2);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }
}
