import 'dart:async';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'flow_test.dart' show Offline;
import 'wallet_test.dart' as vector;

void main() {
  for (final test in [
    'passcode',
    'prompt',
    'background',
    'capture',
    'send interrupted',
    'send background',
    'send capture',
  ]) {
    testWidgets(
      'Android $test and protected data',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final bus = tester.binding.defaultBinaryMessenger;
        final request = Completer<Object?>();
        final wallet = Offline();
        final actions = <String>[];
        String? token;
        bus.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/local'),
          (call) async {
            switch (call.method) {
              case 'checkStorage':
                return 'btc-mainnet-v1';
              case 'pending':
                return '';
              case 'preferences':
                return 0;
              case 'writeBalance':
                return true;
              case 'readBalance':
                return null;
              default:
                throw StateError(call.method);
            }
          },
        );
        bus.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/vault'),
          (call) async {
            actions.add(call.method);
            switch (call.method) {
              case 'statusBTC':
                return test == 'passcode' ? 'passcode' : 'stored';
              case 'cancel1120':
                expectSync(call.arguments, token);
                return null;
              case 'openBTC':
                token = call.arguments as String;
                return request.future;
              default:
                throw StateError(call.method);
            }
          },
        );
        const lifecycle = 'com.coinsnug.bitcoin/lifecycle';
        bus.setMockMethodCallHandler(const MethodChannel(lifecycle), (
          call,
        ) async {
          expectSync(call.method, 'close');
          actions.add('close');
          return null;
        });
        Future<void> native(String method) async {
          const codec = StandardMethodCodec();
          final reply = Completer<Object?>();
          unawaited(
            bus.handlePlatformMessage(
              lifecycle,
              codec.encodeMethodCall(MethodCall(method)),
              (data) {
                reply.complete(codec.decodeEnvelope(data!));
              },
            ),
          );
          await tester.pump();
          await tester.pumpAndSettle();
          expect(await reply.future, true);
        }

        await tester.pumpWidget(BitcoinApp(connect: () => wallet));
        await tester.pumpAndSettle();
        if (test == 'passcode') {
          expect(find.text('Set up a screen lock'), findsOneWidget);
          expect(find.text('Create wallet'), findsNothing);
          expect(wallet.events, isEmpty);
          await tester.pumpWidget(const SizedBox.shrink());
          return;
        }
        await tester.tap(find.text('Unlock wallet'));
        await tester.pump();
        expect(token, matches(RegExp(r'^[a-f0-9]{64}$')));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        if (test == 'background') {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
          await tester.pump();
        }
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        request.complete(['openBTC', token, vector.fixture()]);
        if (test == 'background') {
          await tester.pumpAndSettle();
          await native('showLock');
          expect(actions, containsAll(['cancel1120', 'close']));
          expect(wallet.events, isEmpty);
          expect(find.text('Receive'), findsNothing);
          expect(find.text('Unlock wallet'), findsOneWidget);
        } else {
          for (
            int count = 0;
            count < 200 && find.text('Receive').evaluate().isEmpty;
            count++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 40)),
            );
            await tester.pump();
          }
          await tester.pumpAndSettle();
          expect(find.text('Receive'), findsOneWidget);
          expect(wallet.events, ['read']);
          if (test == 'capture') {
            await native('lockForCapture');
            await native('showLock');
            expect(find.text('Unlock wallet'), findsOneWidget);
            expect(find.text('0.002 BTC', skipOffstage: false), findsNothing);
            expect(actions, contains('close'));
          } else if (test.startsWith('send ')) {
            // Editing the address never grants an exception to session locking.
            await tester.tap(find.text('Send'));
            await tester.pumpAndSettle();
            final field = find.byType(TextField).first;
            await tester.enterText(field, vector.b);
            await tester.pumpAndSettle();
            expect(find.text(vector.b), findsOneWidget);
            final change = tester.binding.handleAppLifecycleStateChanged;
            if (test == 'send capture') {
              await native('lockForCapture');
            } else {
              change(AppLifecycleState.inactive);
              await tester.pump();
              expect(actions, contains('close'));
              if (test == 'send background') {
                change(AppLifecycleState.hidden);
                change(AppLifecycleState.paused);
                change(AppLifecycleState.hidden);
                change(AppLifecycleState.inactive);
              }
              change(AppLifecycleState.resumed);
              await tester.pumpAndSettle();
            }
            await native('showLock');
            expect(actions, contains('close'));
            expect(
              find.byType(EditableText, skipOffstage: false),
              findsNothing,
            );
            expect(find.text(vector.b, skipOffstage: false), findsNothing);
            expect(find.text('Unlock wallet'), findsOneWidget);
            expect(wallet.events, ['read']);
          }
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }
}
