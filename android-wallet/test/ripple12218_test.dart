import 'package:coinsnug_btc/transfer_art.dart';
import 'package:coinsnug_btc/qr.dart';
import 'package:coinsnug_btc/ripple.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;
import 'wallet_test.dart' as vector;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final name in ['DMSans', 'SnugFigures']) {
      await (FontLoader(name)
            ..addFont(rootBundle.load('assets/${name}_400Regular.ttf'))
            ..addFont(rootBundle.load('assets/${name}_700Bold.ttf')))
          .load();
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  final amount = find.byKey(const ValueKey('ripple-amount'));
  final address = find.byKey(const ValueKey('ripple-recipient'));
  final qr = find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter is AddressPainter,
  );
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  for (final (width, height, ratio, scale) in const [
    (320.0, 568.0, 2.0, 1.0),
    (320.0, 568.0, 2.0, 2.0),
    (360.0, 780.0, 3.0, 1.25),
    (375.0, 667.0, 2.0, 1.0),
    (393.0, 852.0, 3.0, 1.0),
    (430.0, 932.0, 3.0, 2.0),
  ]) {
    testWidgets(
      'Ripple at ${width}pt / ${scale}x text keeps BTC, Max and the QR readable',
      (t) async {
        final f = MotionFixture();
        await f.start(t);
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final insets = FakeViewPadding(
          top: (height > 750 ? 59 : 20) * ratio,
          bottom: height > 750 ? 34 * ratio : 0,
        );
        t.view
          ..physicalSize = Size(width * ratio, height * ratio)
          ..devicePixelRatio = ratio
          ..padding = insets
          ..viewPadding = insets;
        await t.pumpAndSettle();
        await f.unlock(t);
        await t.pumpAndSettle();
        Future<void> tap(Finder control) async {
          await t.ensureVisible(control);
          await t.pumpAndSettle();
          await t.tap(control);
          await t.pumpAndSettle();
        }

        await tap(find.text('Send'));
        expect(find.byType(RippleAmount), findsOneWidget);
        expect(find.byType(TransferArt), findsOneWidget);
        expect(t.getRect(amount).bottom, lessThan(t.getRect(address).top));
        expect(
          t.getRect(find.byType(TransferArt)).bottom,
          lessThanOrEqualTo(t.getRect(find.text('Bitcoin address')).top + .1),
        );
        expect(find.byTooltip('Paste address'), findsNothing);
        final max = find.widgetWithText(TextButton, 'Max');
        expect(t.getSize(max).height, greaterThanOrEqualTo(48));
        await t.enterText(address, vector.b);
        await t.testTextInput.receiveAction(TextInputAction.next);
        await t.pumpAndSettle();
        final edit = find.descendant(
          of: amount,
          matching: find.byType(EditableText),
        );
        expect(t.widget<EditableText>(edit).focusNode.hasFocus, isTrue);
        for (final text in [
          '1',
          '0.00005',
          '0.0248564',
          '0.00000001',
          '20999999.99999999',
        ]) {
          await t.enterText(amount, text);
          await t.pumpAndSettle();
          final rect = t.getRect(amount);
          expect(rect.height, greaterThanOrEqualTo(48), reason: text);
          expect(rect.width, greaterThanOrEqualTo(48), reason: text);
          expect(rect.overlaps(t.getRect(max)), isFalse);
          expect(t.getRect(find.text('BTC')).overlaps(t.getRect(max)), isFalse);
          final render = t.state<EditableTextState>(edit).renderEditable;
          final first = render.getLocalRectForCaret(
            const TextPosition(offset: 0),
          );
          final last = render.getLocalRectForCaret(
            TextPosition(offset: text.length),
          );
          expect(
            last.top,
            closeTo(first.top, 1),
            reason: 'Unexpected line break for $text',
          );
          expect(last.left, greaterThan(first.left));
          expect(last.left, lessThanOrEqualTo(rect.width + 1));
          expect(first.left, greaterThanOrEqualTo(-1));
          expect(t.takeException(), isNull);
        }
        await tap(max);
        expect(t.widget<TextField>(amount).controller!.text, '0.0019964');
        await tap(find.byType(BackButton));
        await tap(find.text('Receive'));
        expect(find.byType(RippleReceive), findsOneWidget);
        expect(find.byType(EditableText), findsNothing);
        expect(find.text(vector.a), findsOneWidget);
        final code = t.getRect(qr);
        expect(code.width, code.height);
        final module = ratio * code.width / AddressQR.size;
        expect(module, closeTo(module.round(), .00001));
        expect(
          (t.widget<CustomPaint>(qr).painter! as AddressPainter).text,
          vector.a,
        );
        expect(t.getRect(find.text(vector.a)).top, greaterThan(code.bottom));
        expect(
          find.text('This address remains valid permanently.'),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }
}
