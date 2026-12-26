import 'dart:async';

import 'package:coinsnug_btc/finish.dart' show SnugLoader;
import 'package:coinsnug_btc/main.dart' show appVersion;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;
import 'resume1221_test.dart' show background, foreground;

Future<void> press(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  testWidgets('Unresolved status shows progress without assuming a wallet', (
    t,
  ) async {
    final f = MotionFixture();
    final gate = Completer<String>();
    await f.start(t, check: gate.future);
    await t.pump(const Duration(milliseconds: 450));
    f.covered(t);
    final loader = find.byType(SnugLoader);
    expect(t.widget<SnugLoader>(loader).label, 'Checking wallet');
    expect(t.getCenter(loader).dy, greaterThan(426));
    gate.complete('stored');
    await t.pumpAndSettle();
    f.entry(t, progress: 1);
    expect(loader, findsNothing);
    expect(f.service.events, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);
  testWidgets(
    'Wallet options is public, reversible and removed on background',
    (t) async {
      final f = MotionFixture();
      await f.start(t);
      await t.pumpAndSettle();
      await press(t, find.text('Wallet options'));
      expect(find.text('Delete wallet'), findsOneWidget);
      expect(find.text('Version $appVersion'), findsOneWidget);
      await press(t, find.text('Privacy and support'));
      expect(find.text('Unlock offline'), findsOneWidget);
      expect(find.text('Delete wallet'), findsNothing);
      await press(t, find.byType(BackButton));
      f.entry(t, progress: 1);
      await press(t, find.text('Wallet options'));
      background(t);
      await t.pump();
      expect(find.text('Delete wallet', skipOffstage: false), findsNothing);
      foreground(t);
      await t.pumpAndSettle();
      f.entry(t, progress: 1);
      expect(f.calls, [
        'checkStorage',
        'statusBTC',
        'checkStorage',
        'statusBTC',
      ]);
      expect(f.service.events, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
  testWidgets(
    'Tuck and a cancelled device prompt preserve the settled locked screen',
    (t) async {
      final f = MotionFixture();
      await f.start(t);
      await t.pumpAndSettle();
      await f.unlock(t);
      await t.pumpAndSettle();
      await press(t, find.byTooltip('Lock'));
      f.entry(t, progress: 1);
      await press(t, find.text('Wallet options'));
      await press(t, find.byType(BackButton));
      f.entry(t, progress: 1);
      final requests = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (call) async {
          requests.add(call.method);
          return call.method == 'statusBTC' ? 'stored' : 'cancelled';
        },
      );
      await press(t, find.text('Unlock wallet'));
      expect(requests, ['openBTC', 'statusBTC']);
      expect(find.text('Send', skipOffstage: false), findsNothing);
      expect(find.text('Welcome'), findsNothing);
      f.entry(t, progress: 1);
      background(t);
      foreground(t);
      await t.pumpAndSettle();
      f.entry(t, progress: 1);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
  testWidgets('Quiet remains usable at 2.5x type on a compact Android phone', (
    t,
  ) async {
    final f = MotionFixture();
    await f.start(t);
    await t.pumpAndSettle();
    await f.unlock(t);
    await t.pumpAndSettle();
    await press(t, find.byTooltip('Lock'));
    t.view
      ..physicalSize = const Size(750, 1334)
      ..padding = const FakeViewPadding(top: 40)
      ..viewPadding = const FakeViewPadding(top: 40);
    t.platformDispatcher.textScaleFactorTestValue = 2.5;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    f.entry(t, progress: 1);
    final copy = t.getRect(find.text('Your balance and activity are hidden.'));
    final plane = t.getRect(find.byKey(const ValueKey('silk-wave')));
    expect(copy.bottom, lessThan(plane.top + plane.height * 310 / 852));
    for (final label in ['Unlock wallet', 'Wallet options']) {
      final text = find.text(label);
      await t.ensureVisible(text);
      await t.pumpAndSettle();
      expect(text.hitTestable(), findsOneWidget);
    }
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);
}
