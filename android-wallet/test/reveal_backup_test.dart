import 'dart:async';

import 'package:coinsnug_btc/main.dart' show BitcoinApp;
import 'package:coinsnug_btc/wallet.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'resume1221_test.dart' show nativeLock;
import 'wallet_test.dart' as vector;

// Only the public, deterministic wallet_test fixtures are used here.
Uint8List _other() => Uint8List.fromList(vector.fixture().reversed.toList());

class _Review {
  _Review(this.t);

  final WidgetTester t;
  final prompts = <String>[];
  final cancelled = <Object?>[];
  final unexpected = <String>[];
  final consent = find.byType(CheckboxListTile);
  final authenticate = find.text('Authenticate to view');
  final hide = find.text('Hide words', skipOffstage: false);
  FutureOr<Object?> Function(String token)? reply;
  String? unlockToken;

  ButtonStyleButton get button => t.widget<ButtonStyleButton>(
    find.ancestor(
      of: authenticate,
      matching: find.bySubtype<ButtonStyleButton>(),
    ),
  );

  void expectHidden() {
    expect(hide, findsNothing);
    expect(
      find.textContaining(RegExp(r'^\d{1,2}\. [a-z]+$'), skipOffstage: false),
      findsNothing,
    );
  }

  Future<void> tap(Finder item, {bool settle = true}) async {
    await t.ensureVisible(item);
    await t.pumpAndSettle();
    await t.tap(item);
    await t.pump();
    if (settle) await t.pumpAndSettle();
  }

  // Derivation uses an isolate outside the Flutter test clock.
  Future<void> waitFor(Finder item) async {
    for (var i = 0; i < 200 && item.evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await t.pump();
    }
    expect(item, findsOneWidget);
    await t.pumpAndSettle();
  }

