import 'dart:async';

import 'package:coinsnug_btc/halo.dart';
import 'package:coinsnug_btc/setup_art.dart';
import 'package:coinsnug_btc/main.dart' as app;
import 'package:coinsnug_btc/wallet.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;
import 'resume1221_test.dart' show background, foreground;
import 'wallet_test.dart' as vector;

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final wait = find.byType(HaloWait);
  final returning = find.byKey(const ValueKey('halo-return'));
  Future<void> hit(WidgetTester t, Finder button, {bool settle = true}) async {
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pump();
    if (settle) await t.pumpAndSettle();
  }

  Future<MotionFixture> begin(
    WidgetTester t, {
    bool restore = false,
    bool quiet = false,
  }) async {
    final fixture = MotionFixture();
    await fixture.start(t, empty: true, systemQuiet: quiet);
    await t.pumpAndSettle();
    await hit(t, find.text(restore ? 'Restore wallet' : 'Create wallet'));
    expect(find.text(restore ? 'Step 1 of 2' : 'Step 1 of 3'), findsOneWidget);
    expect(
      find.textContaining('coins and tokens on every network'),
      findsOneWidget,
    );
    expect(find.textContaining('all six assets'), findsNothing);
    final label = restore ? 'Enter recovery words' : 'Show recovery words';
    final button = find.widgetWithText(FilledButton, label);
    expect(t.widget<FilledButton>(button).onPressed, isNull);
    await hit(t, find.byType(Checkbox));
    await hit(t, button, settle: restore);
    return fixture;
  }

  // Let the real worker isolates finish without advancing Flutter's clock.
  Future<void> until(WidgetTester t, bool Function() reached) async {
    for (int i = 0; i < 250 && !reached(); i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    expect(reached(), isTrue);
  }

  Future<MotionFixture> prompt(
    WidgetTester t,
    Completer<bool> decision, {
    required bool restore,
    bool quiet = false,
  }) async {
    final f = await begin(t, restore: restore, quiet: quiet);
    final dynamic home = t.state(find.byType(app.Home));
    if (restore) {
      home.words.addAll(backupIndices(vector.fixture()));
    } else {
      await t.pump(const Duration(milliseconds: 1100));
      await until(
        t,
        () => find.text('Confirm my backup').evaluate().isNotEmpty,
      );
      await hit(t, find.text('Confirm my backup'));
      for (final int index in home.positions) {
        home.answers.add(home.words[index]);
      }
    }
    bool stored = false;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/vault'),
      (c) async {
        if (c.method == 'statusBTC') return stored ? 'stored' : 'empty';
        expectSync(c.method, 'saveBTC');
        f.calls.add(c.method);
        if (!await decision.future) return 'cancelled';
        stored = true;
        return [
          c.method,
          c.arguments[0],
          Uint8List.fromList(c.arguments[1] as Uint8List),
        ];
      },
    );
    home.open(save: true);
    await t.pump();
    if (!quiet) {
      await t.pump(const Duration(milliseconds: 599));
      expect(f.calls, isNot(contains('saveBTC')));
      await t.pump(const Duration(milliseconds: 2));
    }
    await until(t, () => f.calls.contains('saveBTC'));
    expect(t.widget<HaloWait>(wait).approved, isFalse);
    expect(home.words, isEmpty);
    return f;
  }

  for (final restore in [false, true]) {
    final label = restore ? 'Restore' : 'Create';
    testWidgets('$label gives the illustration a full cycle after approval', (
      t,
    ) async {
      final decision = Completer<bool>();
      final f = await prompt(t, decision, restore: restore);
      final confirm = find.text('Your phone will ask you to confirm.');
      expect(confirm, restore ? findsNothing : findsOneWidget);
      await t.pump(const Duration(milliseconds: 3150));
      expect(t.widget<HaloWait>(wait).approved, isFalse);
      expect(f.calls, isNot(contains('pending')));
      decision.complete(true);
      await t.pump();
      await until(t, () => f.calls.contains('readBalance'));
      final scene = t.widget<HaloWait>(wait);
      expect(scene.approved, isTrue);
      expect(scene.stage, restore ? HaloStage.restoring : HaloStage.saving);
      expect(confirm, findsNothing);
      expect(
        find.text(
          restore
              ? 'Restoring your accounts on all networks from one backup.'
              : 'Finishing setup on this phone.',
        ),
        findsOneWidget,
      );
      final art =
          t
                  .widget<CustomPaint>(
                    find.descendant(
                      of: find.byKey(const ValueKey('setup-illustration')),
                      matching: find.byType(CustomPaint),
                    ),
                  )
                  .painter!
              as SetupPainter;
      expect(art.phase.value, closeTo(.25, .001));
      await t.pump(const Duration(milliseconds: 1200));
      expect(art.phase.value, closeTo(.75, .001));
      await t.pump(const Duration(milliseconds: 1199));
      expect(wait, findsOneWidget);
      expect(find.text('Receive'), findsNothing);
      expect(f.service.events, isEmpty);
      expect((t.state(find.byType(app.Home)) as dynamic).owner, isNull);
      await t.pump(const Duration(milliseconds: 2));
      await t.pump();
      expect(find.text('Receive'), findsOneWidget);
      expect(find.byKey(const ValueKey('gold-thread')), findsOneWidget);
      expect(confirm, findsNothing);
      expect(f.calls.where((c) => c == 'saveBTC'), hasLength(1));
      await t.pumpWidget(const SizedBox.shrink());
    }, variant: android);
  }

  testWidgets('Cancelling approval skips the cycle and returns to setup', (
    t,
  ) async {
    final decision = Completer<bool>();
    final f = await prompt(t, decision, restore: true);
    decision.complete(false);
    await t.pump();
    await t.pump();
    expect(wait, findsNothing);
    expect(find.text('Receive'), findsNothing);
    expect(f.calls, isNot(contains('pending')));
    expect(f.service.events, isEmpty);
    await t.pumpAndSettle();
    expect(find.text('Restore wallet'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  testWidgets('Background after approval cancels the dashboard handoff', (
    t,
  ) async {
    final decision = Completer<bool>();
    final f = await prompt(t, decision, restore: true);
    decision.complete(true);
    await until(t, () => f.calls.contains('readBalance'));
    await t.pump(const Duration(milliseconds: 900));
    expect(t.widget<HaloWait>(wait).approved, isTrue);
    background(t);
    await t.pump();
    foreground(t);
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 3));
    expect(wait, findsNothing);
    expect(find.text('Unlock wallet'), findsOneWidget);
    expect(find.text('Receive'), findsNothing);
    expect(f.service.events, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  testWidgets('Reduce Motion skips the post-approval wait', (t) async {
    final decision = Completer<bool>();
    final f = await prompt(t, decision, restore: true, quiet: true);
    final now = t.binding.clock.now();
    decision.complete(true);
    await until(t, () => find.text('Receive').evaluate().isNotEmpty);
    expect(t.binding.clock.now(), now);
    expect(wait, findsNothing);
    expect(f.calls, contains('readBalance'));
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  void noBackup(WidgetTester t, MotionFixture fixture) {
    final dynamic state = t.state(find.byType(app.Home));
    for (final list in [state.positions, state.answers, state.words]) {
      expect((list as List).isEmpty, isTrue);
    }
    expect(state.expected, isNull);
    expect(state.prefix, '');
    expect(state.consent, isFalse);
    expect(state.owner, isNull);
    expect(wait, findsNothing);
    expect(
      find.text('Write down all 24 words', skipOffstage: false),
      findsNothing,
    );
    expect(find.text('Confirm your backup', skipOffstage: false), findsNothing);
    expect(find.byType(ActionChip, skipOffstage: false), findsNothing);
    expect(fixture.calls, isNot(contains('saveBTC')));
    expect(fixture.calls, isNot(contains('openBTC')));
    expect(fixture.service.events, isEmpty);
  }

  for (final interrupt in ['Back', 'Background']) {
    for (final restore in [false, true]) {
      testWidgets(
        '$interrupt while preparing ${restore ? "a restore" : "24 words"} cancels before the system prompt',
        (t) async {
          final f = await begin(t, restore: restore);
          if (restore) {
            expect(find.text('Step 2 of 2'), findsOneWidget);
            final dynamic home = t.state(find.byType(app.Home));
            // The full keyboard is covered in restore_test. For cancellation,
            // arrange a valid disposable example without rendering its words.
            home.words.addAll(backupIndices(vector.fixture()));
            home.open(save: true);
            await t.pump();
          }
          expect(
            t.widget<HaloWait>(wait).stage,
            restore ? HaloStage.restoring : HaloStage.creating,
          );
          await t.pump(const Duration(milliseconds: 150));
          expect(find.byType(Checkbox), findsNothing);
          expect(find.text('Write down all 24 words'), findsNothing);
          expect(f.calls, isNot(contains('saveBTC')));
          if (interrupt == 'Back') {
            await t.tap(find.byType(BackButton));
            await t.pump();
            expect(returning, findsOneWidget);
          } else {
            background(t);
            await t.pump();
            expect(returning, findsNothing);
            foreground(t);
            await t.pump();
          }
          noBackup(t, f);
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 200)),
          );
          await t.pump(const Duration(seconds: 2));
          await t.pumpAndSettle();
          noBackup(t, f);
          expect(find.text('Create wallet').hitTestable(), findsOneWidget);
          expect(find.text('Restore wallet').hitTestable(), findsOneWidget);
          await t.pumpWidget(const SizedBox.shrink());
        },
        variant: android,
      );
    }
  }
  for (final challenge in [false, true]) {
    testWidgets(
      'Back discards ${challenge ? "the challenge" : "the displayed words"} on frame one',
      (t) async {
        final f = await begin(t);
        await t.pump(const Duration(milliseconds: 350));
        expect(wait, findsOneWidget);
        await t.pump(haloCreateTime);
        for (int i = 0; i < 200 && wait.evaluate().isNotEmpty; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await t.pump();
        }
        await t.pumpAndSettle();
        expect(find.text('Step 2 of 3'), findsOneWidget);
        if (challenge) {
          await hit(t, find.text('Confirm my backup'));
          expect(find.text('Step 3 of 3'), findsOneWidget);
        }
        await t.tap(find.byType(BackButton));
        await t.pump();
        noBackup(t, f);
        expect(returning, findsOneWidget);
        await t.pumpAndSettle();
        expect(find.text('Create wallet').hitTestable(), findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }

  testWidgets(
    'Reduced motion requires no minimum clock time before word display',
    (t) async {
      final f = await begin(t, quiet: true);
      final clock = t.binding.clock.now();
      for (int i = 0; i < 200 && wait.evaluate().isNotEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await t.pump();
      }
      expect(find.text('Step 2 of 3'), findsOneWidget);
      expect(t.binding.clock.now(), clock);
      await t.tap(find.byType(BackButton));
      await t.pump();
      expect(returning, findsNothing);
      noBackup(t, f);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
}
