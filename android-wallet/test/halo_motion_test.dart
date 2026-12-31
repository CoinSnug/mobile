import 'dart:async';
import 'dart:ui' as ui;

import 'package:coinsnug_btc/finish.dart' show Snug;
import 'package:coinsnug_btc/halo.dart' show HaloStage, HaloWait;
import 'package:coinsnug_btc/main.dart' as app;
import 'package:coinsnug_btc/setup_art.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;
import 'resume1221_test.dart' show background, foreground;
import 'wallet_test.dart' as vector;

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final seal = find.byKey(const ValueKey('halo-lock'));
  final returning = find.byKey(const ValueKey('halo-return'));
  final launch = find.byKey(const ValueKey('launch-wordmark'));

  Future<void> press(WidgetTester t, Finder button) async {
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
  }

  // A visual cover alone is insufficient. The previous route, any open
  // sheet and the wallet's session data must disappear on the first frame.
  void cleared(WidgetTester t) {
    final dynamic home = t.state(find.byType(app.Home));
    expect(home.owner, isNull);
    expect(home.history, isNull);
    expect(home.folio, isNull);
    expect(home.words, isEmpty);
    expect(home.prefix, isEmpty);
    expect(find.byType(NavigationBar, skipOffstage: false), findsNothing);
    expect(find.byType(EditableText, skipOffstage: false), findsNothing);
    for (final label in ['Send', 'Receive', '0.002 BTC', vector.a]) {
      expect(find.text(label, skipOffstage: false), findsNothing);
    }
  }

  void disabled(String first, String second) {
    expect(find.text(first).hitTestable(), findsNothing);
    expect(find.text(second).hitTestable(), findsNothing);
  }

  for (final origin in ['Wallet', 'Settings', 'Inactivity']) {
    testWidgets('$origin closes the session before the first lock frame', (
      t,
    ) async {
      final fixture = MotionFixture();
      await fixture.start(t);
      await t.pumpAndSettle();
      await fixture.unlock(t);
      await t.pumpAndSettle();
      expect(find.text('0.002 BTC'), findsOneWidget);
      final native = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/lifecycle'),
        (call) async {
          native.add(call.method);
          return null;
        },
      );
      switch (origin) {
        case 'Wallet':
          await t.tap(find.byTooltip('Lock'));
        case 'Settings':
          await press(t, find.text('Settings'));
          final button = find.text('Lock wallet');
          await t.ensureVisible(button);
          await t.pumpAndSettle();
          await t.tap(button);
        case 'Inactivity':
          await press(t, find.text('Settings'));
          await press(t, find.text('Wallet addresses'));
          expect(find.text(vector.a), findsOneWidget);
          await t.pump(const Duration(seconds: 118));
          expect(find.text(vector.a), findsOneWidget);
          await t.pump(const Duration(seconds: 2));
      }
      await t.pump();
      expect(native, contains('close'));
      cleared(t);
      expect(seal, findsOneWidget);
      expect(returning, findsNothing);
      expect(launch, findsNothing);
      fixture.entry(t, tucking: true, progress: 0);
      disabled('Unlock wallet', 'Wallet options');
      await t.pump(const Duration(milliseconds: 480));
      cleared(t);
      expect(seal, findsOneWidget);
      disabled('Unlock wallet', 'Wallet options');
      fixture.entry(t, tucking: true, progress: 480 / 900);
      await t.pump(const Duration(milliseconds: 419));
      expect(seal, findsOneWidget);
      disabled('Unlock wallet', 'Wallet options');
      fixture.entry(t, tucking: true, progress: 899 / 900);
      await t.pump(const Duration(milliseconds: 1));
      fixture.entry(t, tucking: seal.evaluate().isNotEmpty, progress: 1);
      // Flutter completes the interpolation on the first tick past 900 ms.
      await t.pump(const Duration(microseconds: 1));
      expect(seal, findsNothing);
      await t.pumpAndSettle();
      fixture.entry(t, progress: 1);
      expect(find.text('Wallet options').hitTestable(), findsOneWidget);
      expect(find.text('Welcome'), findsNothing);
      expect(seal, findsNothing);
      expect(launch, findsNothing);
      expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
      expect(fixture.calls.where((c) => c == 'openBTC'), hasLength(1));
      expect(fixture.service.events, isNot(contains('post')));
      await t.pumpWidget(const SizedBox.shrink());
    }, variant: android);
  }

  testWidgets('Background during Tuck cancels Tuck and restarts Silk Wave', (
    t,
  ) async {
    final fixture = MotionFixture();
    await fixture.start(t);
    await t.pumpAndSettle();
    await fixture.unlock(t);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Lock'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 310));
    expect(seal, findsOneWidget);
    background(t);
    await t.pump();
    cleared(t);
    foreground(t);
    await t.pump();
    expect(launch, findsOneWidget);
    expect(seal, findsNothing);
    disabled('Unlock wallet', 'Wallet options');
    await t.pump();
    await t.pump(const Duration(milliseconds: 570));
    fixture.entry(t, progress: 570 / 1700);
    expect(seal, findsNothing);
    cleared(t);
    disabled('Unlock wallet', 'Wallet options');
    await t.pumpAndSettle();
    expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
    expect(fixture.calls.where((c) => c == 'openBTC'), hasLength(1));
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  for (final entry in ['Create', 'Restore', 'Restore entry']) {
    testWidgets('Back from $entry safely animates the setup screen once', (
      t,
    ) async {
      final fixture = MotionFixture();
      await fixture.start(t, empty: true);
      await t.pumpAndSettle();
      await press(
        t,
        find.text(entry == 'Create' ? 'Create wallet' : 'Restore wallet'),
      );
      if (entry == 'Restore entry') {
        await press(t, find.byType(Checkbox));
        await press(t, find.text('Enter recovery words'));
        await press(t, find.widgetWithText(TextButton, 'Z'));
        final dynamic home = t.state(find.byType(app.Home));
        expect(home.prefix, 'z');
      }
      await t.tap(find.byType(BackButton));
      await t.pump();
      cleared(t);
      expect(find.byType(ActionChip, skipOffstage: false), findsNothing);
      expect(find.byType(Checkbox, skipOffstage: false), findsNothing);
      expect(returning, findsOneWidget);
      expect(seal, findsNothing);
      expect(launch, findsNothing);
      disabled('Create wallet', 'Restore wallet');
      await t.pump(const Duration(milliseconds: 275));
      expect(returning, findsOneWidget);
      fixture.infinityCoin(t, const Offset(185, 381.5));
      expect(find.byKey(const ValueKey('infinity-mist')), findsNothing);
      expect(find.byKey(const ValueKey('infinity-symbols')), findsNothing);
      disabled('Create wallet', 'Restore wallet');
      await t.pump(const Duration(milliseconds: 370));
      expect(returning, findsNothing);
      await t.pumpAndSettle();
      expect(find.text('Create wallet').hitTestable(), findsOneWidget);
      expect(find.text('Restore wallet').hitTestable(), findsOneWidget);
      expect(fixture.calls, isNot(contains('saveBTC')));
      expect(fixture.service.events, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    }, variant: android);
  }

  for (final system in [true, false]) {
    for (final empty in [true, false]) {
      testWidgets(
        'Reduce Motion skips Halo and custom feedback, system $system, empty $empty',
        (t) async {
          final fixture = MotionFixture();
          await fixture.start(
            t,
            empty: empty,
            systemQuiet: system,
            savedQuiet: !system,
          );
          if (empty) {
            await t.pump();
            fixture.entry(t, empty: true, progress: 1);
            fixture.infinityCoin(t, const Offset(185, 381.5));
            expect(find.byKey(const ValueKey('infinity-mist')), findsNothing);
            expect(
              find.byKey(const ValueKey('infinity-symbols')),
              findsNothing,
            );
          }
          await t.pumpAndSettle();
          if (empty) {
            await press(t, find.text('Create wallet'));
            await t.tap(find.byType(BackButton));
          } else {
            await fixture.unlock(t);
            await t.pumpAndSettle();
            await t.tap(find.byTooltip('Lock'));
          }
          await t.pump();
          cleared(t);
          expect(seal, findsNothing);
          expect(returning, findsNothing);
          await t.pump(const Duration(milliseconds: 50));
          expect(seal, findsNothing);
          expect(returning, findsNothing);
          expect(launch, findsNothing);
          fixture.entry(t, empty: empty, progress: 1);
          expect(
            find.text(empty ? 'Create wallet' : 'Unlock wallet').hitTestable(),
            findsOneWidget,
          );
          await t.pumpAndSettle();
          expect(fixture.cues, isEmpty);
          await t.pumpWidget(const SizedBox.shrink());
        },
        variant: android,
      );
    }
  }

  testWidgets('Completing the seal never stands in for a storage check', (
    t,
  ) async {
    final fixture = MotionFixture();
    await fixture.start(t);
    await t.pumpAndSettle();
    await fixture.unlock(t);
    await t.pumpAndSettle();
    final storage = Completer<String>();
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/vault'),
      (call) async {
        expectSync(call.method, 'statusBTC');
        return storage.future;
      },
    );
    await t.tap(find.byTooltip('Lock'));
    await t.pump();
    expect(seal, findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    cleared(t);
    for (final label in [
      'Unlock wallet',
      'Wallet options',
      'Create wallet',
      'Restore wallet',
    ]) {
      expect(find.text(label, skipOffstage: false), findsNothing);
    }
    storage.complete('stored');
    await t.pumpAndSettle();
    fixture.entry(t, progress: 1);
    expect(seal, findsNothing);
    expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
    expect(find.text('Create wallet'), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  for (final stage in HaloStage.values) {
    testWidgets(
      'Public $stage illustration settles when Reduce Motion changes mid-load',
      (t) async {
        t.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(320, 568);
        addTearDown(t.view.reset);
        Widget frame(bool quiet) => MaterialApp(
          theme: Snug.theme(),
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: const Size(320, 568),
                textScaler: TextScaler.linear(2),
                disableAnimations: quiet,
              ),
              child: HaloWait(stage: stage),
            ),
          ),
        );
        final picture = find.byKey(const ValueKey('setup-illustration'));
        final painted = find.descendant(
          of: picture,
          matching: find.byType(CustomPaint),
        );
        Future<List<int>> pixels() async {
          final boundary = t.renderObject<RenderRepaintBoundary>(picture);
          final result = await t.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: .5);
            try {
              final raw = await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              );
              return raw!.buffer.asUint8List();
            } finally {
              image.dispose();
            }
          });
          return result!;
        }

        await t.pumpWidget(frame(false));
        final painter = t.widget<CustomPaint>(painted).painter! as SetupPainter;
        expect(painter.illustration, switch (stage) {
          HaloStage.creating => SetupIllustration.goldMosaic,
          HaloStage.saving => SetupIllustration.billfold,
          HaloStage.restoring => SetupIllustration.keyway,
        });
        final bounds = t.getRect(picture);
        final start = await pixels();
        expect(start.any((value) => value > 0), isTrue);
        await t.pump(const Duration(milliseconds: 350));
        expect(listEquals(await pixels(), start), isFalse);
        expect(t.getRect(picture), bounds);
        expect(find.byType(EditableText, skipOffstage: false), findsNothing);
        expect(find.byType(ActionChip, skipOffstage: false), findsNothing);
        await t.pumpWidget(frame(true));
        final resting = await pixels();
        expect(resting.any((value) => value > 0), isTrue);
        await t.pump(const Duration(milliseconds: 800));
        expect(listEquals(await pixels(), resting), isTrue);
        await t.pumpWidget(frame(false));
        await t.pump(const Duration(milliseconds: 400));
        expect(listEquals(await pixels(), resting), isFalse);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }
}
