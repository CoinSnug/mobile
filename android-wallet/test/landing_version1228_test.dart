import 'dart:io';
import 'package:coinsnug_btc/motion.dart' show wordmark;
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
      'Manrope',
    )..addFont(rootBundle.load('assets/Manrope_700Bold.ttf'))).load();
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
            final mark = find.image(wordmark);
            final rule = find.byKey(const ValueKey('signature-divider'));
            final prefix = find.text(empty ? 'Set up your' : 'Wallet');
            final accent = find.text(empty ? 'wallet' : 'locked');
            final details = find.text(
              empty
                  ? 'Create a new wallet or restore one.'
                  : 'Your balance and activity are hidden.',
            );
            expect(t.getCenter(mark).dy, closeTo(t.getCenter(head).dy, .01));
            expect(t.getRect(mark).left, closeTo(28 * w / 393, .01));
            expect(t.getRect(head).bottom, lessThan(t.getRect(rule).top));
            expect(t.getRect(rule).bottom, lessThan(t.getRect(prefix).top));
            expect(
              t.getCenter(prefix).dy,
              closeTo(t.getCenter(accent).dy, .01),
            );
            expect(t.getRect(prefix).right, lessThan(t.getRect(accent).left));
            expect(t.getRect(accent).right, lessThan(t.getRect(rule).right));
            expect(t.getRect(accent).bottom, lessThan(t.getRect(details).top));
            final cards = t.getRect(
              find.byKey(ValueKey(empty ? 'setup-infinity' : 'silk-wave')),
            );
            expect(
              t.getRect(details).bottom,
              lessThan(cards.top + cards.height * (empty ? 292 : 310) / 852),
            );
            final panel = find.byKey(const ValueKey('setup-folio'));
            expect(panel, empty ? findsOneWidget : findsNothing);
            final state = empty ? 'setup' : 'locked';
            for (final side in ['front', 'back']) {
              expect(
                find.image(AssetImage('assets/entry/choice-$state-$side.png')),
                findsOneWidget,
              );
            }
            if (empty) {
              for (final row in [first, second]) {
                expect(
                  find.descendant(of: panel, matching: row),
                  findsOneWidget,
                );
                expect(t.getRect(row).width, t.getRect(panel).width);
                expect(t.getRect(row).height, greaterThanOrEqualTo(44));
              }
              expect(
                t.getRect(second).top - t.getRect(first).bottom,
                closeTo(1, .01),
              );
              expect(
                find.text('Start with a new recovery phrase.'),
                findsOneWidget,
              );
              expect(
                find.text('Use your existing recovery phrase.'),
                findsOneWidget,
              );
            }
            expect(t.getRect(head).top, greaterThanOrEqualTo(top - .01));
            expect(t.getRect(head).height, greaterThanOrEqualTo(44));
            expect(t.getRect(head).bottom, lessThan(t.getRect(first).top));
            expect(t.getRect(first).bottom, lessThan(t.getRect(second).top));
            expect(t.getCenter(first).dx, closeTo(w / 2, .01));
            if (w == 393 && scale == 1) {
              if (empty) {
                expect(t.getSize(first).width, 341);
                expect(t.getSize(panel), const Size(341, 193));
                expect(t.getCenter(first).dy, closeTo(595, .01));
                expect(t.getCenter(second).dy, closeTo(692, .01));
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

  for (final restore in [false, true]) {
    final id = restore ? 'restore' : 'create';
    testWidgets(
      'Folio routes $id from the illustration and the trailing edge',
      (t) async {
        final fixture = MotionFixture();
        await fixture.start(t, empty: true, systemQuiet: true);
        await t.pumpAndSettle();
        final row = find.byKey(ValueKey('button-$id'));
        final asset = restore ? 'restore' : 'new-wallet';
        final icon = find.descendant(
          of: row,
          matching: find.image(AssetImage('assets/entry/$asset.png')),
        );
        expect(t.getSize(icon), const Size.square(56));
        final region = t.getRect(row);
        for (final point in [
          t.getCenter(icon),
          region.centerRight - const Offset(25, 0),
        ]) {
          await t.tapAt(point);
          await t.pumpAndSettle();
          expect(
            find.text(restore ? 'Restore your wallet' : 'Back up your wallet'),
            findsOneWidget,
          );
          expect(
            find.text(restore ? 'Back up your wallet' : 'Restore your wallet'),
            findsNothing,
          );
          await t.tap(find.byType(BackButton));
          await t.pumpAndSettle();
          expect(row.hitTestable(), findsOneWidget);
        }
        expect(fixture.calls, isNot(contains('saveBTC')));
        expect(fixture.service.events, isEmpty);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }
}
