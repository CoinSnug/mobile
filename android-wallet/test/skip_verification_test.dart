import 'dart:async';

import 'package:coinsnug_btc/folio_settings.dart' show FolioSheet;
import 'package:coinsnug_btc/halo.dart';
import 'package:coinsnug_btc/main.dart' as app;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;
import 'resume1221_test.dart' show background, foreground;

// Exercise the real creation flow with the vault decision held in memory.
class _Creation {
  _Creation(this.t);
  final WidgetTester t;
  final fixture = MotionFixture();
  final approval = Completer<bool>();
  final box = find.byType(Checkbox);
  final skip = find.text('Skip verification');
  final submit = find.widgetWithText(FilledButton, 'Skip and save');
  final wait = find.byType(HaloWait);
  dynamic get home => t.state(find.byType(app.Home));
  VoidCallback? get save => t.widget<FilledButton>(submit).onPressed;
  int get saves => fixture.calls.where((m) => m == 'saveBTC').length;

  // Check only the number of rows. Do not include generated words in logs.
  int get wordRows => t
      .widgetList<Text>(find.byType(Text, skipOffstage: false))
      .where((w) => RegExp(r'^\d+\. [a-z]+$').hasMatch(w.data ?? ''))
      .length;

  Future<void> tap(Finder target, {bool settle = true}) async {
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pump();
    if (settle) await t.pumpAndSettle();
  }

  Future<void> until(bool Function() ready) async {
    // The address worker runs outside the fake Flutter clock.
    for (int i = 0; i < 300 && !ready(); i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    expect(ready(), isTrue);
  }

  Future<void> start({bool quiet = false}) async {
    await fixture.start(t, empty: true, systemQuiet: quiet);
    await t.pumpAndSettle();
    bool stored = false;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/vault'),
      (c) async {
        if (c.method == 'statusBTC') return stored ? 'stored' : 'empty';
        fixture.calls.add(c.method);
        expectSync(c.method, 'saveBTC');
        if (!await approval.future) return 'cancelled';
        stored = true;
        return [
          c.method,
          c.arguments[0],
          Uint8List.fromList(c.arguments[1] as Uint8List),
        ];
      },
    );
    await tap(find.text('Create wallet'));
    expect(skip, findsNothing);
    await tap(box);
    await tap(find.text('Show recovery words'), settle: false);
    if (!quiet) await t.pump(haloCreateTime + const Duration(milliseconds: 1));
    await until(() => skip.evaluate().isNotEmpty);
    expect(wordRows, 24);
  }

  Future<void> warning() async {
    await tap(skip);
    expect(home.page, app.View.skipVerification);
    expect(find.text('Skip verification?'), findsOneWidget);
    expect(find.textContaining('24 words'), findsOneWidget);
    expect(find.textContaining('lose your funds'), findsOneWidget);
    expect(
      find.textContaining('across all networks in this wallet'),
      findsOneWidget,
    );
    expect(find.textContaining('Settings → Review backup'), findsOneWidget);
    expect(find.textContaining('authenticate'), findsOneWidget);
    expect(wordRows, 0);
    expect(find.byType(ActionChip, skipOffstage: false), findsNothing);
    expect(t.widget<Checkbox>(box).value, isFalse);
    expect(save, isNull);
    expect(saves, 0);
  }

  Future<void> accept({bool twice = false}) async {
    await tap(box);
    final repeated = save!;
    await tap(submit, settle: false);
    if (twice) repeated();
    expect(t.widget<HaloWait>(wait).stage, HaloStage.saving);
    expect(t.widget<HaloWait>(wait).approved, isFalse);
    expect(find.text('Saving your wallet'), findsOneWidget);
    expect(find.text('Skip verification?', skipOffstage: false), findsNothing);
    expect(wordRows, 0);
  }

  Future<void> finish() async {
    expect(fixture.calls, isNot(contains('writeFolio')));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  }
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  testWidgets(
    'Back cancels the warning and invalidates both previous actions',
    (t) async {
      final f = _Creation(t);
      await f.start();
      await f.warning();
      f.home.open(save: true);
      await t.pump();
      expect(f.home.busy, isFalse);
      final staleCheck = t.widget<Checkbox>(f.box).onChanged!;
      await f.tap(f.box);
      final staleSave = f.save!;
      await f.tap(find.byType(BackButton));
      expect(f.wordRows, 24);
      await f.warning();
      staleCheck(true);
      await t.pump();
      expect(f.save, isNull);
      await f.tap(f.box);
      staleSave();
      await t.pump();
      expect(f.home.busy, isFalse);
      await f.tap(f.box);
      expect(f.save, isNull);
      await f.tap(find.text('Go back'));
      expect(f.wordRows, 24);
      expect(f.saves, 0);
      await f.finish();
    },
    variant: android,
  );

