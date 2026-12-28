import 'package:coinsnug_btc/fee_picker.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/network_fees.dart';
import 'package:coinsnug_btc/ripple.dart';
import 'package:coinsnug_btc/sea_glass.dart';
import 'package:coinsnug_btc/send_backdrop.dart';
import 'package:coinsnug_btc/send_motion.dart' show SendPainter;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final paint = find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter is SendPainter,
  );
  SendPainter painter(WidgetTester t) =>
      t.widget<CustomPaint>(paint).painter! as SendPainter;
  Widget window(Widget w, {bool active = true, bool quiet = false}) =>
      TickerMode(
        enabled: active,
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: quiet),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(child: w),
          ),
        ),
      );

  for (final (s, frame, ms) in [
    (SendMotion.camera, const Size.square(32), 1250),
    (SendMotion.fee, const Size.square(17), 1600),
    (SendMotion.prepare, const Size(180, 126), 2600),
    (SendMotion.check, const Size(180, 126), 2600),
    (SendMotion.process, const Size.square(24), 1240),
  ]) {
    testWidgets('Send ${s.name} keeps its slot and pauses for reduced motion', (
      t,
    ) async {
      final w = SnugLoader.send(s);
      await t.pumpWidget(window(w));
      final bounds = t.getRect(find.byType(SnugLoader));
      expect(bounds.size, frame);
      await t.pump(const Duration(milliseconds: 159));
      expect(paint, findsNothing);
      await t.pump(const Duration(milliseconds: 1));
      await t.pump(Duration(milliseconds: ms ~/ 2));
      expect(t.getSize(paint), frame);
      expect(painter(t).stage, s);
      expect(painter(t).clock.value, closeTo(.5, .002));
      expect(find.bySemanticsLabel(s.label), findsOneWidget);
      await t.pumpWidget(window(w, quiet: true));
      await t.pump();
      expect(painter(t).moving, isFalse);
      expect(t.binding.hasScheduledFrame, isFalse);
      expect(t.getRect(find.byType(SnugLoader)), bounds);
      await t.pumpWidget(window(w, active: false));
      await t.pump();
      expect(t.binding.hasScheduledFrame, isFalse);
      await t.pumpWidget(window(w));
      expect(painter(t).moving, isTrue);
      expect(find.bySemanticsLabel(s.label), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      expect(t.binding.hasScheduledFrame, isFalse);
    });
  }
  testWidgets('A cached BTC fee replaces the bars before their first frame', (
    t,
  ) async {
    Widget row(bool loading) => MaterialApp(
      home: Material(
        child: Center(
          child: NetworkFeeRow(
            speed: FeeSpeed.standard,
            cost: 422,
            loading: loading,
            onPressed: () {},
          ),
        ),
      ),
    );
    await t.pumpWidget(row(true));
    expect(t.widget<SnugLoader>(find.byType(SnugLoader)).stage, SendMotion.fee);
    await t.pump(const Duration(milliseconds: 100));
    await t.pumpWidget(row(false));
    await t.pumpAndSettle();
    expect(find.text('0.00000422 BTC'), findsOneWidget);
    expect(paint, findsNothing);
  });

  testWidgets(
    'The full-screen waits keep the BTC approval and warning on compact layouts',
    (t) async {
      t.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      for (final s in [SendMotion.prepare, SendMotion.check]) {
        final checking = s == SendMotion.check;
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: RippleWait(
                  s.label,
                  payment: s,
                  warn: checking,
                  approval: checking ? '0.001 BTC' : null,
                ),
              ),
            ),
          ),
        );
        await t.pump(const Duration(milliseconds: 200));
        await t.pump(const Duration(milliseconds: 320));
        expect(painter(t).stage, s);
        expect(find.text(s.label), findsOneWidget);
        expect(
          find.text('0.001 BTC'),
          checking ? findsOneWidget : findsNothing,
        );
        expect(
          find.textContaining('If interrupted'),
          checking ? findsOneWidget : findsNothing,
        );
        expect(
          t.getBottomLeft(paint).dy,
          lessThan(t.getTopLeft(find.text(s.label)).dy),
        );
        expect(find.text('Payment sent'), findsNothing);
        expect(t.takeException(), isNull);
      }
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final stage in [SendMotion.prepare, SendMotion.check]) {
    testWidgets(
      'White background tracks ${stage.name}, text and motion settings',
      (t) async {
        final checking = stage == SendMotion.check;
        final illustration = find.byType(SendBackdrop);
        final warning = find.textContaining('If interrupted');
        t.view
          ..physicalSize = const Size(393, 852)
          ..devicePixelRatio = 1;
        addTearDown(t.view.reset);
        Future<void> show({double scale = 1, bool still = false}) =>
            t.pumpWidget(
              MaterialApp(
                theme: Snug.theme(),
                home: Scaffold(
                  body: MediaQuery(
                    data: MediaQueryData(
                      size: const Size(393, 852),
                      disableAnimations: still,
                      textScaler: TextScaler.linear(scale),
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: RippleWait(
                        stage.label,
                        payment: stage,
                        warn: checking,
                        approval: checking ? '0.001 BTC' : null,
                        viewport: const Size(393, 704),
                      ),
                    ),
                  ),
                ),
              ),
            );
        await show();
        await t.pump(const Duration(milliseconds: 160));
        await t.pump(const Duration(milliseconds: 400));
        final art = t.widget<SendBackdrop>(illustration);
        expect(art.checking, checking);
        expect(art.heroCenterY, closeTo(t.getCenter(paint).dy, .01));
        expect(
          art.textBottom,
          closeTo(
            t.getRect(checking ? warning : find.text(stage.label)).bottom,
            .01,
          ),
        );
        expect(t.getRect(illustration).width, 393);
        expect(t.getRect(illustration).left, 0);
        expect(art.clock.isAnimating, isTrue);
        final phase = art.clock.value;
        await t.pump(const Duration(milliseconds: 2600));
        expect(art.clock.value, closeTo((phase + .5) % 1, .002));
        await show(scale: 1.8, still: true);
        await t.pumpAndSettle();
        final bigger = t.widget<SendBackdrop>(illustration);
        expect(bigger.textBottom, greaterThan(art.textBottom));
        expect(
          bigger.textBottom,
          closeTo(
            t.getRect(checking ? warning : find.text(stage.label)).bottom,
            .01,
          ),
        );
        expect(bigger.clock.isAnimating, isFalse);
        expect(t.binding.hasScheduledFrame, isFalse);
        expect(find.bySemanticsLabel(stage.label), findsOneWidget);
        await show();
        expect(t.widget<SendBackdrop>(illustration).clock.isAnimating, isTrue);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        expect(t.binding.hasScheduledFrame, isFalse);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Wallet setup keeps the original inlay and never uses payment art',
    (t) async {
      await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: RippleWait('Saving wallet…'))),
      );
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(SnugLoader), findsOneWidget);
      expect(find.byType(SendBackdrop), findsNothing);
      expect(paint, findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('The sent tiles finish once, hold without a ticker and exit', (
    t,
  ) async {
    final tiles = find.byKey(const ValueKey('sent-tiles'));
    await t.pumpWidget(window(const SeaGlassSent()));
    await t.pump(const Duration(milliseconds: 550));
    expect(tiles, findsOneWidget);
    expect(t.hasRunningAnimations, isTrue);
    await t.pump(const Duration(milliseconds: 750));
    expect(t.hasRunningAnimations, isFalse);
    expect(tiles, findsOneWidget);
    await t.pump(const Duration(milliseconds: 820));
    await t.pump(const Duration(milliseconds: 341));
    expect(tiles, findsNothing);
    expect(find.text('Payment sent'), findsNothing);
  });
}
