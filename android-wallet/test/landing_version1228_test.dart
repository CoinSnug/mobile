import 'dart:io';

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
          '${empty ? "Setup" : "Locked"} Entry controls and version at $w and ${scale}x text',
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

            final first = find.byKey(
              ValueKey(empty ? 'button-create' : 'button-quiet'),
            );
            final second = find.byKey(
              ValueKey(empty ? 'button-restore' : 'button-options'),
            );
            final head = find.byTooltip('Privacy and support');
            expect(head, findsOneWidget);
            expect(t.getRect(head).top, greaterThanOrEqualTo(top - .01));
            expect(t.getRect(head).height, greaterThanOrEqualTo(44));
            expect(t.getRect(head).bottom, lessThan(t.getRect(first).top));
            expect(t.getRect(first).bottom, lessThan(t.getRect(second).top));
            expect(t.getCenter(first).dx, closeTo(w / 2, .01));
            if (w == 393 && scale == 1) {
              if (empty) {
                expect(t.getSize(first).width, 341);
                expect(t.getCenter(first).dy, closeTo(591.5, .01));
                expect(t.getCenter(second).dy, closeTo(695.5, 1));
              } else {
                final touch = find.image(
                  const AssetImage('assets/entry/touch.png'),
                );
                expect(t.getSize(touch), const Size.square(100));
                expect(t.getCenter(touch).dy, closeTo(635, .01));
                expect(t.getCenter(second).dy, closeTo(738, 1));
              }
            }
            expect(find.text('Version $version'), findsNothing);
            final action = empty ? head : find.text('Wallet options');
            await t.ensureVisible(action);
            await t.pumpAndSettle();
            await t.tap(action);
            await t.pumpAndSettle();
            final footer = find.text('Version $version');
            expect(footer, findsOneWidget);
            await t.ensureVisible(footer);
            await t.pumpAndSettle();
            final rect = t.getRect(footer);
            expect(rect.top, greaterThanOrEqualTo(top - .01));
            expect(rect.bottom, lessThanOrEqualTo(h - bottom + .01));
            await t.tap(find.byType(BackButton));
            await t.pumpAndSettle();
            expect(first.hitTestable(), findsOneWidget);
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
