import 'package:coinsnug_btc/tidal.dart';
import 'dart:async';

import 'package:coinsnug_btc/artwork.dart';
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/bitcoin_results.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures112.dart';
import 'flow_test.dart' show Offline;
import 'wallet_test.dart' as vector;

class _FirstRead extends Offline {
  final requests = <Completer<AddressHistory>>[];
  final writes = <int>[];
  late BitcoinAddress address;

  @override
  Future<AddressHistory> sync(String owner) {
    address = BitcoinAddress.parse(owner)!;
    final request = Completer<AddressHistory>();
    requests.add(request);
    return request.future;
  }

  void reply({int count = 0, int pending = 0}) => requests.last.complete(
    history112(address: address, count: count, pending: pending),
  );
}

dynamic _home(WidgetTester t) => t.state(find.byType(Home));

Future<void> _wait(WidgetTester t, String label) async {
  for (var i = 0; i < 300 && find.text(label).evaluate().isEmpty; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await t.pump(const Duration(milliseconds: 60));
  }
  expect(find.text(label), findsOneWidget);
}

// The first read is intentionally held. Allow the entrance to finish without
// advancing a repeating loader all the way to the automatic lock.
Future<void> _settle(WidgetTester t) async {
  await t.pump();
  if (find
      .byType(SnugLoader)
      .evaluate()
      .any((e) => (e.widget as SnugLoader).stage == SendMotion.process)) {
    await t.pump(const Duration(milliseconds: 900));
    await t.pump(const Duration(milliseconds: 250));
  } else {
    await t.pumpAndSettle();
  }
}

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await _settle(t);
  await t.tap(target);
  await _settle(t);
}

// The real setup routes run with an in-memory vault and held network replies.
// restore_test.dart separately covers entering all words on the secure keyboard.
Future<_FirstRead> _begin(
  WidgetTester t, {
  bool restore = false,
  int preferences = 0,
  int? cached,
  String journal = '',
}) async {
  t.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(393, 852);
  addTearDown(t.view.reset);
  final client = _FirstRead();
  final bus = t.binding.defaultBinaryMessenger;
  Uint8List? saved;
  addTearDown(() {
    saved?.fillRange(0, saved!.length, 0);
  });
  bus.setMockMethodCallHandler(
    const MethodChannel('com.coinsnug.bitcoin/local'),
    (c) async {
      switch (c.method) {
        case 'checkStorage':
          return 'btc-mainnet-v1';
        case 'preferences':
          return preferences;
        case 'pending':
          return journal;
        case 'pendingRate':
          return 2;
        case 'readBalance':
          return cached == null ? null : [cached, 1765000000000];
        case 'writeBalance':
          client.writes.add(c.arguments[1] as int);
          return true;
        default:
          throw StateError(c.method);
      }
    },
  );
  bus.setMockMethodCallHandler(
    const MethodChannel('com.coinsnug.bitcoin/vault'),
    (c) async {
      if (c.method == 'statusBTC') return saved == null ? 'empty' : 'stored';
      if (c.method == 'saveBTC') {
        saved = Uint8List.fromList(c.arguments[1] as Uint8List);
        return [c.method, c.arguments[0], Uint8List.fromList(saved!)];
      }
      expectSync(c.method, 'openBTC');
      return [c.method, c.arguments, Uint8List.fromList(saved!)];
    },
  );
  await t.pumpWidget(BitcoinApp(connect: () => client));
  await _settle(t);
  await _tap(t, find.text(restore ? 'Restore wallet' : 'Create wallet'));
  await _tap(t, find.byType(Checkbox));
  final dynamic home = _home(t);
  if (restore) {
    await _tap(t, find.text('Enter recovery words'));
    home.words.addAll(backupIndices(vector.fixture()));
  } else {
    final show = find.text('Show recovery words');
    await t.ensureVisible(show);
    await _settle(t);
    await t.tap(show);
    await t.pump();
    await _wait(t, 'Write down all 24 words');
    await _tap(t, find.text('Confirm my backup'));
    for (final int index in home.positions) {
      home.answers.add(home.words[index]);
    }
    expect(home.answers, hasLength(3));
  }
  home.open(save: true);
  await _wait(t, 'Receive');
  // Both real creation and restoration hand off to the same clock, before
  // any network reply and after removing backup or recovery UI.
  final motion = preferences & 4 == 0;
  for (final key in ['gold-thread', 'gold-thread-wordmark']) {
    expect(find.byKey(ValueKey(key)), motion ? findsOneWidget : findsNothing);
  }
  expect(find.text('Confirm your backup', skipOffstage: false), findsNothing);
  expect(saved, isNotNull);
  expect(client.requests, hasLength(1));
  expect(client.writes, isEmpty);
  expect(home.history, isNull);
  expect(home.checked, isNull);
  expect(home.hasFunds, isFalse);
  expect(home.canPrepare, isFalse);
  return client;
}

