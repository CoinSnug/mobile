import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final cancelByLock in [false, true]) {
    testWidgets(
      'Predictive back cancels without navigating and respects lock $cancelByLock',
      (t) async {
        final bus = t.binding.defaultBinaryMessenger;
        bus.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/local'),
          (c) async => 'btc-mainnet-v1',
        );
        bus.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/vault'),
          (c) async => 'empty',
        );
        Future<void> gesture(String method, [double? progress]) async {
          final channel = SystemChannels.backGesture;
          await bus.handlePlatformMessage(
            channel.name,
            channel.codec.encodeMethodCall(
              MethodCall(
                method,
                progress == null
                    ? null
                    : <String, Object>{
                        'touchOffset': <double>[1, 200],
                        'swipeEdge': 0,
                        'progress': progress,
                      },
              ),
            ),
            (data) {
              if (data != null) channel.codec.decodeEnvelope(data);
            },
          );
          await t.pump();
        }

        await t.pumpWidget(const BitcoinApp());
        await t.pumpAndSettle();
        await t.tap(find.text('Restore wallet'));
        await t.pumpAndSettle();
        final title = find.text('Restore your wallet');
        final x = t.getTopLeft(title).dx;
        await gesture('startBackGesture', 0);
        await gesture('updateBackGestureProgress', .6);
        await t.pump();
        expect(t.getTopLeft(title).dx, greaterThan(x));
        await gesture('cancelBackGesture');
        await t.pumpAndSettle();
        expect(t.getTopLeft(title).dx, closeTo(x, .01));
        await gesture('startBackGesture', 0);
        await gesture('updateBackGestureProgress', .5);
        if (cancelByLock) {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          await t.pump();
          expect(title, findsNothing);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await t.pumpAndSettle();
        }
        await gesture('commitBackGesture');
        await t.pumpAndSettle();
        expect(find.text('Restore wallet'), findsOneWidget);
        expect(title, findsNothing);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
