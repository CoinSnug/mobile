import 'dart:async';

import 'package:coinsnug_btc/folio_settings.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;

class _Phone {
  _Phone(this.t, {this.options = 0});
  final WidgetTester t;
  final fixture = MotionFixture();
  final writes = <int>[];
  int options;
  bool allow = true;
  Completer<bool>? reply;

  Future<void> start() async {
    await fixture.start(t);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/local'),
      (call) async {
        switch (call.method) {
          case 'checkStorage':
            return 'btc-mainnet-v1';
          case 'pending':
            return '';
          case 'preferences':
            return options;
          case 'setPreferences':
            final next = call.arguments as int;
            writes.add(next);
            if (reply != null) return reply!.future;
            if (!allow) return false;
            options = next;
            return true;
          case 'readBalance':
            return null;
          case 'writeBalance':
            return true;
          case 'readFolio':
            return [0, 0, 0];
          default:
            throw StateError(call.method);
        }
      },
    );
    await t.pumpAndSettle();
    await open();
  }

  Future<void> open() async {
    await fixture.unlock(t);
    await t.pumpAndSettle();
    await tap('Settings');
  }

  Future<void> tap(String label) async {
    final target = find.text(label);
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Future<void> picker() async {
    await tap('Fiat currency');
    expect(
      t.widget<FolioSheet>(find.byType(FolioSheet)).pane,
      FolioPage.currency,
    );
    expect(find.text('Save'), findsNothing);
  }

  void selected(String code) {
    for (final (name, iso) in const [
      ('US dollar', 'USD'),
      ('Australian dollar', 'AUD'),
      ('Euro', 'EUR'),
    ]) {
      final label = find.bySemanticsLabel('$name, $iso');
      expect(
        t.getSemantics(label),
        isSemantics(
          isButton: true,
          isSelected: code == iso,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
        ),
      );
    }
  }

  Future<void> finish() async {
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  }
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final sheet = find.byType(FolioSheet, skipOffstage: false);

  testWidgets(
    'Legacy settings start in USD and fiat writes preserve the six lower bits',
    (t) async {
      const legacy = 63;
      final phone = _Phone(t, options: legacy);
      await phone.start();
      final y = t.getCenter(find.text('Fiat currency')).dy;
      expect(y, greaterThan(t.getCenter(find.text('Bitcoin unit')).dy));
      expect(y, lessThan(t.getCenter(find.text('Haptic feedback')).dy));
      expect(find.text('USD'), findsOneWidget);
      await phone.picker();
      phone.selected('USD');
      await phone.tap('Australian dollar');
      expect(sheet, findsNothing);
      expect(find.text('AUD'), findsOneWidget);
      expect(phone.options, legacy | 64);
      await t.tap(find.byTooltip('Lock'));
      await t.pumpAndSettle();
      await phone.open();
      expect(find.text('AUD'), findsOneWidget);
      await phone.picker();
      phone.selected('AUD');
      await phone.tap('Euro');
      expect(sheet, findsNothing);
      expect(find.text('EUR'), findsOneWidget);
      await phone.picker();
      phone.selected('EUR');
      await phone.tap('US dollar');
      expect(sheet, findsNothing);
      expect(find.text('USD'), findsOneWidget);
      expect(phone.writes, [legacy | 64, legacy | 128, legacy]);
      await phone.finish();
    },
    variant: android,
  );

  testWidgets('Close, Back and reselecting the current currency never write', (
    t,
  ) async {
    final phone = _Phone(t, options: 128);
    await phone.start();
    await phone.picker();
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(sheet, findsNothing);
    await phone.picker();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(sheet, findsNothing);
    await phone.picker();
    await phone.tap('Euro');
    expect(sheet, findsNothing);
    expect(phone.writes, isEmpty);
    expect(find.text('EUR'), findsOneWidget);
    await phone.finish();
  }, variant: android);

  testWidgets('A failed save keeps the previous selection and allows retry', (
    t,
  ) async {
    final phone = _Phone(t)..allow = false;
    await phone.start();
    await phone.picker();
    await phone.tap('Australian dollar');
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(
        of: sheet,
        matching: find.text('Couldn’t save this setting. Try again.'),
      ),
      findsOneWidget,
    );
    phone.selected('USD');
    expect(phone.options, 0);
    phone.allow = true;
    await phone.tap('Australian dollar');
    expect(sheet, findsNothing);
    expect(find.text('AUD'), findsOneWidget);
    expect(phone.writes, [64, 64]);
    await phone.finish();
  }, variant: android);

  testWidgets('A second tap cannot overwrite an in-flight currency choice', (
    t,
  ) async {
    final reply = Completer<bool>();
    final phone = _Phone(t)..reply = reply;
    await phone.start();
    await phone.picker();
    await t.tap(find.text('Euro'));
    await t.pump();
    await t.tap(find.text('Australian dollar'));
    await t.pump();
    expect(phone.writes, [128]);
    expect(sheet, findsOneWidget);
    reply.complete(true);
    await t.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(find.text('EUR'), findsOneWidget);
    await phone.finish();
  }, variant: android);

  testWidgets('An old reply cannot change or dismiss a new wallet session', (
    t,
  ) async {
    final reply = Completer<bool>();
    final phone = _Phone(t)..reply = reply;
    await phone.start();
    await phone.picker();
    await t.tap(find.text('Australian dollar'));
    await t.pump();
    expect(phone.writes, [64]);
    final change = t.binding.handleAppLifecycleStateChanged;
    change(AppLifecycleState.inactive);
    await t.pump();
    expect(sheet, findsNothing);
    change(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    await phone.open();
    await phone.picker();
    reply.complete(true);
    await t.pumpAndSettle();
    expect(sheet, findsOneWidget);
    phone.selected('USD');
    expect(find.text('Couldn’t save this setting. Try again.'), findsNothing);
    await phone.finish();
  }, variant: android);

  testWidgets('All choices remain reachable at 320 pt with double-size text', (
    t,
  ) async {
    final phone = _Phone(t, options: 4);
    await phone.start();
    t.view
      ..physicalSize = const Size(640, 1136)
      ..padding = FakeViewPadding.zero
      ..viewPadding = FakeViewPadding.zero;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    for (final name in ['Australian dollar', 'Euro', 'US dollar']) {
      await phone.picker();
      await phone.tap(name);
      expect(sheet, findsNothing);
      expect(t.takeException(), isNull);
    }
    expect(phone.writes, [68, 132, 4]);
    await phone.finish();
  }, variant: android);
}
