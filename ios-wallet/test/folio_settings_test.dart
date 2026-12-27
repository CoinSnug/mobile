import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/folio_settings.dart';
import 'package:coinsnug_btc/folio_store.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/qr.dart';
import 'package:coinsnug_btc/token_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;
import 'native_flow_test.dart' show sender, recipient;
import 'wallet_test.dart' as vector;

/// Exercise the production navigation and lifecycle with a local-only store.
class _Phone {
  _Phone(this.t);
  final WidgetTester t;
  final fixture = MotionFixture();
  final reads = <Object?>[];
  final writes = <List<Object?>>[];
  int options = 0;
  List<int> folio = [0, 0, 0];
  bool allowSave = true;
  Completer<bool>? waiting;

  Future<void> start() async {
    await fixture.start(t);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/local'),
      (c) async {
        switch (c.method) {
          case 'checkStorage':
            return 'btc-mainnet-v1';
          case 'pending':
            return '';
          case 'readBalance':
            return null;
          case 'writeBalance':
            return true;
          case 'preferences':
            return options;
          case 'setPreferences':
            options = c.arguments as int;
            return true;
          case 'readFolio':
            reads.add(c.arguments);
            return folio;
          case 'writeFolio':
            final data = (c.arguments as List).cast<Object?>();
            writes.add(data);
            if (waiting != null) return waiting!.future;
            if (!allowSave) return false;
            folio = data.skip(1).cast<int>().toList();
            return true;
          default:
            throw StateError(c.method);
        }
      },
    );
    await t.pumpAndSettle();
    expect(reads, isEmpty);
    await open();
  }

  Future<void> open() async {
    await fixture.unlock(t);
    await t.pumpAndSettle();
    await tap('Settings');
    expect(find.byKey(const ValueKey('folio-title')), findsOneWidget);
    expect(reads, isNotEmpty);
    expect(reads, everyElement(vector.a));
  }

  Future<void> tap(String label) async {
    final target = find.text(label).last;
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Future<void> reminder() async {
    await tap('Review backup');
    await tap('Remind me');
    expect(find.text('Backup reminder'), findsOneWidget);
  }

  Future<void> lock() async {
    await t.tap(find.byTooltip('Lock'));
    await t.pumpAndSettle();
    expect(find.text('Unlock wallet'), findsOneWidget);
  }

  Future<void> finish() async {
    expect(fixture.service.events, isNot(contains('post')));
    await t.pumpWidget(const SizedBox.shrink());
  }
}

