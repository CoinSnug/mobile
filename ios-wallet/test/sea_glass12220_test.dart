import 'package:coinsnug_btc/dashboard.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/sea_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final family in ['DMSans', 'SnugFigures']) {
      await (FontLoader(family)
            ..addFont(rootBundle.load('assets/${family}_400Regular.ttf'))
            ..addFont(rootBundle.load('assets/${family}_700Bold.ttf')))
          .load();
    }
  });
  final pill = find.byKey(const ValueKey('sea-glass-pill'));
  final sent = find.text('Payment sent');
  final panel = find.byType(BitcoinPanel);
  const status = 'Block 950,000 · Send pending';
  Widget screen({
    int? visit = 1,
    double scale = 1,
    bool quiet = false,
    String value = '0.02486 BTC',
    VoidCallback? onTap,
  }) => MaterialApp(
    theme: Snug.theme(),
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: quiet,
          textScaler: TextScaler.linear(scale),
        ),
        child: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: MediaQuery.sizeOf(context).width < 360 ? 16 : 20,
              ),
              child: Column(
                children: [
                  BitcoinPanel(
                    unlocked: false,
                    value: value,
                    concealed: false,
                    status: status,
                    pending: true,
                    sentVisit: visit,
                    onToggle: () {},
                  ),
                  TextButton(
                    onPressed: onTap ?? () {},
                    child: const Text('Send'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  for (final (width, scale) in [
    (320.0, 2.0),
    (360.0, 1.4),
    (393.0, 1.0),
    (405.0, 1.0),
    (430.0, 2.0),
  ]) {
    testWidgets(
      'Sea glass stays over the wave at $width pt × $scale',
      (t) async {
        t.view
          ..physicalSize = Size(width, 800)
          ..devicePixelRatio = 1;
        addTearDown(t.view.reset);
        var taps = 0;
        await t.pumpWidget(screen(visit: null, scale: scale));
        expect(sent, findsNothing);
        final before = t.getRect(panel);
        final action = t.getRect(find.text('Send'));
        await t.pumpWidget(screen(scale: scale, onTap: () => taps++));
        await t.pump(const Duration(milliseconds: 750));
        expect(t.getRect(panel), before);
        expect(t.getRect(find.text('Send')), action);
        expect(pill, findsOneWidget);
        expect(find.bySemanticsLabel('Payment sent'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        final bounds = t.getRect(pill);
        expect(bounds.center.dx, closeTo(width / 2, .01));
        expect(bounds.center.dy, closeTo(before.bottom - 56, .01));
        if (scale == 1) {
          // The shared wording is wider than the original BTC-only label.
          // Allow subpixel font metrics while keeping the same height.
          expect(bounds.width, closeTo(204, 1));
          expect(bounds.height, 54);
        }
        expect(bounds.top, greaterThan(t.getBottomLeft(find.text(status)).dy));
        expect(bounds.bottom, lessThan(before.bottom));
        expect(bounds.left, greaterThanOrEqualTo(before.left - .1));
        expect(bounds.right, lessThanOrEqualTo(before.right + .1));
        expect(
          find.descendant(
            of: find.byType(SeaGlassSent),
            matching: find.byType(IgnorePointer),
          ),
          findsOneWidget,
        );
        await t.tap(find.text('Send'));
        expect(taps, 1);
        await t.pump(const Duration(milliseconds: 1500));
        await t.pumpAndSettle();
        expect(sent, findsNothing);
        expect(t.getRect(panel), before);
        expect(t.getRect(find.text('Send')), action);
        expect(find.text(status), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }

  testWidgets(
    'A refresh cannot restart the clock or replay an old acknowledgement',
    (t) async {
      await t.pumpWidget(screen());
      await t.pump(const Duration(milliseconds: 1100));
      expect(sent, findsOneWidget);
      await t.pumpWidget(screen(value: '0.012 BTC'));
      await t.pump(const Duration(milliseconds: 1100));
      await t.pumpAndSettle();
      expect(sent, findsNothing);
      await t.pumpWidget(screen(value: '0.1 BTC'));
      expect(sent, findsNothing);
      await t.pumpWidget(screen(visit: 2));
      await t.pump(const Duration(milliseconds: 760));
      expect(sent, findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('Reduced motion is static, announces once and still dismisses', (
    t,
  ) async {
    await t.pumpWidget(screen(quiet: true));
    final live = find.bySemanticsLabel('Payment sent');
    expect(live, findsOneWidget);
    final regions = find.byWidgetPredicate(
      (w) =>
          w is Semantics &&
          w.properties.liveRegion == true &&
          w.properties.label == 'Payment sent',
    );
    expect(regions, findsOneWidget);
    final frame = t.getRect(pill);
    await t.pump(const Duration(milliseconds: 450));
    expect(t.getRect(pill), frame);
    expect(t.hasRunningAnimations, isFalse);
    await t.pump(const Duration(milliseconds: 1700));
    expect(live, findsNothing);
    expect(sent, findsNothing);
    expect(find.text(status), findsOneWidget);
  });
  testWidgets('Enabling Reduce motion mid-flight lands on the final state', (
    t,
  ) async {
    await t.pumpWidget(screen());
    await t.pump(const Duration(milliseconds: 90));
    await t.pumpWidget(screen(quiet: true));
    expect(t.getRect(pill).height, 54);
    await t.pump(const Duration(milliseconds: 2031));
    expect(sent, findsNothing);
    await t.pumpWidget(screen());
    expect(sent, findsNothing);
  });
  testWidgets(
    'Leaving Wallet during entry cancels the notice and its deadline',
    (t) async {
      await t.pumpWidget(screen());
      await t.pump(const Duration(milliseconds: 75));
      await t.pumpWidget(const SizedBox.shrink());
      expect(sent, findsNothing);
      await t.pumpWidget(screen(visit: null));
      await t.pump(const Duration(seconds: 3));
      expect(sent, findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
