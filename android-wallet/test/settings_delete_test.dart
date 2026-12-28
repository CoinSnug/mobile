import 'dart:async';
import 'package:coinsnug_btc/bitcoin_activity.dart' show AddressHistory;
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test.dart' show Offline;
import 'wallet_test.dart' as vector;

enum _Path {
  back,
  keep,
  systemBack,
  finalBack,
  finalKeep,
  lateCheck,
  slowRefresh,
  idle,
  background,
  pending,
  secondPending,
  complete,
}

class _Wallet extends Offline {
  final refresh = Completer<void>();
  bool deferRefresh = false;
  @override
  Future<AddressHistory> sync(String owner) async {
    final result = await super.sync(owner);
    if (deferRefresh) await refresh.future;
    return result;
  }
}

void main() {
  for (final path in _Path.values) {
    testWidgets(
      'Settings deletion · ${path.name}',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(320, 640);
        addTearDown(t.view.reset);
        final bus = t.binding.defaultBinaryMessenger;
        final network = _Wallet()..deferRefresh = path == _Path.slowRefresh;
        final probe = Completer<String>();
        final events = <String>[];
        bus.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/lifecycle'),
          (call) async {
            events.add(call.method);
            return null;
          },
        );
        int checks = 0, deletions = 0;
        Object? deletionRequest;
        bus.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/local'),
          (call) async {
            switch (call.method) {
              case 'checkStorage':
                return 'btc-mainnet-v1';
              case 'preferences':
                return 0;
              case 'readFolio':
                return [0, 0, 0];
              case 'readBalance':
                return null;
              case 'writeBalance':
                return true;
              case 'pending':
                if (call.arguments != null) return '';
                checks++;
                events.add('check');
                if (path == _Path.lateCheck && checks == 1) return probe.future;
                if (path == _Path.secondPending && checks == 2)
                  return 'blocked';
                return path == _Path.pending ? 'blocked' : '';
              default:
                throw StateError(call.method);
            }
          },
        );
        bus.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/vault'),
          (call) async {
            if (call.method == 'statusBTC')
              return deletions == 0 ? 'stored' : 'empty';
            if (call.method == 'openBTC') {
              events.add('unlock');
              return [call.method, call.arguments, vector.fixture()];
            }
            events.add(call.method);
            expectSync(call.method, 'deleteBTC');
            deletions++;
            expectSync(checks, greaterThanOrEqualTo(2));
            deletionRequest = call.arguments;
            return 'deleted';
          },
        );
        Future<void> tap(Finder target) async {
          await t.ensureVisible(target);
          await t.pumpAndSettle();
          await t.tap(target);
          await t.pumpAndSettle();
        }

        Future<void> press(String label) => tap(find.text(label));
        await t.pumpWidget(BitcoinApp(connect: () => network));
        await t.pumpAndSettle();
        final unlock = find.text('Unlock wallet');
        await t.ensureVisible(unlock);
        await t.pumpAndSettle();
        await t.tap(unlock);
        // Rebuilding the public fixture address runs outside the fake clock.
        for (
          int i = 0;
          i < 200 && find.text('Settings').evaluate().isEmpty;
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await t.pump();
        }
        if (path == _Path.slowRefresh) {
          // The held first read keeps the Stack moving until we navigate.
          // Let the entrance finish without advancing to the idle lock.
          await t.pump(const Duration(milliseconds: 900));
          await t.pump(const Duration(milliseconds: 250));
          expect(find.bySemanticsLabel('Connecting wallet'), findsOneWidget);
          await t.tap(find.text('Settings'));
          await t.pumpAndSettle();
          expect(find.bySemanticsLabel('Connecting wallet'), findsNothing);
        } else {
          await t.pumpAndSettle();
          await press('Settings');
        }
        await press('Review backup');
        await press('Wallet format');
        expect(find.text(vector.a), findsOneWidget);
        await tap(find.byTooltip('Close'));
        expect(find.text('Verify backup'), findsOneWidget);
        await tap(find.byTooltip('Close'));
        expect(find.text(vector.a, skipOffstage: false), findsNothing);
        final shortcut = find.text('Delete wallet');
        await t.ensureVisible(shortcut);
        await t.pumpAndSettle();
        final control = find.ancestor(
          of: shortcut,
          matching: find.bySubtype<ButtonStyleButton>(),
        );
        expect(t.getSize(control).height, greaterThanOrEqualTo(48));
        expect(
          DefaultTextStyle.of(t.element(shortcut)).style.color,
          const Color(0xffb42334),
        );
        void expectSettings() {
          expect(find.byKey(const ValueKey('folio-title')), findsOneWidget);
          expect(
            t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
            2,
          );
          expect(find.text('Unlock wallet'), findsNothing);
          expect(find.text('DELETE', skipOffstage: false), findsNothing);
          expect(find.byType(TextField, skipOffstage: false), findsNothing);
          expect(events.where((e) => e == 'unlock'), hasLength(1));
          expect(events, isNot(contains('close')));
          expect(deletions, 0);
        }

        Future<void> exitWarning() async {
          if (path == _Path.keep || path == _Path.finalKeep) {
            await press('Keep wallet');
          } else if (path == _Path.systemBack) {
            await t.binding.handlePopRoute();
            await t.pumpAndSettle();
          } else {
            await tap(find.byType(BackButton));
          }
          expectSettings();
        }

        await t.tap(shortcut);
        await t.pump();
        expect(find.text(vector.a, skipOffstage: false), findsNothing);
        if (path == _Path.lateCheck) {
          await t.pump(const Duration(milliseconds: 350));
          expect(find.text('Checking payments…'), findsOneWidget);
          await t.tap(find.byType(BackButton));
          await t.pumpAndSettle();
          expectSettings();
          await press('Delete wallet');
          expect(find.text('Delete wallet?'), findsOneWidget);
          probe.complete('blocked');
          await t.pumpAndSettle();
          expect(find.text('Delete wallet?'), findsOneWidget);
          expect(find.textContaining('pending payment'), findsNothing);
          await exitWarning();
          await t.pumpWidget(const SizedBox.shrink());
          return;
        }
        await t.pumpAndSettle();
        expect(find.text(vector.a, skipOffstage: false), findsNothing);
        expect(find.byType(NavigationBar, skipOffstage: false), findsNothing);
        expect(find.byTooltip('Lock'), findsNothing);
        expect(deletions, 0);
        expect(checks, 1);
        if (path == _Path.pending) {
          expect(find.textContaining('pending payment'), findsOneWidget);
          expect(find.byType(Checkbox), findsNothing);
          expect(find.text('Unlock wallet'), findsOneWidget);
        } else {
          expect(find.text('Delete wallet?'), findsOneWidget);
          expect(find.textContaining('Without your 24 words'), findsOneWidget);
          expect(t.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
          expect(events, ['unlock', 'check']);
          await press('Continue to final warning');
          expect(find.text('Type DELETE to confirm'), findsNothing);
          await tap(find.byType(Checkbox));
          if (path == _Path.slowRefresh) {
            network.refresh.complete();
            await t.pumpAndSettle();
            await exitWarning();
            await press('Wallet');
            expect(find.text('0.002 BTC'), findsOneWidget);
          } else if (path == _Path.idle) {
            await t.pump(const Duration(minutes: 2, seconds: 1));
            await t.pumpAndSettle();
            expect(find.text('Unlock wallet'), findsOneWidget);
            expect(events, contains('close'));
          } else if ([
            _Path.back,
            _Path.keep,
            _Path.systemBack,
          ].contains(path)) {
            await exitWarning();
            await press('Delete wallet');
            expect(t.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
            await exitWarning();
          } else {
            await press('Continue to final warning');
            expect(find.text('Type DELETE to confirm'), findsOneWidget);
            expect(find.byType(ActionChip), findsNothing);
            expect(find.text('0 / 24'), findsNothing);
            await press('Delete permanently');
            expect(deletions, 0);
            await t.enterText(find.byType(TextField), 'DELETE');
            await t.pumpAndSettle();
            expect(events, ['unlock', 'check']);
            if (path == _Path.finalBack || path == _Path.finalKeep) {
              await exitWarning();
              await press('Delete wallet');
              expect(t.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
              await tap(find.byType(Checkbox));
              await press('Continue to final warning');
              expect(
                t.widget<TextField>(find.byType(TextField)).controller!.text,
                isEmpty,
              );
              await exitWarning();
            } else if (path == _Path.background) {
              for (final state in [
                AppLifecycleState.inactive,
                AppLifecycleState.hidden,
                AppLifecycleState.paused,
                AppLifecycleState.hidden,
                AppLifecycleState.inactive,
                AppLifecycleState.resumed,
              ]) {
                t.binding.handleAppLifecycleStateChanged(state);
              }
              await t.pumpAndSettle();
              expect(find.text('Unlock wallet'), findsOneWidget);
              expect(find.text('DELETE', skipOffstage: false), findsNothing);
              await press('Wallet options');
              await press('Delete wallet');
              await tap(find.byType(BackButton));
              expect(find.text('Unlock wallet'), findsOneWidget);
              expect(find.byKey(const ValueKey('folio-title')), findsNothing);
            } else {
              await press('Delete permanently');
              expect(checks, 2);
              expect(events.take(4), ['unlock', 'check', 'close', 'check']);
              if (path == _Path.secondPending) {
                expect(find.textContaining('pending payment'), findsOneWidget);
                expect(find.text('Unlock wallet'), findsOneWidget);
              } else {
                expect(events[4], 'deleteBTC');
                expect(find.text('Create wallet'), findsOneWidget);
                expect(deletionRequest, [
                  matches(RegExp(r'^[0-9a-f]{64}$')),
                  'DELETE',
                ]);
              }
            }
          }
        }
        expect(deletions, path == _Path.complete ? 1 : 0);
        // Opening the wallet reads once. Cases with an active refresh or
        // blocked journal must not start a second lookup. Settings rechecks
        // on each fresh attempt and again before requesting Android approval.
        final lookups = switch (path) {
          _Path.pending || _Path.slowRefresh => 1,
          _Path.idle || _Path.background => 2,
          _ => 3,
        };
        expect(network.events, List.filled(lookups, 'read'));
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }
}
