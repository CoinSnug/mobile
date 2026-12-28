import 'dart:async';

import 'package:coinsnug_btc/finish.dart' show SnugLoader, SendMotion;
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test.dart' show Offline;
import 'resume1221_test.dart' show background, foreground;
import 'wallet_test.dart' as vector;

// Run for Play, direct APK and private USB. Only USB can use a local grant.
const direct = bool.fromEnvironment('COINSNUG_DIRECT_APK');
const review = !direct && bool.fromEnvironment('COINSNUG_LOCAL_REVIEW');

void main() {
  for (final scenario in [
    'ok',
    'required',
    'unavailable',
    'unexpected',
    'unlisted',
    'expired',
    'lock',
    'cancel',
    'offline',
    'slow',
    'timeout',
    'retry',
    'receive',
    'settings',
    'background',
    'grantLock',
    'grantTimeout',
    'reopen',
    'brokenJournal',
    'sessionLimit',
  ]) {
    testWidgets('Automatic connection / $scenario', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(430, 932);
      addTearDown(t.view.reset);
      final bus = t.binding.defaultBinaryMessenger;
      final network = Offline();
      final calls = <String>[];
      final delayed = Completer<String>();
      final grant = Completer<bool>();
      var auths = 0;
      var localReady = false;
      const delayedCases = [
        'lock',
        'slow',
        'timeout',
        'receive',
        'settings',
        'background',
        'reopen',
      ];
      const prelistingCases = [
        'unlisted',
        'expired',
        'grantLock',
        'grantTimeout',
      ];
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/local'),
        (call) async {
          switch (call.method) {
            case 'checkStorage':
              localReady = false;
              return 'btc-mainnet-v1';
            case 'preferences':
              return 0;
            case 'pending':
              return scenario == 'brokenJournal' ? 'corrupt' : '';
            case 'readFolio':
              return null;
            case 'readBalance':
              localReady = true;
              return null;
            case 'writeBalance':
              return true;
            case 'checkForUpdate':
              expectSync(call.arguments, isNull);
              expectSync(auths, greaterThan(0));
              expectSync(localReady, isTrue);
              calls.add('check');
              if (delayedCases.contains(scenario) && calls.length == 1) {
                return delayed.future;
              }
              if (prelistingCases.contains(scenario)) return 'unlisted';
              if (scenario == 'retry' && calls.length == 1)
                return 'unavailable';
              if ([
                'unexpected',
                'unavailable',
                'required',
              ].contains(scenario)) {
                return scenario;
              }
              return 'ok';
            case 'allowUnlisted':
              expectSync(call.arguments, isNull);
              calls.add('grant');
              if (scenario.startsWith('grant')) return grant.future;
              return scenario == 'unlisted';
            case 'openUpdate':
              expectSync(call.arguments, isNull);
              calls.add('store');
              return !direct || calls.length > 2;
            default:
              throw StateError(call.method);
          }
        },
      );
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (call) async {
          if (call.method == 'statusBTC') return 'stored';
          expectSync(call.method, 'openBTC');
          auths++;
          if (scenario == 'cancel') return 'cancelled';
          return [call.method, call.arguments, vector.fixture()];
        },
      );
      Future<void> press(Finder item) async {
        await t.ensureVisible(item);
        if (find.byType(SnugLoader).evaluate().isNotEmpty) {
          await t.pump();
        } else {
          await t.pumpAndSettle();
        }
        await t.tap(item);
        await t.pumpAndSettle();
      }

      Future<void> unlock({bool offline = false}) async {
        if (offline) {
          await press(find.byTooltip('Privacy and support'));
          expect(find.text('CoinSnug · Privacy policy'), findsOneWidget);
          expect(find.text('Automatic connections'), findsOneWidget);
          expect(
            find.textContaining('checks for updates through Google Play'),
            direct ? findsNothing : findsOneWidget,
          );
          expect(
            find.textContaining(
              'checks for updates at coinsnug.com over HTTPS',
            ),
            direct ? findsOneWidget : findsNothing,
          );
          if (direct) {
            expect(
              find.textContaining(
                'The site can see your IP address. The update check sends no wallet data.',
              ),
              findsOneWidget,
            );
          }
          expect(
            find.textContaining(RegExp("australia", caseSensitive: false)),
            findsNothing,
          );
          expect(
            find.textContaining(
              'Blockstream and mempool.space receive your IP address and public Bitcoin address',
            ),
            findsOneWidget,
          );
          expect(
            find.textContaining('the same address for deposits and change'),
            findsOneWidget,
          );
          expect(find.textContaining('can link your payments'), findsOneWidget);
          expect(calls, isEmpty);
          expect(network.events, isEmpty);
        }
        final button = find.text(offline ? 'Unlock offline' : 'Unlock wallet');
        await t.ensureVisible(button);
        await t.pumpAndSettle();
        await t.tap(button);
        final failed = ['cancel', 'brokenJournal'].contains(scenario);
        for (int i = 0; i < 250; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await t.pump();
          if (find
              .text(
                failed
                    ? 'Wallet closed. Check authentication and storage.'
                    : 'Receive',
              )
              .evaluate()
              .isNotEmpty)
            break;
        }
        // Let the entrance complete, without advancing the outstanding
        // update or USB permission check to its timeout.
        if ((delayedCases.contains(scenario) && calls.length == 1) ||
            (review && scenario.startsWith('grant'))) {
          await t.pump(const Duration(milliseconds: 900));
          await t.pump(const Duration(milliseconds: 250));
        } else {
          await t.pumpAndSettle();
        }
        expect(find.text(failed ? 'Unlock wallet' : 'Receive'), findsOneWidget);
        expect(find.text('Connect for this unlock'), findsNothing);
        expect(find.text('Connect unlisted build'), findsNothing);
        expect(find.byType(AlertDialog), findsNothing);
      }

      void sendEnabled(bool enabled) {
        final button = find.widgetWithText(TextButton, 'Send');
        expect(t.widget<TextButton>(button).onPressed != null, enabled);
      }

      Future<void> lock() => press(find.byTooltip('Lock'));

      await t.pumpWidget(
        BitcoinApp(connect: () => network, checkUpdates: true),
      );
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 31));
      expect(calls, isEmpty);
      expect(network.events, isEmpty);
      expect(find.byTooltip('Privacy and support'), findsOneWidget);
      for (final notice in [
        'Unlocking shares',
        'Blockstream',
        'mempool.space',
        'Address reuse',
        'IP address',
        'can link your payments',
      ]) {
        expect(find.textContaining(notice), findsNothing);
      }
      await unlock(offline: scenario == 'offline');
      expect(auths, 1);
      if (['cancel', 'brokenJournal', 'offline'].contains(scenario)) {
        expect(calls, isEmpty);
        expect(network.events, isEmpty);
        if (scenario == 'offline') {
          expect(find.text('Offline for this session'), findsOneWidget);
          expect(find.text('Check again'), findsNothing);
          final dynamic state = t.state(find.byType(Home));
          await state.pullWallet();
          await state.connectWallet();
          sendEnabled(false);
          await press(find.text('Receive'));
          await press(find.byType(BackButton));
          await press(find.text('Activity'));
          await press(find.text('Wallet'));
          await t.pump(const Duration(seconds: 35));
          expect(network.events, isEmpty);
          expect(calls, isEmpty);
          await lock();
          await unlock();
          expect(calls, ['check']);
          expect(network.events, ['read']);
        }
      } else if (delayedCases.contains(scenario)) {
        expect(calls, ['check']);
        expect(network.events, isEmpty);
        expect(find.text('Connecting…'), findsNothing);
        expect(find.textContaining('Last check'), findsNothing);
        expect(
          t.widget<SnugLoader>(find.byType(SnugLoader)).stage,
          SendMotion.process,
        );
        expect(find.bySemanticsLabel('Connecting wallet'), findsOneWidget);
        expect(find.bySemanticsLabel('Processing payment'), findsNothing);
        sendEnabled(false);
        if (scenario == 'lock' || scenario == 'reopen') {
          await lock();
          if (scenario == 'reopen') await unlock();
        } else if (scenario == 'background') {
          background(t);
          await t.pump();
          foreground(t);
          await t.pumpAndSettle();
        } else if (scenario == 'timeout') {
          await t.pump(const Duration(seconds: 15));
        } else if (scenario == 'receive') {
          await press(find.text('Receive'));
        } else if (scenario == 'settings') {
          await press(find.text('Settings'));
        } else {
          final dynamic state = t.state(find.byType(Home));
          await state.pullWallet();
          await state.connectWallet();
          await t.pump(const Duration(seconds: 4));
        }
        expect(calls, scenario == 'reopen' ? ['check', 'check'] : ['check']);
        delayed.complete(scenario == 'reopen' ? 'required' : 'ok');
        await t.pumpAndSettle();
        if (scenario == 'settings') {
          expect(network.events, isEmpty);
          await press(find.text('Wallet'));
        }
        if (scenario == 'receive') await press(find.byType(BackButton));
        if (['lock', 'background', 'timeout'].contains(scenario)) {
          expect(network.events, isEmpty);
          if (scenario == 'timeout') {
            expect(find.text('Check again'), findsOneWidget);
            sendEnabled(false);
          } else {
            expect(find.text('Unlock wallet'), findsOneWidget);
          }
        } else {
          expect(network.events, ['read']);
          sendEnabled(true);
          expect(find.text('Update required'), findsNothing);
        }
      } else if (scenario == 'required') {
        expect(find.text('Update required'), findsOneWidget);
        expect(find.text('Check again'), findsNothing);
        final dynamic state = t.state(find.byType(Home));
        await state.pullWallet();
        await state.connectWallet();
        expect(calls, ['check']);
        sendEnabled(false);
        const link = direct ? 'Open coinsnug.com' : 'Open Google Play';
        expect(
          find.text(direct ? 'Open Google Play' : 'Open coinsnug.com'),
          findsNothing,
        );
        await press(find.text(link));
        expect(calls, ['check', 'store']);
        if (direct) {
          final fallback = find.textContaining(
            'https://coinsnug.com/download/android/',
          );
          expect(fallback, findsOneWidget);
          await press(find.text(link));
          expect(calls, ['check', 'store', 'store']);
          expect(fallback, findsNothing);
          sendEnabled(false);
        }
        expect(find.text('Receive'), findsOneWidget);
        expect(network.events, isEmpty);
      } else if (prelistingCases.contains(scenario)) {
        expect(calls, review ? ['check', 'grant'] : ['check']);
        if (review && scenario == 'unlisted') {
          expect(find.text('Wallet offline'), findsNothing);
          expect(find.text('Check again'), findsNothing);
          expect(network.events, ['read']);
          sendEnabled(true);
          await lock();
          await unlock();
          expect(network.events, ['read', 'read']);
          expect(calls, ['check', 'grant', 'check', 'grant']);
          expect(find.text('Wallet offline'), findsNothing);
          await lock();
          calls.clear();
          network.events.clear();
          await unlock(offline: true);
          expect(find.text('Offline for this session'), findsOneWidget);
          expect(calls, isEmpty);
          expect(network.events, isEmpty);
          sendEnabled(false);
        } else {
          sendEnabled(false);
          if (review && scenario.startsWith('grant')) {
            if (scenario == 'grantLock') {
              await lock();
            } else {
              await t.pump(const Duration(seconds: 4));
            }
            grant.complete(true);
            await t.pumpAndSettle();
          }
          expect(network.events, isEmpty);
          expect(
            find.text(
              review && scenario == 'grantLock'
                  ? 'Unlock wallet'
                  : 'Check again',
            ),
            findsOneWidget,
          );
        }
      } else if (scenario == 'ok' || scenario == 'sessionLimit') {
        expect(calls, ['check']);
        expect(network.events, ['read']);
        expect(find.text('Wallet offline'), findsNothing);
        sendEnabled(true);
        if (scenario == 'ok') {
          await lock();
          await unlock();
          expect(calls, ['check', 'check']);
          expect(network.events, ['read', 'read']);
        } else {
          for (int i = 0; i < 15; ++i) {
            final dynamic state = t.state(find.byType(Home));
            state.touch();
            await t.pump(const Duration(minutes: 1));
            await t.pumpAndSettle();
          }
          expect(find.text('Unlock wallet'), findsOneWidget);
          expect(calls, ['check']);
        }
      } else {
        expect(calls, ['check']);
        expect(network.events, isEmpty);
        expect(find.text('Wallet offline'), findsOneWidget);
        expect(
          find.textContaining('Could not check for updates at coinsnug.com'),
          direct ? findsOneWidget : findsNothing,
        );
        expect(find.text('Check again'), findsOneWidget);
        sendEnabled(false);
        if (scenario == 'retry') {
          await press(find.text('Check again'));
          expect(calls, ['check', 'check']);
          expect(network.events, ['read']);
          expect(find.text('Wallet offline'), findsNothing);
          sendEnabled(true);
        }
      }
      expect(find.bySemanticsLabel('Connecting wallet'), findsNothing);
      expect(network.events, isNot(contains('post')));
      await t.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }
}