void _empty() {
  expect(find.text('No payments yet'), findsOneWidget);
  expect(find.byType(PocketArt), findsOneWidget);
  expect(find.byType(FirstLookup), findsNothing);
}

void _assets() {
  expect(find.byKey(const ValueKey('asset-list')), findsOneWidget);
  expect(find.byType(DashboardPayments), findsNothing);
  expect(find.byType(PocketArt), findsNothing);
  expect(find.byType(FirstLookup), findsNothing);
}

void _unconfirmed(WidgetTester t) {
  _assets();
  expect(find.text('0 BTC'), findsOneWidget);
  expect(find.textContaining('Confirmed'), findsNothing);
  expect(find.textContaining('Block '), findsNothing);
  expect(_home(t).displayedBalance, isNull);
  expect(_home(t).lastUpdate, isNull);
  expect(_home(t).payments.tip, 0);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // Compare the actual application's layout before and after the block
    // status appears. Flutter's square test glyphs wrap this line.
    for (final family in ['DMSans', 'SnugFigures']) {
      await (FontLoader(family)
            ..addFont(rootBundle.load('assets/${family}_400Regular.ttf'))
            ..addFont(rootBundle.load('assets/${family}_700Bold.ttf')))
          .load();
    }
  });
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  for (final restoring in [false, true]) {
    testWidgets(
      '${restoring ? 'Restore' : 'Create'} plays Confluence only once while awaiting a first balance',
      (t) async {
        final client = await _begin(t, restore: restoring);
        final water = find.byType(TidalBand);
        final scene = t.widget<TidalBand>(water);
        expect(scene.entrance, TidalEntrance.confluence);
        expect(scene.clock.value, lessThan(.2));
        final mark = find.byKey(const ValueKey('gold-thread-wordmark'));
        expect(t.getCenter(mark).dy, lessThan(105));
        expect(
          find.text('Write down all 24 words', skipOffstage: false),
          findsNothing,
        );
        expect(
          find.text('Enter recovery words', skipOffstage: false),
          findsNothing,
        );
        await t.pump(const Duration(milliseconds: 250));
        expect(find.text('Receive').hitTestable(), findsNothing);
        expect(find.text(restoring ? '— BTC' : '0 BTC'), findsOneWidget);
        await t.pump(const Duration(milliseconds: 275));
        expect(find.text('Receive').hitTestable(), findsOneWidget);
        expect(mark, findsNothing);
        expect(scene.clock.value, inExclusiveRange(.6, .9));
        client.reply(count: restoring ? 1 : 0);
        await t.pump();
        await t.pump(const Duration(milliseconds: 460));
        expect(scene.clock.value, 1);
        expect(find.byKey(const ValueKey('tidal-surface')), findsOneWidget);
        expect(find.text(restoring ? '0.001 BTC' : '0 BTC'), findsOneWidget);
        expect(client.requests, hasLength(1));
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }
  testWidgets(
    'New wallet starts on zero on the very first dashboard frame, without a fake snapshot',
    (t) async {
      final client = await _begin(t);
      _unconfirmed(t);
      await _settle(t);
      _unconfirmed(t);
      expect(
        t.widget<SnugLoader>(find.byType(SnugLoader)).stage,
        SendMotion.process,
      );
      final position = t.getRect(find.byKey(const ValueKey('asset-list')));
      expect(t.widget<BitcoinPanel>(find.byType(BitcoinPanel)).status, isEmpty);
      expect(client.writes, isEmpty);
      client.reply();
      await _settle(t);
      _assets();
      expect(find.byType(SnugLoader), findsNothing);
      expect(find.text('0 BTC'), findsOneWidget);
      final settled = t.getRect(find.byKey(const ValueKey('asset-list')));
      expect(settled, position.translate(0, -24));
      expect(find.textContaining('Confirmed'), findsOneWidget);
      expect(client.writes, [0]);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
  testWidgets(
    'Silent retry updates the Bitcoin balance and retains the incoming payment in Activity',
    (t) async {
      final client = await _begin(t);
      client.requests.single.completeError(TimeoutException('Offline'));
      await _settle(t);
      _unconfirmed(t);
      await t.pump(const Duration(seconds: 5));
      expect(client.requests, hasLength(2));
      _unconfirmed(t);
      expect(client.writes, isEmpty);
      client.reply(count: 1);
      await _settle(t);
      expect(find.text('0.001 BTC'), findsOneWidget);
      _assets();
      await _tap(t, find.text('Activity'));
      expect(find.text('Received'), findsOneWidget);
      expect(find.text('No payments yet'), findsNothing);
      await _tap(t, find.text('Wallet'));
      expect(client.writes, [100000]);
      _home(t).sync();
      client.requests.last.completeError(TimeoutException('Offline again'));
      await _settle(t);
      expect(find.text('0.001 BTC'), findsOneWidget);
      await _tap(t, find.text('Activity'));
      expect(find.text('Received'), findsOneWidget);
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text('Status unknown'), findsNothing);
      expect(find.textContaining('Last checked'), findsWidgets);
      expect(client.writes, [100000]);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
  testWidgets(
    'Activity shares the fresh start and a pending receipt replaces the artwork even at zero',
    (t) async {
      final client = await _begin(t);
      await _tap(t, find.text('Activity'));
      expect(find.byKey(const ValueKey('portfolio-fallback')), findsOneWidget);
      expect(find.text('Not enough data'), findsOneWidget);
      _empty();
      await _tap(t, find.text('Wallet'));
      _unconfirmed(t);
      expect(client.requests, hasLength(1));
      client.reply(pending: 1);
      await _settle(t);
      expect(find.text('0 BTC'), findsOneWidget);
      expect(find.text('No payments yet'), findsNothing);
      _assets();
      await _tap(t, find.text('Activity'));
      expect(find.text('Pending'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
  testWidgets(
    'Restore never shows provisional zero or the empty illustration',
    (t) async {
      final client = await _begin(t, restore: true);
      await _settle(t);
      expect(find.text('— BTC'), findsOneWidget);
      expect(find.text('No payments yet'), findsNothing);
      _assets();
      await _tap(t, find.text('Activity'));
      expect(find.byType(FirstLookup), findsOneWidget);
      expect(find.text('No payments yet'), findsNothing);
      client.reply(count: 1);
      await _settle(t);
      await _tap(t, find.text('Wallet'));
      expect(find.text('0.001 BTC'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
  testWidgets(
    'Lock clears new-wallet display and rejects late results before reopening',
    (t) async {
      final client = await _begin(t);
      _unconfirmed(t);
      await _tap(t, find.byTooltip('Lock'));
      await t.tap(find.text('Unlock wallet'));
      await _wait(t, 'Receive');
      expect(client.requests, hasLength(2));
      client.requests.first.complete(
        history112(address: client.address, count: 1, pending: 0),
      );
      await _settle(t);
      expect(find.text('— BTC'), findsOneWidget);
      expect(find.text('No payments yet'), findsNothing);
      expect(client.writes, isEmpty);
      client.reply(count: 2);
      await _settle(t);
      expect(find.text('0.002 BTC'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
  testWidgets(
    'Visibility and satoshi preferences still apply before the first read',
    (t) async {
      await _begin(t, preferences: 7);
      await _settle(t);
      expect(find.text('••••'), findsNWidgets(6));
      expect(find.text('No payments yet'), findsNothing);
      expect(find.text('0 sat'), findsNothing);
      await _tap(t, find.text('Activity'));
      expect(find.byKey(const ValueKey('portfolio-private')), findsOneWidget);
      expect(find.byKey(const ValueKey('portfolio-total')), findsNothing);
      expect(find.text('Not enough data'), findsNothing);
      expect(find.text('Show balance'), findsOneWidget);
      expect(find.text('0 sat'), findsNothing);
      await _tap(t, find.text('Wallet'));
      await _tap(t, find.byTooltip('Show balance'));
      _assets();
      expect(find.text('0 sat'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
  testWidgets(
    'Existing local balance always takes precedence over an initial zero',
    (t) async {
      final client = await _begin(t, cached: 57000);
      expect(find.text('0.00057 BTC'), findsOneWidget);
      expect(find.text('No payments yet'), findsNothing);
      expect(client.writes, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
  testWidgets(
    'An outstanding local payment prevents a misleading empty dashboard',
    (t) async {
      final client = await _begin(t, journal: 'c' * 64);
      expect(find.text('Checking payment status'), findsNothing);
      expect(find.textContaining('Send pending'), findsOneWidget);
      expect(find.text('0 BTC'), findsNothing);
      expect(find.text('No payments yet'), findsNothing);
      expect(client.writes, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
}
