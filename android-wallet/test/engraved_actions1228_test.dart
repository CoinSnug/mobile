import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;

// These are layout and hit-testing checks only. No button is activated.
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

  const locked = ['Unlock wallet', 'Wallet options'];
  const setup = ['Create wallet', 'Restore wallet'];
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  for (final empty in [false, true]) {
    for (final (width, height, top, bottom) in const [
      (393.0, 852.0, 59.0, 34.0),
      (320.0, 568.0, 20.0, 0.0),
    ]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          '${empty ? "Setup" : "Locked"} buttons ${width}x$height at ${scale}x text',
          (t) async {
            final fixture = MotionFixture();
            t.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
            await fixture.start(t, empty: empty);
            final pad = FakeViewPadding(top: top * 2, bottom: bottom * 2);
            t.view
              ..physicalSize = Size(width * 2, height * 2)
              ..padding = pad
              ..viewPadding = pad;
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);

            final ids = empty ? ['create', 'restore'] : ['quiet', 'options'];
            expect(find.text('Delete wallet'), findsNothing);
            for (final label in empty ? locked : setup) {
              expect(find.text(label), findsNothing);
            }
            final labels = empty ? setup : locked;
            final buttons = <Finder>[];
            for (final label in labels) {
              final text = find.text(label);
              expect(text, findsOneWidget);
              final button = find.byKey(
                ValueKey('button-${ids[buttons.length]}'),
              );
              expect(
                find.descendant(of: button, matching: text),
                findsOneWidget,
              );
              expect(button, findsOneWidget);
              buttons.add(button);
            }
            final first = t.getRect(buttons.first);
            final second = t.getRect(buttons.last);
            expect(first.center.dx, closeTo(width / 2, .01));
            if (!empty) {
              expect(
                t.getCenter(find.text('Unlock wallet')).dx,
                closeTo(width / 2, .01),
              );
              final touch = find.descendant(
                of: buttons.first,
                matching: find.image(
                  const AssetImage('assets/entry/touch.png'),
                ),
              );
              expect(t.getCenter(touch).dx, closeTo(first.center.dx, .01));
              expect(
                t.getRect(touch).bottom,
                lessThanOrEqualTo(
                  t.getRect(find.text('Unlock wallet')).top + .01,
                ),
              );
            }
            expect(second.top, greaterThanOrEqualTo(first.bottom));

            for (var i = 0; i < labels.length; i++) {
              final button = buttons[i];
              final text = find.text(labels[i]);
              if (scale > 1) {
                await t.ensureVisible(button);
                await t.pumpAndSettle();
              }
              expect(button.hitTestable(), findsOneWidget);
              expect(text.hitTestable(), findsOneWidget);
              final rect = t.getRect(button);
              expect(rect.width, greaterThanOrEqualTo(44));
              expect(rect.height, greaterThanOrEqualTo(44));
              expect(rect.left, greaterThanOrEqualTo(0));
              expect(rect.right, lessThanOrEqualTo(width));
              expect(rect.top, greaterThanOrEqualTo(top - .01));
              expect(rect.bottom, lessThanOrEqualTo(height - bottom + .01));
              final paragraph = t.renderObject<RenderParagraph>(text);
              expect(paragraph.didExceedMaxLines, isFalse);
              final labelBounds = t.getRect(text);
              expect(rect.inflate(.01).contains(labelBounds.topLeft), isTrue);
              expect(
                rect.inflate(.01).contains(labelBounds.bottomRight),
                isTrue,
              );
              expect(t.takeException(), isNull);
            }
            expect(fixture.calls, ['checkStorage', 'statusBTC']);
            expect(fixture.service.events, isEmpty);
            await t.pumpWidget(const SizedBox.shrink());
          },
          variant: android,
        );
      }
    }
  }
}
