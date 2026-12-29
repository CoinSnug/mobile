import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'motion122_test.dart' show MotionFixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader(
      'Manrope',
    )..addFont(rootBundle.load('assets/Manrope_700Bold.ttf'))).load();
    await (FontLoader('DMSans')
          ..addFont(rootBundle.load('assets/DMSans_400Regular.ttf'))
          ..addFont(rootBundle.load('assets/DMSans_700Bold.ttf')))
        .load();
  });

  final android = TargetPlatformVariant.only(TargetPlatform.android);

  void expectBold(
    WidgetTester t,
    Finder label,
    String family,
    double size,
    double tracking,
  ) {
    final style = t.widget<Text>(label).style!;
    expect(style.fontFamily, family);
    expect(style.fontWeight, FontWeight.w700);
    expect(style.fontSize, closeTo(size, .001));
    expect(style.letterSpacing, closeTo(tracking, .001));
  }

  void expectSignature(
    WidgetTester t,
    String prefix,
    String accent,
    double tracking,
  ) {
    final first = find.text(prefix);
    final last = find.text(accent);
    expectBold(t, first, 'Manrope', 42, tracking);
    expectBold(t, last, 'Manrope', 42, tracking);
    expect(t.widget<Text>(first).style!.color, const Color(0xff0f1d39));
    expect(t.widget<Text>(last).style!.color, const Color(0xff214ae8));
    expect(t.getCenter(first).dy, closeTo(t.getCenter(last).dy, .01));
    expect(find.bySemanticsLabel('$prefix $accent.'), findsOneWidget);
  }

  testWidgets('Signature on the lock screen preserves the unlock action', (
    t,
  ) async {
    final f = MotionFixture();
    await f.start(t);
    await t.pumpAndSettle();
    expectSignature(t, 'Wallet', 'locked', -1.6);
    expectBold(t, find.text('Unlock wallet'), 'DMSans', 16.8, -.38);
    expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
    expect(f.calls, isNot(contains('openBTC')));
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  for (final restore in [false, true]) {
    final action = restore ? 'Restore wallet' : 'Create wallet';
    testWidgets('$action opens accessible two-line guidance from Signature', (
      t,
    ) async {
      final f = MotionFixture();
      await f.start(t, empty: true);
      await t.pumpAndSettle();
      expectSignature(t, 'Set up your', 'wallet', -1.85);
      expectBold(t, find.text(action), 'DMSans', 18.6, -.55);
      await t.tap(find.text(action));
      await t.pumpAndSettle();
      final title = find.text(
        restore ? 'Restore your wallet' : 'Back up your wallet',
      );
      expectBold(t, title, 'Manrope', 26.5, -.94);
      final paragraph = t.renderObject<RenderParagraph>(
        find.descendant(of: title, matching: find.byType(RichText)),
      );
      final text = paragraph.text.toPlainText();
      double lineAt(int index) => paragraph
          .getOffsetForCaret(TextPosition(offset: index), Rect.zero)
          .dy;
      expect(lineAt(text.indexOf('your')), lineAt(0));
      expect(lineAt(text.indexOf('wallet')), greaterThan(lineAt(0)));
      expectBold(t, find.text('Keep your words private'), 'DMSans', 16.4, -.28);
      final next = find.text(
        restore ? 'Enter recovery words' : 'Show recovery words',
      );
      expectBold(t, next, 'DMSans', 16.8, -.38);

      t.view
        ..physicalSize = const Size(640, 1136)
        ..padding = const FakeViewPadding(top: 40)
        ..viewPadding = const FakeViewPadding(top: 40);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      final check = find.byType(Checkbox);
      await t.ensureVisible(check);
      await t.pumpAndSettle();
      await t.tap(check);
      await t.pumpAndSettle();
      await t.ensureVisible(next);
      await t.pumpAndSettle();
      expect(next.hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      expect(f.service.events, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    }, variant: android);
  }
}