  Future<void> start({bool narrow = false, bool shortLock = false}) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = narrow ? const Size(320, 640) : const Size(390, 844);
    addTearDown(t.view.reset);
    if (narrow) {
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    }
    final bus = t.binding.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/local'),
      (call) async {
        switch (call.method) {
          case 'checkStorage':
            return 'btc-mainnet-v1';
          case 'pending':
            return '';
          case 'preferences':
            return shortLock ? 4 | (1 << 4) : 4;
          case 'readBalance':
            return null;
          case 'readFolio':
            expectSync(call.arguments, vector.a);
            return [20220131, 6, 20220131];
          default:
            unexpected.add(call.method);
            throw StateError('Unexpected local operation');
        }
      },
    );
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/vault'),
      (call) async {
        switch (call.method) {
          case 'statusBTC':
            return 'stored';
          case 'openBTC':
            expectSync(unlockToken, isNull);
            unlockToken = call.arguments as String;
            return [call.method, unlockToken, vector.fixture()];
          case 'cancel1120':
            cancelled.add(call.arguments);
            return null;
          case 'revealBackup':
            final token = call.arguments as String;
            prompts.add(token);
            if (reply != null) return reply!(token);
            return [call.method, token, vector.fixture()];
          default:
            unexpected.add(call.method);
            throw StateError('Unexpected vault operation');
        }
      },
    );
    bus.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method.startsWith('Clipboard.')) unexpected.add(call.method);
      return null;
    });
    await t.pumpWidget(
      BitcoinApp(
        connect: () {
          unexpected.add('network');
          throw StateError('Offline session');
        },
      ),
    );
    await t.pumpAndSettle();
    await tap(find.text('Wallet options'));
    await tap(find.text('Unlock offline'), settle: false);
    await waitFor(find.text('Receive'));
    await tap(find.text('Settings'));
    expect(find.text('Backup check due'), findsOneWidget);
    await tap(find.text('Review backup'));
    await warnings();
    expect(prompts, isEmpty);
  }

  Future<void> warnings() async {
    expect(find.text('Verify backup'), findsOneWidget);
    expect(find.text('Every 6 months'), findsOneWidget);
    expect(find.textContaining('Your backup check is due'), findsOneWidget);
    await tap(find.text('View recovery words'));
    expectHidden();
    expect(
      find.textContaining('take every asset on every network'),
      findsOneWidget,
    );
    expect(find.textContaining('Stop screen sharing'), findsOneWidget);
    expect(find.textContaining('Never take a screenshot'), findsOneWidget);
    expect(find.textContaining('support will never ask'), findsOneWidget);
    expect(t.widget<CheckboxListTile>(consent).value, isFalse);
    expect(button.onPressed, isNull);
  }

  Future<void> approve() async {
    final before = prompts.length;
    await tap(consent);
    expect(button.onPressed, isNotNull);
    expect(prompts, hasLength(before));
    await tap(authenticate, settle: false);
    expect(prompts, hasLength(before + 1));
    expect(prompts.last, isNot(unlockToken));
    expect(prompts.toSet(), hasLength(prompts.length));
  }

  Future<void> show() async {
    await approve();
    await waitFor(hide);
    expect(find.textContaining('24 words cover every network'), findsOneWidget);
    final indices = backupIndices(vector.fixture());
    for (var i = 0; i < indices.length; i++) {
      expect(
        find.text('${i + 1}. ${backupEnglish[indices[i]]}'),
        findsOneWidget,
      );
    }
    expect(find.byType(SelectableText), findsNothing);
    expect(find.byType(EditableText), findsNothing);
  }

  Future<void> finish() async {
    expectHidden();
    expect(unexpected, isEmpty);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  }
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  testWidgets(
    'Each offline reveal needs fresh consent and approval and leaves the reminder due',
    (t) async {
      final page = _Review(t);
      await page.start(narrow: true);
      await page.show();
      await page.tap(page.hide);
      page.expectHidden();
      await page.warnings();
      await page.show();
      expect(page.prompts, hasLength(2));
      await t.binding.handlePopRoute();
      await t.pump();
      page.expectHidden();
      expect(find.text('Verify backup'), findsOneWidget);
      await page.tap(find.byTooltip('Close'));
      expect(find.text('Backup check due'), findsOneWidget);
      await page.finish();
    },
    variant: android,
  );

  for (final failure in [
    'cancelled',
    'interrupted',
    'passcode',
    'platform error',
    'wrong method',
    'stale token',
    'short reply',
    'other wallet',
  ]) {
    testWidgets('Recovery words stay hidden after $failure', (t) async {
      final page = _Review(t);
      await page.start();
      page.reply = (token) => switch (failure) {
        'platform error' => throw PlatformException(code: 'closed'),
        'wrong method' => ['openBTC', token, vector.fixture()],
        'stale token' => ['revealBackup', page.unlockToken, vector.fixture()],
        'short reply' => ['revealBackup', token, Uint8List(31)],
        'other wallet' => ['revealBackup', token, _other()],
        _ => failure,
      };
      await page.approve();
      await page.waitFor(find.textContaining('Your words stayed hidden.'));
      expect(t.widget<CheckboxListTile>(page.consent).value, isFalse);
      expect(page.button.onPressed, isNull);
      expect(find.text(vector.b), findsNothing);
      await page.finish();
    }, variant: android);
  }

  for (final interrupt in ['close', 'screenshot']) {
    testWidgets('A pending reveal cannot reopen after $interrupt', (t) async {
      final page = _Review(t);
      await page.start();
      final pending = Completer<Object?>();
      page.reply = (_) => pending.future;
      await page.approve();
      page.expectHidden();
      if (interrupt == 'close') {
        await t.tap(find.byTooltip('Close'));
        await t.pump();
      } else {
        await nativeLock(t, 'hideRecoveryWords');
      }
      expect(page.cancelled, [page.prompts.single]);
      await page.warnings();
      pending.complete(['revealBackup', page.prompts.single, vector.fixture()]);
      await t.pumpAndSettle();
      page.expectHidden();
      expect(page.button.onPressed, isNull);
      page.reply = null;
      await page.show();
      await page.tap(page.hide);
      await page.finish();
    }, variant: android);
  }

  for (final event in ['timeout', 'screenshot', 'capture', 'inactive']) {
    testWidgets('Recovery words leave the widget tree on $event', (t) async {
      final page = _Review(t);
      await page.start();
      await page.show();
      switch (event) {
        case 'timeout':
          await t.pump(const Duration(seconds: 55));
          expect(page.hide, findsOneWidget);
          // A touch can renew auto-lock but must not prolong the reveal.
          await page.tap(
            find.text(
              '1. ${backupEnglish[backupIndices(vector.fixture()).first]}',
            ),
          );
          await t.pump(const Duration(seconds: 6));
        case 'screenshot':
          await nativeLock(t, 'hideRecoveryWords');
        case 'capture':
          await nativeLock(t, 'lockForCapture');
        case 'inactive':
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          await t.pump();
      }
      page.expectHidden();
      if (event == 'inactive' || event == 'capture') {
        if (event == 'inactive') {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        } else {
          await nativeLock(t, 'showLock');
        }
        await t.pumpAndSettle();
        expect(find.text('Unlock wallet'), findsOneWidget);
      } else {
        await page.warnings();
      }
      await page.finish();
    }, variant: android);
  }

  testWidgets('Large type keeps both Hide and the word list usable', (t) async {
    final page = _Review(t);
    await page.start();
    await page.show();
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    for (final (w, h, scale) in [
      (375.0, 667.0, 2.0),
      (375.0, 667.0, 2.5),
      (390.0, 844.0, 3.0),
      (320.0, 568.0, 2.0),
      (320.0, 568.0, 2.5),
      (320.0, 568.0, 3.0),
    ]) {
      t.platformDispatcher.textScaleFactorTestValue = scale;
      t.view.physicalSize = Size(w, h);
      await t.pumpAndSettle();
      final visible = t.getRect(find.byKey(const ValueKey('visible-backup')));
      expect(visible.height, greaterThan(h / 2));
      expect(page.hide.hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    }
    await page.tap(page.hide);
    await page.finish();
  }, variant: android);
  testWidgets('Device approval can resume after a temporary inactive state', (
    t,
  ) async {
    final page = _Review(t);
    await page.start();
    final wait = Completer<Object?>();
    page.reply = (_) => wait.future;
    await page.approve();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    page.expectHidden();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    wait.complete(['revealBackup', page.prompts.single, vector.fixture()]);
    await page.waitFor(page.hide);
    await page.tap(page.hide);
    await page.finish();
  }, variant: android);
  testWidgets('Short wallet auto-lock takes priority over the display timer', (
    t,
  ) async {
    final page = _Review(t);
    await page.start(shortLock: true);
    await page.show();
    await t.pump(const Duration(seconds: 16));
    await t.pumpAndSettle();
    expect(find.text('Unlock wallet'), findsOneWidget);
    await page.finish();
  }, variant: android);
  testWidgets('Lock while prompt open', (t) async {
    final page = _Review(t);
    await page.start();
    final wait = Completer<Object?>();
    page.reply = (_) => wait.future;
    await page.approve();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    page.expectHidden();
    expect(page.cancelled, [page.prompts.single]);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    wait.complete(['revealBackup', page.prompts.single, vector.fixture()]);
    await t.pumpAndSettle();
    expect(find.text('Unlock wallet'), findsOneWidget);
    await page.finish();
  }, variant: android);
}