  testWidgets(
    'Skip saves the generated wallet once and leaves the backup unchecked',
    (t) async {
      final f = _Creation(t);
      await f.start();
      final String address = f.home.expected;
      await f.warning();
      await f.accept(twice: true);
      await t.pump(haloApprovalTime - const Duration(milliseconds: 1));
      expect(f.saves, 0);
      await t.pump(const Duration(milliseconds: 2));
      await f.until(() => f.saves == 1);
      expect(f.home.words.isEmpty, isTrue);
      expect(f.fixture.service.events, isEmpty);
      f.approval.complete(true);
      await f.until(() => f.fixture.calls.contains('readBalance'));
      expect(t.widget<HaloWait>(f.wait).approved, isTrue);
      await t.pump(haloSetupCycle - const Duration(milliseconds: 1));
      expect(find.text('Receive'), findsNothing);
      expect(f.home.owner, isNull);
      await t.pump(const Duration(milliseconds: 2));
      await t.pumpAndSettle();
      expect(f.home.owner == address, isTrue);
      expect(f.saves, 1);
      await f.tap(find.text('Settings'));
      await f.tap(find.text('Review backup'));
      expect(
        find.descendant(
          of: find.byType(FolioSheet),
          matching: find.text('No check recorded'),
        ),
        findsOneWidget,
      );
      expect(find.text('View recovery words'), findsOneWidget);
      await f.tap(find.text('Verify backup'));
      expect(find.text('0 / 24'), findsOneWidget);
      expect(f.skip, findsNothing);
      await f.finish();
    },
    variant: android,
  );

  testWidgets(
    'Skip during the challenge still requires successful Android approval',
    (t) async {
      final f = _Creation(t);
      await f.start();
      await f.tap(find.text('Confirm my backup'));
      await f.tap(find.text('A'));
      await f.warning();
      await f.tap(find.byType(BackButton));
      expect(find.text('Confirm your backup'), findsOneWidget);
      f.home.open(save: true);
      await t.pump();
      expect(f.home.busy, isFalse);
      await f.warning();
      await f.accept();
      await t.pump(haloApprovalTime + const Duration(milliseconds: 1));
      await f.until(() => f.saves == 1);
      expect(f.home.prefix, isEmpty);
      expect(f.home.answers.isEmpty, isTrue);
      expect(f.home.positions.isEmpty, isTrue);
      f.approval.complete(false);
      await t.pumpAndSettle();
      expect(find.text('Create wallet'), findsOneWidget);
      expect(f.home.owner, isNull);
      expect(f.fixture.calls, isNot(contains('pending')));
      expect(f.fixture.service.events, isEmpty);
      await f.finish();
    },
    variant: android,
  );

  testWidgets(
    'Background clears the warning and a stale skip cannot affect Restore',
    (t) async {
      final f = _Creation(t);
      await f.start();
      await f.warning();
      await f.tap(f.box);
      final staleSave = f.save!;
      background(t);
      await t.pump();
      expect(f.home.words.isEmpty, isTrue);
      expect(f.home.expected, isNull);
      expect(f.home.consent, isFalse);
      foreground(t);
      await t.pumpAndSettle();
      await f.tap(find.text('Restore wallet'));
      await f.tap(f.box);
      await f.tap(find.text('Enter recovery words'));
      expect(f.skip, findsNothing);
      staleSave();
      await t.pump();
      expect(f.home.page, app.View.restore);
      expect(f.home.busy, isFalse);
      expect(f.saves, 0);
      await f.finish();
    },
    variant: android,
  );

  testWidgets(
    'Skip cannot save a wallet different from the one just displayed',
    (t) async {
      final f = _Creation(t);
      await f.start();
      await f.warning();
      f.home.expected = 'different';
      await f.accept();
      await t.pump(haloApprovalTime + const Duration(milliseconds: 1));
      await f.until(() => f.home.page == app.View.lock);
      await t.pumpAndSettle();
      expect(f.saves, 0);
      expect(f.home.owner, isNull);
      expect(f.home.words.isEmpty, isTrue);
      await f.finish();
    },
    variant: android,
  );

  testWidgets(
    'Large text fits a narrow warning and Reduce Motion avoids forced waits',
    (t) async {
      final f = _Creation(t);
      await f.start(quiet: true);
      t.view.physicalSize = const Size(640, 1280);
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      await f.warning();
      await f.accept();
      final start = t.binding.clock.now();
      await f.until(() => f.saves == 1);
      f.approval.complete(true);
      await f.until(() => find.text('Receive').evaluate().isNotEmpty);
      expect(t.binding.clock.now(), start);
      expect(f.home.owner, isNotNull);
      await f.finish();
    },
    variant: android,
  );
}
