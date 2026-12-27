import 'dart:async';

import 'package:coinsnug_btc/folio_settings.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;

const _defaults = <String, Object>{
  'enabled': false,
  'received': true,
  'sent': true,
  'amounts': false,
  'confirmations': 1,
};

class _Phone {
  _Phone(this.t);
  final WidgetTester t;
  final fixture = MotionFixture();
  final writes = <Map<Object?, Object?>>[];
  final config = <Object?, Object?>{
    ..._defaults,
    'permission': 'unknown',
    'refresh': true,
    'paused': false,
    'ready': false,
  };
  int reads = 0, opens = 0, preferences = 0;
  Completer<Object?>? pending;
  bool deny = false, fail = false;
  static const local = MethodChannel('com.coinsnug.bitcoin/local');
  Future<Object?> handle(MethodCall call) async {
    switch (call.method) {
      case 'checkStorage':
        return 'btc-mainnet-v1';
      case 'pending':
        return '';
      case 'preferences':
        return preferences;
      case 'readFolio':
        return [0, 0, 0];
      case 'readBalance':
        return null;
      case 'writeBalance':
        return true;
      case 'notificationSettings':
        expectSync(call.arguments, isNull);
        reads++;
        return config;
      case 'setNotificationSettings':
        final choices = call.arguments as Map<Object?, Object?>;
        expectSync(
          choices.keys,
          unorderedEquals([
            ..._defaults.keys,
            if (config['bitcoinOnly'] == true && choices['expand'] == true)
              'expand',
          ]),
        );
        if (choices['expand'] == true) config['bitcoinOnly'] = false;
        writes.add(choices);
        if (pending != null) return pending!.future;
        if (fail) throw PlatformException(code: 'closed');
        if (deny) {
          config['permission'] = 'denied';
        } else if (choices['enabled'] == false) {
          config.addAll(_defaults);
          config['ready'] = false;
        } else {
          config.addAll(choices);
          config['permission'] = 'allowed';
          config['ready'] = true;
        }
        return config;
      case 'openNotificationSettings':
        expectSync(call.arguments, isNull);
        opens++;
        return true;
      default:
        throw StateError(call.method);
    }
  }

