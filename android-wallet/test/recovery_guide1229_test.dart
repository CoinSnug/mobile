import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;
import 'wallet_test.dart' as vector;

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

  for (final (width, height, top, bottom) in const [
    (320.0, 568.0, 20.0, 0.0),
    (393.0, 852.0, 59.0, 34.0),
    (430.0, 932.0, 59.0, 34.0),
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'Recovery guide stays local and readable at $width with $scale text',
        (t) async {
          final guide = find.byKey(const ValueKey('recovery-guide'));
          final fixture = MotionFixture();
          await fixture.start(t, savedQuiet: scale > 1);
          await t.pumpAndSettle();
          expect(guide, findsNothing);
          await fixture.unlock(t);
          await t.pumpAndSettle();
          final insets = FakeViewPadding(top: top * 2, bottom: bottom * 2);
          t.view
            ..physicalSize = Size(width * 2, height * 2)
            ..padding = insets
            ..viewPadding = insets;
          t.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          await t.pumpAndSettle();

          Future<void> press(String name) async {
            final label = find.text(name);
            await t.ensureVisible(label);
            await t.pumpAndSettle();
            await t.tap(label);
            await t.pumpAndSettle();
          }

          await press('Settings');
          expect(guide, findsNothing);
          final calls = List.of(fixture.calls);
          final network = List.of(fixture.service.events);
          Future<void> close() async {
            final button = find.byTooltip('Close');
            await t.ensureVisible(button);
            await t.pumpAndSettle();
            await t.tap(button);
            await t.pumpAndSettle();
          }

          Future<void> checkOrderAndAccess(List<Finder> items) async {
            double last = -double.infinity;
            for (final item in items) {
              expect(item, findsOneWidget);
              final r = t.getRect(item);
              expect(r.top, greaterThanOrEqualTo(last - .01));
              expect(r.left, greaterThanOrEqualTo(0));
              expect(r.right, lessThanOrEqualTo(width));
              last = r.bottom;
            }
            for (final item in items) {
              await t.ensureVisible(item);
              await t.pumpAndSettle();
              expect(
                item.hitTestable(),
                findsOneWidget,
                reason: item.toString(),
              );
            }
          }

          await press('Review backup');
          await checkOrderAndAccess([
            find.text('Verify backup'),
            find.text('Remind me'),
            find.text('Recovery details'),
            find.text('Recover without CoinSnug'),
            find.text('Wallet format'),
            find.text('Lost your backup?'),
          ]);
          await press('Recover without CoinSnug');
          expect(guide, findsOneWidget);
          expect(
            find.descendant(of: guide, matching: find.byType(EditableText)),
            findsNothing,
          );
          expect(
            find.descendant(
              of: guide,
              matching: find.bySubtype<ButtonStyleButton>(),
            ),
            findsNothing,
          );
          for (final phrase in [
            'If CoinSnug stops operating',
            'your original phone',
            'official source',
            'BIP39 and Native SegWit (BIP84)',
            'Restore or Import',
            '24 words in order',
            'BIP39 passphrase blank',
            'balance and past payments',
            'Never share your words or enter them on a website',
          ]) {
            expect(
              find.descendant(of: guide, matching: find.textContaining(phrase)),
              findsOneWidget,
            );
          }
          await checkOrderAndAccess([
            find.text('If CoinSnug stops operating'),
            find.textContaining('official source'),
            find.textContaining('Restore or Import'),
            find.textContaining('balance and past payments'),
            find.textContaining('Never share your words'),
          ]);
          await close();
          expect(guide, findsNothing);
          await press('Wallet format');
          await checkOrderAndAccess([
            find.textContaining('24 English words (BIP39) · No passphrase'),
            find.text('Account path, if asked'),
            find.text("m/84'/0'/0'"),
            find.text('First receiving address'),
            find.text(vector.a),
            find.textContaining("m/84'/0'/0'/0/0"),
          ]);
          await close();
          expect(find.text(vector.a), findsNothing);
          await press('Lost your backup?');
          await checkOrderAndAccess([find.text('Lost your 24 words?')]);
          await close();
          await close();
          expect(guide, findsNothing);
          expect(find.text(vector.a), findsNothing);
          await press('Review backup');
          await press('Recover without CoinSnug');
          expect(guide, findsOneWidget);
          expect(fixture.calls, calls);
          expect(fixture.service.events, network);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox.shrink());
        },
        variant: TargetPlatformVariant.only(TargetPlatform.android),
      );
    }
  }
}
