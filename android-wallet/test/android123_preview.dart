// Optional Android UI review. Run only with a new empty COINSNUG_FRAMES
// directory. The in-memory test service and mocked vault never use a phone,
// wallet file or Bitcoin network. This file is outside the production library.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/price_week.dart';
import 'package:coinsnug_btc/tidal.dart' show skyRibbon;
import 'package:coinsnug_btc/motion.dart' show wordmark;
import 'package:coinsnug_btc/inlay.dart' show inlayMark;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;

// Exercise the price-line layout using synthetic quotes in the optional
// offline capture. No account or market data is fetched for these frames.
class _SamplePrices implements FiatSource, WeekSource {
  @override
  Future<FiatRates> read() async => FiatRates.decode(
    '{"data":{"currency":"BTC","rates":{"USD":"50000","AUD":"75000","EUR":"45000"}}}',
  );

  @override
  Future<WeekHistory?> load(
    Asset asset,
    FiatCurrency currency,
    int hour, {
    TokenSpec? token,
  }) async {
    if (asset != Asset.btc || currency != FiatCurrency.usd || token != null) {
      return null;
    }
    return WeekHistory(
      hour,
      currency,
      List<double>.generate(
        169,
        (i) =>
            47800.0 + 12.5 * i + 440 * math.sin(i / 9) + 190 * math.sin(i / 3),
      ),
    );
  }

  @override
  void close() {}
}

Future<void> save(Directory output, String name, ui.Image image) async {
  final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
  await File(
    '${output.path}/$name.png',
  ).writeAsBytes(png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes));
}

// Only the presentation sheet is composited. Screen pixels are captured
// from the app's own widget tree with its bundled typefaces and painters.
Future<void> sheet(Directory output, List<ui.Image> views) async {
  const w = 1780.0;
  const h = 1000.0;
  const box = Rect.fromLTWH(0, 0, w, h);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(2);
  canvas.drawRect(
    box,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xfff7f9ff), Color(0xffe6ebfc), Color(0xffcfdcf9)],
        stops: [0, .49, 1],
      ).createShader(box),
  );
  void label(
    String text,
    double x,
    double y,
    double size,
    Color color, {
    bool right = false,
    FontWeight weight = FontWeight.w700,
  }) {
    final type = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'DMSans',
          fontSize: size,
          fontWeight: weight,
          color: color,
          letterSpacing: size >= 32 ? -1.0 : -.15,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    type.paint(canvas, Offset(right ? x - type.width : x, y - type.height / 2));
    type.dispose();
  }

  label('CoinSnug for Android', 58, 51, 38, const Color(0xff101932));
  label(
    '12.8.60   /   Sample wallet   /   390 dp',
    w - 58,
    51,
    21,
    const Color(0xff425688),
    right: true,
  );
  for (var n = 0; n < views.length; n++) {
    final screen = views[n];
    final dest = Rect.fromLTWH(56 + n * 426, 101, 390, 844);
    final edge = RRect.fromRectAndRadius(dest, const Radius.circular(31));
    final shell = edge.inflate(4);
    canvas.drawRRect(
      shell.shift(const Offset(0, 16)),
      Paint()
        ..color = const Color(0x27223683)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.drawRRect(
      shell.shift(const Offset(0, 4)),
      Paint()
        ..color = const Color(0x39233667)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawRRect(shell, Paint()..color = const Color(0xff1c2741));
    canvas.save();
    canvas.clipRRect(edge, doAntiAlias: true);
    canvas.drawImageRect(
      screen,
      Rect.fromLTWH(0, 0, screen.width.toDouble(), screen.height.toDouble()),
      dest,
      Paint()..filterQuality = FilterQuality.high,
    );
    canvas.restore();
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage((w * 2).round(), (h * 2).round());
  try {
    await save(output, 'CoinSnug-Android-12.8.60', image);
  } finally {
    image.dispose();
    picture.dispose();
  }
}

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
      'Manrope',
    )..addFont(rootBundle.load('assets/Manrope_700Bold.ttf'))).load();
    await (FontLoader(
      'SnugOpen',
    )..addFont(rootBundle.load('assets/SnugOpen_600SemiBold.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  testWidgets(
    'Android 12.8.60 offline screen review at 390 dp',
    (t) async {
      final output = Directory(Platform.environment['COINSNUG_FRAMES']!);
      expect(output.listSync(), isEmpty);
      // The ribbon is drawn directly by a painter. RawImage checks alone
      // can finish before its asynchronous decode in a widget test.
      await t.pumpWidget(const SizedBox.shrink());
      await t.runAsync(() async {
        final root = t.binding.rootElement!;
        await Future.wait([
          precacheImage(skyRibbon, root),
          precacheImage(wordmark, root),
          precacheImage(inlayMark, root),
        ]).timeout(const Duration(seconds: 15));
      });
      final f = MotionFixture();
      await f.start(t, prices: _SamplePrices.new, weeks: _SamplePrices.new);
      const edge = FakeViewPadding(top: 56, bottom: 40);
      t.view
        ..devicePixelRatio = 2
        ..physicalSize = const Size(780, 1688)
        ..padding = edge
        ..viewPadding = edge;
      await t.pump();
      final shots = <String, ui.Image>{};
      addTearDown(() {
        for (final image in shots.values) {
          image.dispose();
        }
      });
      Future<void> ready() async {
        bool loading() => t
            .widgetList<RawImage>(find.byType(RawImage))
            .any((w) => w.image == null);
        for (int i = 0; i < 100 && loading(); i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump();
        }
        expect(loading(), isFalse);
      }

      Future<void> capture(String name, {bool settle = true}) async {
        if (settle) await t.pumpAndSettle();
        await ready();
        if (settle) await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.byType(ActionChip), findsNothing);
        expect(find.text('Write down all 24 words'), findsNothing);
        final boundary =
            f.key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        expect(boundary.size, const Size(390, 844));
        await t.runAsync(() async {
          final screen = await boundary.toImage(pixelRatio: 2);
          shots[name] = screen;
          await save(output, name, screen);
        });
      }

      await capture('launch', settle: false);
      await capture('lock');
      await f.unlock(t);
      await capture('wallet');
      expect(find.byKey(const ValueKey('price-sparkline')), findsOneWidget);
      await t.tap(find.text('Send'));
      await capture('send');
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await t.tap(find.text('Receive'));
      await capture('receive');
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await t.tap(find.text('Activity'));
      await capture('activity');
      await t.tap(find.text('Settings'));
      await capture('settings');
      final about = find.text('About CoinSnug');
      await t.ensureVisible(about);
      await t.pumpAndSettle();
      await t.tap(about);
      await capture('about');
      expect(find.text('CoinSnug Pty Ltd'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      for (final row in ['Review backup', 'Recover without CoinSnug']) {
        final target = find.text(row);
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
      }
      await t.pumpAndSettle();
      await Scrollable.ensureVisible(
        t.element(find.text('If CoinSnug stops operating')),
        alignment: .04,
      );
      await capture('recovery');
      expect(f.service.events, ['read']);
      await t.pumpWidget(const SizedBox.shrink());
      await t.runAsync(
        () => sheet(output, [
          for (final key in ['lock', 'wallet', 'send', 'settings']) shots[key]!,
        ]),
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
