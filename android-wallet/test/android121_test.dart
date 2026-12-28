import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test.dart' show Offline;
import 'wallet_test.dart' as vector;

// Layout tests only. All wallet, network and system calls use disposable test
// fixtures. No native device, real words or external network are involved.
typedef Preview121 = Future<void> Function(
  WidgetTester t,
  GlobalKey boundary,
  String page,
);

void main() => registerAndroidTests();

void registerAndroidTests({Preview121? capture}) {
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
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  for (final (w, h, scale, dpr, top, bottom) in const [
    (320.0, 568.0, 1.0, 2.0, 20.0, 0.0),
    (360.0, 740.0, 1.0, 3.0, 32.0, 48.0),
    (405.0, 900.0, 2.0, 2.0, 32.0, 24.0),
    (375.0, 667.0, 2.0, 2.0, 20.0, 0.0),
    (390.0, 844.0, 1.0, 3.0, 47.0, 34.0),
    (393.0, 852.0, 1.0, 3.0, 59.0, 34.0),
    (430.0, 932.0, 2.0, 3.0, 59.0, 34.0),
    (440.0, 956.0, 1.0, 3.0, 62.0, 34.0),
  ]) {
    testWidgets(
      'Android safe areas, wallet and review ${w}x$h ${scale}x text',
      (t) async {
        final insets = FakeViewPadding(top: top * dpr, bottom: bottom * dpr);
        t.view
          ..devicePixelRatio = dpr
          ..physicalSize = Size(w * dpr, h * dpr)
          ..viewPadding = insets
          ..padding = insets;
        addTearDown(t.view.reset);
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final offline = Offline();
        final bus = t.binding.defaultBinaryMessenger;
        var stored = false;
        bus.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/local'),
          (msg) async => switch (msg.method) {
            'checkStorage' => 'btc-mainnet-v1',
            'pending' => '',
            'readFolio' => [0, 0, 0],
            'readBalance' => null,
            'writeBalance' => true,
            'preferences' => 0,
            _ => throw StateError(msg.method),
          },
        );
        bus.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/vault'),
          (msg) async {
            if (msg.method == 'statusBTC') return stored ? 'stored' : 'empty';
            expectSync(msg.method, 'openBTC');
            return [msg.method, msg.arguments, vector.fixture()];
          },
        );
        final key = GlobalKey();
        Future<void> start() async {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await t.pumpWidget(
            RepaintBoundary(
              key: key,
              child: BitcoinApp(connect: () => offline),
            ),
          );
          await t.pumpAndSettle();
          expect(
            Theme.of(t.element(find.byType(Scaffold))).platform,
            TargetPlatform.android,
          );
        }

        Future<void> press(Finder finder) async {
          await t.ensureVisible(finder);
          await t.pumpAndSettle();
          await t.tap(finder);
          await t.pumpAndSettle();
        }

        void inside(Finder finder) {
          final area = t.getRect(finder);
          expect(
            area.top,
            greaterThanOrEqualTo(top - .01),
            reason: finder.toString(),
          );
          expect(
            area.bottom,
            lessThanOrEqualTo(h - bottom + .01),
            reason: finder.toString(),
          );
        }

        Future<void> check(String page) async {
          expect(t.takeException(), isNull);
          await expectLater(t, meetsGuideline(androidTapTargetGuideline));
          await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
          if (capture != null) await capture(t, key, '${w.toInt()}-$page');
        }

        await start();
        expect(find.text('Create wallet'), findsOneWidget);
        expect(find.text('Restore wallet'), findsOneWidget);
        inside(find.byTooltip('Privacy and support'));
        await check('setup');
        await press(find.text('Restore wallet'));
        expect(find.text('Restore your wallet'), findsOneWidget);
        await check('restore');
        expect(offline.events, isEmpty);
        await t.pumpWidget(const SizedBox.shrink());
        stored = true;
        await start();
        expect(find.text('locked'), findsOneWidget);
        expect(find.text('Welcome', skipOffstage: false), findsNothing);
        await check('locked');
        final unlock = find.text('Unlock wallet');
        await t.ensureVisible(unlock);
        await t.pumpAndSettle();
        await t.tap(unlock);
        for (
          int i = 0;
          i < 200 && find.text('Receive').evaluate().isEmpty;
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await t.pump();
        }
        await t.pumpAndSettle();
        expect(find.text('0.002 BTC'), findsOneWidget);
        inside(find.byTooltip('Lock'));
        for (final tab in ['Wallet', 'Activity', 'Settings']) {
          inside(find.text(tab));
        }
        await check('wallet');
        await press(find.text('Activity'));
        await check('activity overview');
        await t.ensureVisible(find.text('Received', skipOffstage: false).first);
        await t.pumpAndSettle();
        expect(find.text('Received').hitTestable(), findsWidgets);
        await check('activity');
        await press(find.text('Settings'));
        expect(find.text('Reduce motion'), findsOneWidget);
        await check('settings');
        await press(find.text('Wallet'));
        await press(find.text('Receive'));
        expect(find.text(vector.a), findsOneWidget);
        inside(find.byType(BackButton));
        await check('receive');
        await press(find.byType(BackButton));
        await press(find.text('Send'));
        final address = find.byType(TextField).first;
        expect(find.byTooltip('Paste address'), findsNothing);
        expect(
          find.descendant(
            of: address,
            matching: find.byTooltip('Scan QR code'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: address, matching: find.byType(IconButton)),
          findsOneWidget,
        );
        expect(t.widget<TextField>(address).enableInteractiveSelection, isTrue);
        await check('send');
        await t.enterText(find.byType(TextField).first, vector.b);
        final keyboard = h < 700 ? 245.0 : 330.0;
        t.view
          ..padding = FakeViewPadding(top: top * dpr)
          ..viewInsets = FakeViewPadding(bottom: keyboard * dpr);
        await t.pumpAndSettle();
        await press(find.text('Max'));
        expect(find.text('0.0000036 BTC'), findsOneWidget);
        t.view
          ..resetViewInsets()
          ..padding = insets;
        await t.pumpAndSettle();
        await press(find.text('Review payment'));
        expect(find.text(vector.b), findsOneWidget);
        expect(find.text('0.0019964 BTC'), findsOneWidget);
        await check('review');
        await press(find.byTooltip('Lock'));
        expect(find.text(vector.b), findsNothing);
        expect(find.text('Unlock wallet'), findsOneWidget);
        expect(offline.events, ['read', 'read']);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }
}