void main() {
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

  Future<void> settingsSheet(
    WidgetTester t,
    FolioPage pane, {
    Map<Asset, String> addresses = sender,
    TokenSession? watch,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 650);
    t.platformDispatcher.textScaleFactorTestValue = 1.75;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final store = FolioStore(
      const MethodChannel('settings-test'),
      vector.a,
      () {},
    );
    addTearDown(store.close);
    await t.pumpWidget(
      MaterialApp(
        theme: Snug.theme(),
        home: Scaffold(
          body: FolioSheet(
            pane: pane,
            nested: false,
            returning: false,
            store: store,
            open: (_) {},
            close: () {},
            options: 1,
            saveTimer: (_) async => true,
            verify: () {},
            privacy: () {},
            interact: () {},
            cue: () {},
            address: vector.a,
            accounts: addresses,
            watch: watch,
            email: 'help@coinsnug.com',
            active: (page, current) => page == pane && current == store,
            version: 'test',
            guide: const SizedBox(),
            lost: const SizedBox(),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> choose(WidgetTester t, String key) async {
    final target = find.byKey(ValueKey(key));
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Settings shows supported networks without revealing addresses or holdings',
    (t) async {
      final phone = _Phone(t)..options = 1;
      final methods = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/observations'),
        (call) async {
          methods.add(call.method);
          return null;
        },
      );
      await phone.start();
      expect(methods, isEmpty);
      expect(find.text('Notifications'), findsNothing);
      expect(find.text('Hide balance on unlock'), findsOneWidget);
      expect(find.text('Haptic feedback'), findsOneWidget);
      expect(find.text('Reduce motion'), findsOneWidget);
      expect(find.text('Assets and networks'), findsOneWidget);
      expect(find.text('Wallet addresses'), findsOneWidget);
      expect(find.text('Custom tokens'), findsOneWidget);
      expect(find.text(vector.a), findsNothing);
      expect(find.text('Bitcoin unit'), findsOneWidget);
      expect(find.text('Fiat currency'), findsOneWidget);
      await phone.tap('Custom tokens');
      expect(find.byTooltip('Close'), findsOneWidget);
      expect(find.text(vector.a), findsNothing);
      await phone.finish();
    },
    variant: ios,
  );

  testWidgets(
    'Each asset has its own labelled, validated receiving QR and copy action',
    (t) async {
      final calls = <MethodCall>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method.startsWith('Clipboard.')) calls.add(call);
          return null;
        },
      );
      await settingsSheet(t, FolioPage.address);
      for (final asset in Asset.values) {
        final address = asset == Asset.btc ? vector.a : sender[asset]!;
        await choose(t, 'settings-address-${asset.symbol}');
        expect(
          find.text('${asset.symbol} · ${asset.networkLabel}'),
          findsOneWidget,
        );
        expect(find.text(address), findsOneWidget);
        final qr = t.widget<CustomPaint>(
          find.byKey(ValueKey('settings-qr-${asset.symbol}')),
        );
        expect((qr.painter as AddressPainter).text, address);
        expect(calls, isEmpty);
        await choose(t, 'settings-copy-${asset.symbol}');
        expect(calls.single.method, 'Clipboard.setData');
        expect(calls.single.arguments, {'text': address});
        calls.clear();
      }
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: ios,
  );

  testWidgets(
    'Missing, malformed and inconsistent accounts never offer a stale QR or copy',
    (t) async {
      await settingsSheet(
        t,
        FolioPage.address,
        addresses: {
          ...sender,
          Asset.bnb: recipient[Asset.bnb]!,
          Asset.sol: 'bad',
        }..remove(Asset.xrp),
      );
      for (final asset in Asset.values.skip(1)) {
        await choose(t, 'settings-address-${asset.symbol}');
        expect(
          find.textContaining('${asset.symbol} address is unavailable'),
          findsOneWidget,
        );
        expect(find.text(vector.a), findsNothing);
        expect(find.text('Copy address'), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is AddressPainter,
          ),
          findsNothing,
        );
      }
    },
    variant: ios,
  );

  testWidgets(
    'Saved tokens use network and identifier, even with the same ticker or contract',
    (t) async {
      final tokens = [
        for (final network in [Asset.eth, Asset.bnb, Asset.sol, Asset.xrp])
          WatchedToken.parse(
            network: network,
            address: recipient[network]!,
            symbol: 'COIN',
            currency: network == Asset.xrp ? 'usd' : '',
          ),
      ];
      const channel = MethodChannel('settings-test');
      final watch = TokenSession(vector.a, sender, channel);
      addTearDown(watch.dispose);
      final calls = <MethodCall>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call);
        return tokens.map((token) => token.toMap()).toList();
      });
      await watch.load();
      await settingsSheet(t, FolioPage.tokens, watch: watch);
      expect(find.text('COIN'), findsNWidgets(4));
      for (final token in tokens) {
        expect(find.text(token.network.network), findsOneWidget);
        await choose(t, 'settings-token-${token.id}');
        expect(find.text(token.address), findsOneWidget);
        expect(
          find.text(switch (token.network) {
            Asset.sol => 'Mint address',
            Asset.xrp => 'Issuer address',
            _ => 'Contract address',
          }),
          findsOneWidget,
        );
        expect(find.text('Copy address'), findsNothing);
      }
      expect(find.text('usd'), findsOneWidget);
      expect(calls.single.method, 'readTokens');
      expect(calls.single.arguments, vector.a);
    },
    variant: ios,
  );

  testWidgets(
    'Unreadable token settings allow retry and only then report an empty list',
    (t) async {
      const channel = MethodChannel('settings-test');
      final watch = TokenSession(vector.a, sender, channel);
      addTearDown(watch.dispose);
      var attempts = 0;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (++attempts == 1) throw PlatformException(code: 'storage');
        return [];
      });
      await watch.load();
      await settingsSheet(t, FolioPage.tokens, watch: watch);
      expect(find.text('No custom tokens yet'), findsNothing);
      final retry = find.text('Try again');
      await t.ensureVisible(retry);
      await t.tap(retry);
      await t.pumpAndSettle();
      expect(find.text('No custom tokens yet'), findsOneWidget);
      expect(attempts, 2);
    },
    variant: ios,
  );

  testWidgets(
    'Wallet format gives the matching derivation path on every network',
    (t) async {
      await settingsSheet(t, FolioPage.format);
      expect(find.text("m/84'/0'/0'"), findsOneWidget);
      expect(find.text("m/44'/60'/0'/0/0"), findsNWidgets(2));
      expect(find.text("m/44'/501'/0'/0'"), findsOneWidget);
      expect(find.text("m/44'/144'/0'/0/0"), findsOneWidget);
    },
    variant: ios,
  );

  testWidgets(
    'Folio reminder survives locking and clears without a false check',
    (t) async {
      final phone = _Phone(t);
      await phone.start();
      expect(find.text('No check recorded'), findsOneWidget);
      expect(phone.writes, isEmpty);
      await phone.reminder();
      await phone.tap('Every 6 months');
      await phone.tap('Save reminder');
      expect(phone.writes.single, [
        vector.a,
        0,
        6,
        inInclusiveRange(20000101, 99991231),
      ]);
      expect(find.text('Every 6 months'), findsOneWidget);
      expect(find.text('Verify backup'), findsOneWidget);
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      await phone.lock();
      final reads = phone.reads.length;
      await phone.open();
      expect(phone.reads.length, greaterThan(reads));
      expect(find.text('No check recorded'), findsOneWidget);
      await phone.tap('Review backup');
      expect(find.text('Every 6 months'), findsOneWidget);
      await phone.tap('Remind me');
      await phone.tap('Off');
      await phone.tap('Save reminder');
      expect(phone.writes, hasLength(2));
      expect(phone.writes.last, [vector.a, 0, 0, 0]);
      expect(find.text('Off'), findsOneWidget);
      await phone.finish();
    },
    variant: ios,
  );

  testWidgets('Invalid reminder data can be retried without overwriting it', (
    t,
  ) async {
    final phone = _Phone(t)..folio = [20230229, 6, 20230229];
    await phone.start();
    await phone.tap('Review backup');
    expect(find.text('Verify backup'), findsOneWidget);
    expect(find.text('Remind me'), findsNothing);
    phone.folio = [0, 12, 20231201];
    await phone.tap('Retry reminder settings');
    expect(find.text('Remind me'), findsOneWidget);
    expect(find.text('Once a year'), findsOneWidget);
    expect(phone.writes, isEmpty);
    await phone.finish();
  }, variant: ios);

  testWidgets(
    'Support copies only the public email and closes the address on lock',
    (t) async {
      final phone = _Phone(t);
      await phone.start();
      final clipboard = <Object?>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (c) async {
          if (c.method.startsWith('Clipboard.')) clipboard.add(c.arguments);
          return null;
        },
      );
      await t.tap(find.byTooltip('Help and support'));
      await t.pumpAndSettle();
      expect(clipboard, isEmpty);
      await phone.tap('Copy support email');
      expect(find.text('Email address copied'), findsOneWidget);
      await phone.tap('Wallet addresses');
      expect(find.text(vector.a), findsOneWidget);
      expect(clipboard, [
        {'text': 'help@coinsnug.com'},
      ]);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(find.text(vector.a, skipOffstage: false), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet'), findsOneWidget);
      await phone.finish();
    },
    variant: ios,
  );

  testWidgets('A due reminder stays in Settings until changed or verified', (
    t,
  ) async {
    final phone = _Phone(t)..folio = [20040131, 3, 20040131];
    await phone.start();
    expect(find.text('Backup check due'), findsOneWidget);
    await phone.tap('Wallet');
    expect(find.text('Backup check due', skipOffstage: false), findsNothing);
    await phone.tap('Settings');
    await phone.reminder();
    await phone.tap('Off');
    await phone.tap('Save reminder');
    expect(phone.writes.single, [vector.a, 20040131, 0, 0]);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(find.text('Backup check due'), findsNothing);
    expect(find.text('Last checked 31 Jan 2004'), findsOneWidget);
    await phone.finish();
  }, variant: ios);

  testWidgets('Reminder save failure does not apply an uncommitted choice', (
    t,
  ) async {
    final phone = _Phone(t)..allowSave = false;
    await phone.start();
    await phone.reminder();
    await phone.tap('Once a year');
    await phone.tap('Save reminder');
    expect(phone.writes.single.take(3), [vector.a, 0, 12]);
    expect(phone.folio, [0, 0, 0]);
    expect(find.text('Couldn’t save this setting. Try again.'), findsOneWidget);
    expect(find.text('Backup reminder'), findsOneWidget);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(find.text('Off'), findsOneWidget);
    phone.allowSave = true;
    await phone.tap('Remind me');
    await phone.tap('Every 3 months');
    await phone.tap('Save reminder');
    expect(phone.folio[1], 3);
    expect(find.text('Every 3 months'), findsOneWidget);
    await phone.finish();
  }, variant: ios);

  testWidgets(
    'Haptics preference survives unlock without changing other bits',
    (t) async {
      final phone = _Phone(t)..options = 2;
      await phone.start();
      final cues = phone.fixture.cues;
      expect(cues, contains('HapticFeedbackType.selectionClick'));
      await phone.tap('Haptic feedback');
      expect(phone.options, 10);
      cues.clear();
      await phone.tap('Activity');
      await phone.tap('Wallet');
      await phone.lock();
      await phone.open();
      expect(cues, isEmpty);
      await phone.tap('Haptic feedback');
      expect(phone.options, 2);
      cues.clear();
      await phone.tap('Activity');
      expect(cues, contains('HapticFeedbackType.selectionClick'));
      await phone.finish();
    },
    variant: ios,
  );

  testWidgets('Auto-lock selection persists and expires over a backup sheet', (
    t,
  ) async {
    final phone = _Phone(t)..options = 9;
    await phone.start();
    for (final (label, bits) in [
      ('1 minute', 48),
      ('30 seconds', 32),
      ('2 minutes', 0),
      ('15 seconds', 16),
    ]) {
      await phone.tap('Auto-lock');
      await phone.tap(label);
      await phone.tap('Save');
      expect(phone.options, bits | 9);
      expect(find.text(label), findsOneWidget);
    }
    await phone.lock();
    await phone.open();
    expect(find.text('15 seconds'), findsOneWidget);
    await phone.tap('Review backup');
    await t.pump(const Duration(seconds: 12));
    expect(find.text('Verify backup'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.text('Unlock wallet'), findsOneWidget);
    expect(find.text('Verify backup', skipOffstage: false), findsNothing);
    await phone.finish();
  }, variant: ios);

  testWidgets('Backgrounding discards the reminder sheet and late save reply', (
    t,
  ) async {
    final completion = Completer<bool>();
    final phone = _Phone(t)..waiting = completion;
    await phone.start();
    await phone.reminder();
    await phone.tap('Every 3 months');
    final save = find.text('Save reminder');
    await t.ensureVisible(save);
    await t.pumpAndSettle();
    await t.tap(save);
    await t.pump();
    expect(phone.writes, hasLength(1));
    final change = t.binding.handleAppLifecycleStateChanged;
    change(AppLifecycleState.inactive);
    await t.pump();
    expect(find.text('Backup reminder', skipOffstage: false), findsNothing);
    change(AppLifecycleState.paused);
    await t.pump();
    change(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('Unlock wallet'), findsOneWidget);
    await phone.open();
    completion.complete(true);
    await t.pumpAndSettle();
    expect(find.text('Backup reminder', skipOffstage: false), findsNothing);
    await phone.tap('Review backup');
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('Every 3 months'), findsNothing);
    await phone.finish();
  }, variant: ios);

  testWidgets('About shows the publisher and opens only the fixed website', (
    t,
  ) async {
    final phone = _Phone(t);
    final links = <MethodCall>[];
    final first = Completer<bool>();
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/explorer'),
      (call) async {
        links.add(call);
        if (links.length == 1) return first.future;
        return true;
      },
    );
    await phone.start();
    await phone.tap('About CoinSnug');
    expect(find.text('CoinSnug Pty Ltd'), findsOneWidget);
    expect(find.text('coinsnug.com'), findsOneWidget);
    expect(links, isEmpty);
    await phone.tap('coinsnug.com');
    await phone.tap('coinsnug.com');
    expect(links.single.method, 'openWebsite');
    expect(links.single.arguments, isNull);
    first.complete(false);
    await t.pumpAndSettle();
    expect(find.textContaining('Couldn’t open coinsnug.com'), findsOneWidget);
    await phone.tap('coinsnug.com');
    expect(links, hasLength(2));
    expect(links.last.arguments, isNull);
    expect(find.textContaining('Couldn’t open coinsnug.com'), findsNothing);
    await phone.tap('Privacy policy');
    expect(find.text('Automatic connections'), findsOneWidget);
    expect(find.text('Transaction notifications'), findsNothing);
    expect(find.textContaining('stops payment checks'), findsOneWidget);
    expect(
      find.textContaining('your IP address and public Bitcoin address'),
      findsOneWidget,
    );
    expect(find.textContaining('can link your payments'), findsOneWidget);
    expect(find.text('CoinSnug Pty Ltd'), findsOneWidget);
    expect(find.textContaining('CoinSnug Pty Ltd receives'), findsOneWidget);
    await phone.finish();
  }, variant: ios);

  for (final options in [0, 4, 8]) {
    testWidgets(
      'Support acknowledgment resets in place and honors display preferences $options',
      (t) async {
        final phone = _Phone(t)..options = options;
        await phone.start();
        await phone.tap('About CoinSnug');
        final calls = <MethodCall>[];
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (c) async {
            calls.add(c);
            return null;
          },
        );
        final button = find.text('Copy support email');
        await t.ensureVisible(button);
        await t.pumpAndSettle();
        final email = find.text('help@coinsnug.com');
        final initial = t.getCenter(email);
        await t.tap(button);
        await t.pumpAndSettle();
        expect(find.text('Email address copied'), findsOneWidget);
        expect(t.getCenter(email), initial);
        final clipboard = calls
            .where((c) => c.method.startsWith('Clipboard.'))
            .single;
        expect(clipboard.method, 'Clipboard.setData');
        expect(clipboard.arguments, {'text': 'help@coinsnug.com'});
        expect(
          calls.where(
            (c) => c.arguments == 'HapticFeedbackType.successNotification',
          ),
          hasLength(options == 0 ? 1 : 0),
        );
        await t.pump(const Duration(seconds: 4));
        await t.pumpAndSettle();
        expect(find.text('Email address copied'), findsNothing);
        expect(button, findsOneWidget);
        expect(t.getCenter(email), initial);
        expect(phone.writes, isEmpty);
        await phone.finish();
      },
      variant: ios,
    );
  }

  testWidgets(
    'Support errors and timeouts keep the action retryable with enlarged text',
    (t) async {
      final phone = _Phone(t);
      await phone.start();
      t.view
        ..physicalSize = const Size(640, 1280)
        ..padding = FakeViewPadding.zero
        ..viewPadding = FakeViewPadding.zero;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Help and support'));
      await t.pumpAndSettle();
      var count = 0;
      final waiting = Completer<void>();
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (c) async {
          if (c.method == 'Clipboard.setData') {
            count++;
            if (count == 1) throw PlatformException(code: 'private error');
            if (count == 2) await waiting.future;
          }
          return null;
        },
      );
      const retry = 'Couldn’t copy. Try again.';
      await phone.tap('Copy support email');
      expect(find.text(retry), findsOneWidget);
      expect(find.text('Email address copied'), findsNothing);
      await phone.tap(retry);
      await phone.tap('Copy support email');
      expect(count, 2);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(find.text(retry), findsOneWidget);
      waiting.complete();
      await t.pumpAndSettle();
      expect(find.text('Email address copied'), findsNothing);
      await phone.tap(retry);
      expect(find.text('Email address copied'), findsOneWidget);
      expect(count, 3);
      expect(t.takeException(), isNull);
      await phone.finish();
    },
    variant: ios,
  );

  for (final lock in [true, false]) {
    testWidgets(
      'Late support replies are silent after ${lock ? "locking" : "changing sheets"}',
      (t) async {
        final phone = _Phone(t);
        await phone.start();
        await phone.tap('About CoinSnug');
        final copy = Completer<void>();
        final opening = Completer<bool>();
        final cues = <Object?>[];
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (c) async {
            if (c.method == 'Clipboard.setData') await copy.future;
            if (c.method == 'HapticFeedback.vibrate') cues.add(c.arguments);
            return null;
          },
        );
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/explorer'),
          (call) async => opening.future,
        );
        await phone.tap('Copy support email');
        await phone.tap('coinsnug.com');
        if (lock) {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        } else {
          await phone.tap('Wallet addresses');
          expect(find.text(vector.a), findsOneWidget);
        }
        cues.clear();
        copy.complete();
        opening.complete(false);
        await t.pumpAndSettle();
        expect(cues, isEmpty);
        expect(
          find.text('Email address copied', skipOffstage: false),
          findsNothing,
        );
        expect(
          find.textContaining(
            'Couldn’t open coinsnug.com',
            skipOffstage: false,
          ),
          findsNothing,
        );
        if (lock)
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        await phone.finish();
      },
      variant: ios,
    );
  }
}
