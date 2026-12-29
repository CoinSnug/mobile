import 'dart:async';
import 'package:coinsnug_btc/pearl_key.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'motion122_test.dart' show MotionFixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader('DMSans')
          ..addFont(rootBundle.load('assets/DMSans_400Regular.ttf'))
          ..addFont(rootBundle.load('assets/DMSans_700Bold.ttf')))
        .load();
    await (FontLoader(
      'Manrope',
    )..addFont(rootBundle.load('assets/Manrope_700Bold.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final face = find.image(PearlKey.face);
  final key = find.image(PearlKey.keyArt);
  final label = find.text('Unlock wallet');
  final turn = find.byKey(const ValueKey('pearl-key-turn'));

  bool still(WidgetTester t) =>
      t.widget<Transform>(turn).transform.isIdentity();

  testWidgets('B4 paints the key and face in a single labelled button', (
    t,
  ) async {
    final f = MotionFixture();
    await f.start(t);
    await t.pumpAndSettle();
    expect(t.getRect(key), t.getRect(face));
    expect(t.getSize(face), const Size.square(100));
    expect(t.getCenter(key), const Offset(196.5, 635));
    expect(find.bySemanticsLabel('Unlock wallet'), findsOneWidget);
    expect(
      t.getSemantics(label),
      isSemantics(label: 'Unlock wallet', isButton: true, hasTapAction: true),
    );
    expect(still(t), isTrue);
    expect(f.calls, ['checkStorage', 'statusBTC']);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  testWidgets('Press turns the key, cancelling a press never starts approval', (
    t,
  ) async {
    final f = MotionFixture();
    await f.start(t);
    await t.pumpAndSettle();
    final held = await t.startGesture(t.getCenter(key));
    await t.pump();
    await t.pump(const Duration(milliseconds: 430));
    expect(still(t), isFalse);
    expect(f.calls, isNot(contains('openBTC')));
    await held.cancel();
    await t.pumpAndSettle();
    expect(still(t), isTrue);
    expect(f.calls, ['checkStorage', 'statusBTC']);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  for (final system in [true, false]) {
    testWidgets(
      'Pearl stays still with ${system ? "Android" : "app"} Reduce Motion',
      (t) async {
        final f = MotionFixture();
        await f.start(t, systemQuiet: system, savedQuiet: !system);
        await t.pumpAndSettle();
        final held = await t.startGesture(t.getCenter(label));
        await t.pump();
        await t.pump(const Duration(milliseconds: 430));
        expect(still(t), isTrue);
        expect(t.widget<PearlKey>(find.byType(PearlKey)).turn.value, 0);
        await held.cancel();
        await t.pumpAndSettle();
        expect(f.calls, isNot(contains('openBTC')));
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }

  testWidgets(
    'Key and text immediately hand off to one covered approval each',
    (t) async {
      final f = MotionFixture();
      await f.start(t);
      await t.pumpAndSettle();
      var prompts = 0;
      late Completer<String> result;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (call) async {
          if (call.method == 'statusBTC') return 'stored';
          expectSync(call.method, 'openBTC');
          prompts++;
          return result.future;
        },
      );
      for (final target in [key, label]) {
        result = Completer<String>();
        final previous = prompts;
        await t.tap(target);
        await t.pump();
        expect(prompts, previous + 1);
        expect(find.byKey(const ValueKey('unlock-cover')), findsOneWidget);
        expect(find.byType(PearlKey, skipOffstage: false), findsNothing);
        result.complete('cancelled');
        await t.pumpAndSettle();
        expect(still(t), isTrue);
        expect(label.hitTestable(), findsOneWidget);
        expect(find.text('Send'), findsNothing);
      }
      expect(prompts, 2);
      expect(f.service.events, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
}
