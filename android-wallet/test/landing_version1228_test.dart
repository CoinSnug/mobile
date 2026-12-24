import 'dart:io';
import 'package:coinsnug_btc/coin_art.dart' show WelcomeArt;
import 'package:coinsnug_btc/engraved_actions.dart' show EngravedActionButton;
import 'package:coinsnug_btc/motion.dart' show LaunchCard;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'motion122_test.dart' show MotionFixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final version = File('pubspec.yaml')
      .readAsLinesSync()
      .singleWhere((line) => line.startsWith('version:'))
      .split(':')
      .last
      .split('+')
      .first
      .trim();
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
  for (final empty in [false, true]) {
    for (final (w, h, top, bottom) in const [
      (393.0, 852.0, 59.0, 34.0),
      (320.0, 568.0, 20.0, 0.0),
    ]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          '${empty ? "Welcome" : "Locked"} Silk layout and version at $w and ${scale}x text',
          (t) async {
            final fixture = MotionFixture();
            t.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
            await fixture.start(t, empty: empty);
            final insets = FakeViewPadding(top: top * 2, bottom: bottom * 2);
            t.view
              ..physicalSize = Size(w * 2, h * 2)
              ..padding = insets
              ..viewPadding = insets;
            await t.pumpAndSettle();

            final buttons = find.byType(EngravedActionButton);
            expect(buttons, findsNWidgets(2));
            expect(find.byType(Divider), findsNothing);
            final art = t.getRect(find.byType(WelcomeArt));
            final first = t.getRect(buttons.first);
            final second = t.getRect(buttons.last);
            expect(art.left, closeTo(0, .01));
            expect(art.right, closeTo(w, .01));
            expect(first.center.dx, closeTo(w / 2, .01));
            expect(second.center.dx, closeTo(w / 2, .01));
            expect(first.top, closeTo(art.bottom, .01));
            expect(second.top - first.bottom, closeTo(11.5, .01));
            if (w == 393 && scale == 1) {
              expect(art.top, closeTo(123, .01));
              expect(first.top, closeTo(603.15, .01));
              expect(first.width, 317);
              expect(second.center.dy, closeTo(697.65, .01));
            }

            final footer = find.text('Version $version');
            expect(footer, findsOneWidget);
            if (scale > 1) {
              await t.ensureVisible(footer);
              await t.pumpAndSettle();
            }
            final rect = t.getRect(footer);
            expect(
              rect.top,
              greaterThan(t.getBottomLeft(find.byType(LaunchCard)).dy),
            );
            expect(rect.center.dx, closeTo(w / 2, .01));
            expect(rect.top, greaterThanOrEqualTo(top));
            expect(h - bottom - rect.bottom, inInclusiveRange(-.01, 34.0));
            expect(fixture.calls, ['checkStorage', 'statusBTC']);
            expect(fixture.service.events, isEmpty);
            expect(t.takeException(), isNull);
            await t.pumpWidget(const SizedBox.shrink());
          },
          variant: TargetPlatformVariant.only(TargetPlatform.android),
        );
      }
    }
  }
}
