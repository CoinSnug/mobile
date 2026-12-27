import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_reader.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test.dart' show Offline;
import 'wallet_test.dart' as vector;

class _Probe extends BitcoinReader {
  int heads = 0;
  @override
  Future<bool> activityChanged(AddressHistory previous) async {
    heads++;
    return false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader('DMSans')
          ..addFont(rootBundle.load('assets/DMSans_400Regular.ttf'))
          ..addFont(rootBundle.load('assets/DMSans_700Bold.ttf')))
        .load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  testWidgets(
    'Loading feedback waits out fast operations and respects reduced motion',
    (t) async {
      Widget indicator(bool reduce) => MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: SnugLoader(label: 'Checking wallet'),
        ),
      );
      final status = find.bySemanticsLabel('Checking wallet');
      await t.pumpWidget(indicator(false));
      await t.pump(const Duration(milliseconds: 75));
      expect(status, findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 350));
      expect(t.binding.hasScheduledFrame, isFalse);
      await t.pumpWidget(indicator(false));
      await t.pump(const Duration(milliseconds: 350));
      expect(status, findsOneWidget);
      await t.pump(const Duration(milliseconds: 30));
      expect(t.binding.hasScheduledFrame, isTrue);
      await t.pumpWidget(indicator(true));
      await t.pump(const Duration(milliseconds: 30));
      expect(status, findsOneWidget);
      expect(t.binding.hasScheduledFrame, isFalse);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'Press feedback releases on cancel and stays still with reduced motion',
    (t) async {
      Widget target(bool reduce) => MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: const Center(
          child: PressScale(
            child: ColoredBox(
              color: Colors.blue,
              child: SizedBox.square(dimension: 56),
            ),
          ),
        ),
      );
      for (final reduce in [false, true]) {
        await t.pumpWidget(target(reduce));
        final f = find.byType(AnimatedScale);
        final pointer = await t.startGesture(t.getCenter(f));
        await t.pump();
        expect(
          t.widget<AnimatedScale>(f).scale,
          reduce ? equals(1) : lessThan(1),
        );
        await pointer.cancel();
        await t.pumpAndSettle();
        expect(t.widget<AnimatedScale>(f).scale, 1);
      }
    },
  );
  testWidgets(
    'Restore keyboard stays usable on a compact screen at double text size',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      addTearDown(t.view.reset);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final bus = t.binding.defaultBinaryMessenger;
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/local'),
        (c) async {
          expectSync(c.method, 'checkStorage');
          return 'btc-mainnet-v1';
        },
      );
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (c) async {
          expectSync(c.method, 'statusBTC');
          return 'empty';
        },
      );
      Future<void> press(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      final service = Offline();
      await t.pumpWidget(BitcoinApp(connect: () => service));
      await t.pumpAndSettle();
      await press(find.text('Restore wallet'));
      await press(find.byType(Checkbox));
      await press(find.text('Enter recovery words'));
      await press(find.text('Z'));
      await press(find.widgetWithText(ActionChip, 'zoo'));
      expect(find.textContaining('Word 2'), findsOneWidget);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await press(find.text('Undo'));
      expect(find.textContaining('Word 1'), findsOneWidget);
      expect(service.events, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  for (final spec in [
    (width: 320.0, height: 640.0, scale: 2.0, systemReduced: false),
    (width: 390.0, height: 844.0, scale: 1.0, systemReduced: false),
    (width: 480.0, height: 960.0, scale: 1.5, systemReduced: true),
  ]) {
    testWidgets(
      'Wallet and payment screens at ${spec.width}dp, ${spec.scale}x text',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(spec.width, spec.height);
        addTearDown(t.view.reset);
        t.platformDispatcher.textScaleFactorTestValue = spec.scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        t.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(disableAnimations: spec.systemReduced);
        addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
        final service = Offline();
        final bus = t.binding.defaultBinaryMessenger;
        var options = 0;
        bus.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/local'),
          (c) async {
            switch (c.method) {
              case 'checkStorage':
                return 'btc-mainnet-v1';
              case 'readFolio':
                return [0, 0, 0];
              case 'readBalance':
                return null;
              case 'writeBalance':
                return true;
              case 'pending':
                return '';
              case 'preferences':
                return options;
              case 'setPreferences':
                options = c.arguments as int;
                return true;
              default:
                throw StateError(c.method);
            }
          },
        );
        bus.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/vault'),
          (c) async {
            if (c.method == 'statusBTC') return 'stored';
            expectSync(c.method, 'openBTC');
            return [c.method, c.arguments, vector.fixture()];
          },
        );
        Future<void> press(Finder f) async {
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        Future<void> checkAccess() async {
          await expectLater(t, meetsGuideline(androidTapTargetGuideline));
          await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        }

        final probe = _Probe();
        await t.pumpWidget(
          BitcoinApp(connect: () => service, activityReader: () => probe),
        );
        await t.pumpAndSettle();
        await checkAccess();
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
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await t.pump();
        }
        await t.pumpAndSettle();
        expect(find.text('0.002 BTC'), findsOneWidget);
        await checkAccess();
        expect(
          MediaQuery.disableAnimationsOf(t.element(find.text('Receive'))),
          spec.systemReduced,
        );
        await press(find.text('Activity'));
        expect(probe.heads, 1);
        await press(find.text('Received', skipOffstage: false).first);
        expect(find.text('Transaction ID'), findsOneWidget);
        await checkAccess();
        await press(find.byTooltip('Close'));
        expect(find.text('Transaction ID'), findsNothing);
        await press(find.text('Settings'));
        await checkAccess();
        await press(find.text('Reduce motion'));
        expect(options, 4);
        await press(find.text('Wallet'));
        await press(find.text('Receive'));
        expect(find.text(vector.a), findsOneWidget);
        expect(
          MediaQuery.disableAnimationsOf(t.element(find.text(vector.a))),
          isTrue,
        );
        await checkAccess();
        await press(find.byType(BackButton));
        await press(find.text('Send'));
        await checkAccess();
        expect(find.byTooltip('Paste address'), findsNothing);
        final scanSize = t.getSize(
          find.ancestor(
            of: find.byTooltip('Scan QR code'),
            matching: find.byType(IconButton),
          ),
        );
        expect(scanSize.width, greaterThanOrEqualTo(48));
        expect(scanSize.height, greaterThanOrEqualTo(48));
        await t.enterText(find.byType(TextField).first, vector.b);
        t.view.viewInsets = const FakeViewPadding(bottom: 240);
        await t.pumpAndSettle();
        await press(find.text('Max'));
        expect(find.text('0.0000036 BTC'), findsOneWidget);
        t.view.resetViewInsets();
        await t.pumpAndSettle();
        await press(find.text('Review payment'));
        expect(find.text(vector.b), findsOneWidget);
        expect(find.text('0.002 BTC'), findsOneWidget);
        expect(find.text('0.0019964 BTC'), findsOneWidget);
        await checkAccess();
        await t.tap(find.byTooltip('Lock'));
        await t.pump();
        expect(find.text(vector.b), findsNothing);
        expect(find.text('0.002 BTC'), findsNothing);
        await t.pumpAndSettle();
        expect(find.text('Unlock wallet'), findsOneWidget);
        expect(service.events, ['read', 'read']);
      },
    );
  }
}