  Future<void> start({bool offline = false, bool compact = false}) async {
    await fixture.start(t);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(local, handle);
    await t.pumpAndSettle();
    if (offline) {
      await t.tap(find.byTooltip('Privacy and support'));
      await t.pumpAndSettle();
      await tap('Unlock offline');
      for (
        int i = 0;
        i < 200 && find.text('Settings').evaluate().isEmpty;
        i++
      ) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 32)),
        );
        await t.pump();
      }
    } else {
      await fixture.unlock(t);
    }
    await t.pumpAndSettle();
    await tap('Settings');
    expect(reads, 0);
    if (compact) {
      t.view
        ..physicalSize = const Size(640, 1136)
        ..padding = FakeViewPadding.zero
        ..viewPadding = FakeViewPadding.zero;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
    }
    await tap('Notifications');
    expect(
      t.widget<FolioSheet>(find.byType(FolioSheet)).pane,
      FolioPage.notifications,
    );
    expect(reads, 1);
    expect(writes, isEmpty);
  }

  Future<void> tap(String title) async {
    final item = find.text(title).last;
    await t.ensureVisible(item);
    await t.pumpAndSettle();
    await t.tap(item);
    await t.pumpAndSettle();
  }

  void toggle(String title, {required bool on, required bool enabled}) {
    expect(
      t.getSemantics(find.bySemanticsLabel(title)),
      isSemantics(
        hasToggledState: true,
        isToggled: on,
        isEnabled: enabled,
        hasTapAction: enabled,
      ),
    );
  }

  Future<void> finish() async {
    expect(t.takeException(), isNull);
    expect(fixture.service.events, isNot(contains('post')));
    await t.pumpWidget(const SizedBox.shrink());
  }
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  const master = 'Transaction notifications';

  for (final enabled in [false, true]) {
    testWidgets(
      'Foreground bridge only shares public confirmation rows when opted in ($enabled)',
      (t) async {
        final phone = _Phone(t);
        final calls = <MethodCall>[];
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/observations'),
          (call) async {
            calls.add(call);
            if (call.method == 'tip') return enabled;
            return null;
          },
        );
        await phone.start();
        expect(calls.map((c) => c.method), ['tip', if (enabled) 'observe']);
        expect(calls.first.arguments, 950000);
        if (enabled) {
          final values = calls.last.arguments as List;
          expect(values, hasLength(4));
          expect(values[0], 950000);
          expect(values[1], hasLength(64));
          expect(values[2], 2);
          final rows = values[3] as List;
          expect(rows, hasLength(2));
          for (final row in rows) {
            expect(row, hasLength(4));
            expect(row[0], hasLength(64));
            expect(row[1], isA<int>());
            expect(row[2], hasLength(64));
            expect(row[3], 100000);
          }
        }
        await phone.finish();
      },
      variant: android,
    );
  }

  testWidgets('Older Bitcoin consent only expands by explicit choice', (
    t,
  ) async {
    final phone = _Phone(t);
    phone.config.addAll({
      'enabled': true,
      'ready': true,
      'permission': 'allowed',
      'bitcoinOnly': true,
    });
    await phone.start();
    expect(phone.writes, isEmpty);
    await phone.tap('Show amounts');
    expect(phone.writes.last.containsKey('expand'), isFalse);
    await phone.tap('Enable all six assets');
    expect(phone.writes.last['expand'], isTrue);
    expect(phone.writes.last['amounts'], isTrue);
    expect(find.text('Enable all six assets'), findsNothing);
    expect(find.textContaining('USDT on Ethereum'), findsOneWidget);
    await phone.finish();
  }, variant: android);

  testWidgets(
    'Alerts require opt-in, separate directions and hide amounts by default',
    (t) async {
      final phone = _Phone(t);
      await phone.start();
      phone.toggle(master, on: false, enabled: true);
      phone.toggle('Incoming payments', on: true, enabled: false);
      phone.toggle('Outgoing payments', on: true, enabled: false);
      phone.toggle('Show amounts', on: false, enabled: false);
      expect(find.text('First confirmation'), findsOneWidget);
      expect(find.textContaining('mempool.space'), findsWidgets);
      expect(find.textContaining('network fees'), findsOneWidget);
      await phone.tap(master);
      expect(phone.writes.single, {..._defaults, 'enabled': true});
      phone.toggle(master, on: true, enabled: true);
      await phone.tap('Outgoing payments');
      expect(phone.writes.last['sent'], false);
      expect(phone.writes.last['received'], true);
      await phone.tap('Incoming payments');
      expect(phone.writes, hasLength(2));
      expect(find.textContaining('Keep one payment type on'), findsOneWidget);
      await phone.tap('Outgoing payments');
      await phone.tap('Incoming payments');
      await phone.tap('Show amounts');
      for (final depth in [3, 6, 1]) {
        await phone.tap('$depth');
        expect(phone.writes.last, {
          'enabled': true,
          'received': false,
          'sent': true,
          'amounts': true,
          'confirmations': depth,
        });
        expect(
          t.getSemantics(
            find.bySemanticsLabel(
              depth == 1 ? '1 confirmation' : '$depth confirmations',
            ),
          ),
          isSemantics(
            isSelected: true,
            isInMutuallyExclusiveGroup: true,
            hasTapAction: true,
          ),
        );
      }
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      await phone.tap('Notifications');
      phone.toggle('Incoming payments', on: false, enabled: true);
      phone.toggle('Show amounts', on: true, enabled: true);
      await phone.tap(master);
      expect(phone.writes.last['enabled'], isFalse);
      phone.toggle(master, on: false, enabled: true);
      phone.toggle('Show amounts', on: false, enabled: false);
      await phone.finish();
    },
    variant: android,
  );

  testWidgets('Blocked alerts offer Android Settings without re-prompting', (
    t,
  ) async {
    final phone = _Phone(t)..deny = true;
    phone.config['refresh'] = false;
    await phone.start();
    await phone.tap(master);
    expect(
      find.textContaining('Allow notifications for CoinSnug'),
      findsOneWidget,
    );
    expect(find.textContaining('background data permissions'), findsOneWidget);
    phone.toggle(master, on: false, enabled: false);
    await phone.tap('Open Android Settings');
    expect(phone.opens, 1);
    expect(phone.writes, hasLength(1));
    await phone.finish();
  }, variant: android);

  testWidgets(
    'Invalid or failed settings are retried without overwriting the store',
    (t) async {
      final phone = _Phone(t);
      phone.config['confirmations'] = 0;
      await phone.start();
      expect(find.text(master), findsNothing);
      phone.config['confirmations'] = 1;
      await phone.tap('Try again');
      phone.fail = true;
      await phone.tap(master);
      expect(
        find.textContaining('Couldn’t confirm the change'),
        findsOneWidget,
      );
      await phone.tap('Try again');
      expect(phone.reads, 3);
      expect(phone.writes, hasLength(1));
      phone.toggle(master, on: false, enabled: true);
      await phone.finish();
    },
    variant: android,
  );

  testWidgets('Offline unlock permits opting out but never enabling alerts', (
    t,
  ) async {
    final phone = _Phone(t);
    phone.config.addAll({
      'enabled': true,
      'permission': 'allowed',
      'paused': true,
    });
    await phone.start(offline: true);
    phone.toggle(master, on: true, enabled: true);
    phone.toggle('Show amounts', on: false, enabled: false);
    expect(find.textContaining('Checks pause offline'), findsOneWidget);
    await phone.tap(master);
    phone.toggle(master, on: false, enabled: false);
    expect(phone.writes.single['enabled'], false);
    expect(phone.fixture.service.events, isEmpty);
    await phone.finish();
  }, variant: android);

  for (final order in ['reply first', 'reply inactive', 'resume first']) {
    testWidgets('Notification permission keeps the same open sheet ($order)', (
      t,
    ) async {
      final result = Completer<Object?>();
      final phone = _Phone(t)..pending = result;
      await phone.start();
      final events = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/lifecycle'),
        (call) async {
          events.add(call.method);
          return null;
        },
      );
      final change = t.binding.handleAppLifecycleStateChanged;
      final allowed = order != 'reply inactive';
      void answer() => result.complete({
        ...phone.config,
        'enabled': allowed,
        'permission': allowed ? 'allowed' : 'denied',
      });

      await phone.tap(master);
      expect(phone.writes, hasLength(1));
      if (order == 'reply first') {
        answer();
        // Drain the method channel before Android sends its queued inactive
        // event, but do not draw a new active frame yet.
        await t.idle();
      }
      change(AppLifecycleState.inactive);
      if (order == 'reply inactive') answer();
      await t.pump();
      expect(events, isEmpty);
      expect(find.text(master), findsOneWidget);
      change(AppLifecycleState.resumed);
      if (order == 'resume first') answer();
      await t.pumpAndSettle();
      phone.toggle(master, on: allowed, enabled: allowed);
      expect(find.text('Unlock wallet'), findsNothing);
      expect(phone.reads, 1);
      expect(events, isEmpty);

      // An unrelated app switch must lock immediately after dismissal.
      change(AppLifecycleState.inactive);
      await t.pump();
      expect(events, contains('close'));
      change(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet'), findsOneWidget);
      expect(find.text(master, skipOffstage: false), findsNothing);
      await phone.finish();
    }, variant: android);
  }

  testWidgets('A permission prompt never extends the configured idle timeout', (
    t,
  ) async {
    final result = Completer<Object?>();
    final phone = _Phone(t)
      ..pending = result
      ..preferences = 1 << 4;
    await phone.start();
    await phone.tap(master);
    final change = t.binding.handleAppLifecycleStateChanged;
    change(AppLifecycleState.inactive);
    await t.pump(const Duration(seconds: 16));
    result.complete({
      ...phone.config,
      'enabled': true,
      'permission': 'allowed',
    });
    change(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('Unlock wallet'), findsOneWidget);
    expect(find.text(master, skipOffstage: false), findsNothing);
    expect(phone.writes, hasLength(1));
    await phone.finish();
  }, variant: android);

  testWidgets(
    'A pending permission reply cannot reveal a backgrounded wallet',
    (t) async {
      final completion = Completer<Object?>();
      final phone = _Phone(t)..pending = completion;
      await phone.start();
      final lifecycle = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/lifecycle'),
        (call) async {
          lifecycle.add(call.method);
          return null;
        },
      );
      await phone.tap(master);
      await phone.tap(master);
      expect(phone.writes, hasLength(1));
      final change = t.binding.handleAppLifecycleStateChanged;
      change(AppLifecycleState.inactive);
      await t.pump();
      expect(find.byType(FolioSheet), findsOneWidget);
      expect(lifecycle, isEmpty);
      // Hidden and paused states suppress rendering. Check the native close
      // immediately, then check the widget tree on the first resumed frame.
      change(AppLifecycleState.hidden);
      change(AppLifecycleState.paused);
      await t.pump();
      expect(lifecycle, contains('close'));
      change(AppLifecycleState.resumed);
      await t.pump();
      expect(find.byType(FolioSheet, skipOffstage: false), findsNothing);
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet'), findsOneWidget);
      completion.complete({
        ...phone.config,
        'enabled': true,
        'permission': 'allowed',
      });
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet'), findsOneWidget);
      expect(
        phone.fixture.calls.where((name) => name == 'openBTC'),
        hasLength(1),
      );
      expect(find.text(master, skipOffstage: false), findsNothing);
      await phone.finish();
    },
    variant: android,
  );

  testWidgets('All settings remain reachable on 320 pt at double text size', (
    t,
  ) async {
    final phone = _Phone(t);
    await phone.start(compact: true);
    await phone.tap(master);
    await phone.tap('Outgoing payments');
    await phone.tap('Show amounts');
    await phone.tap('6');
    expect(phone.writes.last['confirmations'], 6);
    await t.ensureVisible(find.text('Background checks'));
    await t.pumpAndSettle();
    await phone.finish();
  }, variant: android);
}
